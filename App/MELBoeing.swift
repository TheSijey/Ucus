import Foundation
import PDFKit

/// Boeing (737 MAX, 737-800/-900ER) MEL'i: 5 sütunlu tablo
/// 1. System & sequence numbers & item · 2. Repair category / Rectification interval · 3. Number installed
/// 4. Number required for dispatch · 5. Remarks or exceptions
/// Tablonun altında OPERATIONAL / MAINTENANCE PROCEDURES referansı ve ALTERNATE PROCEDURES metni.
///
/// Metin sırası sütunlu tabloda karıştığı için her sayfa sütun sütun, konumuna göre okunur.
enum BoeingMELParser {
    private struct Line { var text: String; var y: CGFloat }
    private struct Values { var y: CGFloat; var cat = ""; var inst = ""; var req = "" }
    private struct CodeLine {
        var y: CGFloat
        var code: String        // tam numara
        var isItem: Bool        // "35-21-02 …" (alt madde değil)
        var title: String
        var extra: [String] = []
        var values: Values?
    }
    private struct Header { var number: String; var title: String; var applicable: [String] }
    private struct Row {
        var code: String, number: String, headerTitle: String, subTitle: String
        var cat: String, inst: String, req: String
        var remarks: [String] = []
        var refs: [String] = []
        var alternate: [String] = []
        var applicable: [String]
        var page: Int
        var revision: String
    }

    private static let itemRe = try! NSRegularExpression(pattern: #"^(\d{2}(?:-\d{2}){1,3}[A-Z]?)\b\s*(.*)$"#)
    private static let subRe = try! NSRegularExpression(pattern: #"^-\s?(\d{2}(?:-\d{2}){0,2}[A-Z]?)\b\s*(.*)$"#)
    private static let chapterRe = try! NSRegularExpression(pattern: #"^\d{2}\s?\.\s?[A-Z]"#)
    private static let forRe = try! NSRegularExpression(pattern: #"\(\s*For\s+([^)]*)\)?"#, options: [.caseInsensitive])
    private static let regTokenRe = try! NSRegularExpression(pattern: #"([A-Z]{1,2})-\s*([A-Z0-9]{3,4})|\b([A-Z0-9]{3})\b"#)

    static func parse(_ doc: PDFDocument, progress: (Double) -> Void) -> (entries: [MELEntry], aircraft: String?) {
        var rows: [Row] = []
        var header: Header?
        var aircraft: String?

        for i in 0..<doc.pageCount {
            if i % 25 == 0 { progress(Double(i) / Double(max(doc.pageCount, 1))) }
            guard let page = doc.page(at: i), let str = page.string else { continue }
            let ns = str as NSString
            let remR = ns.range(of: "REMARKS OR EXCEPTIONS", options: .caseInsensitive)
            guard remR.location != NSNotFound else { continue }
            let catR = first(ns, ["RECTIFICATION INTERVAL", "REPAIR CATEGORY", "REPAIR INTERVAL"])
            let instR = ns.range(of: "NUMBER INSTALLED", options: .caseInsensitive)
            let reqR = ns.range(of: "NUMBER REQUIRED", options: .caseInsensitive)
            guard catR.location != NSNotFound, instR.location != NSNotFound, reqR.location != NSNotFound else { continue }

            if aircraft == nil { aircraft = aircraftLabel(str) }
            let revision = capture(#"DATE\s*:\s*(\d{1,2}\s+[A-Za-z]{3}\s+\d{4})"#, str) ?? ""

            // Sütun sınırları: başlıktaki "2.", "3.", "4.", "5." işaretlerinin x konumu
            func labelX(_ r: NSRange, _ num: String) -> CGFloat {
                let lo = max(0, r.location - 14)
                let n = ns.range(of: num, options: .backwards, range: NSRange(location: lo, length: r.location - lo))
                return page.characterBounds(at: n.location != NSNotFound ? n.location : r.location).minX
            }
            let x2 = labelX(catR, "2."), x3 = labelX(instR, "3."), x4 = labelX(reqR, "4."), x5 = labelX(remR, "5.")
            guard x2 < x3, x3 < x4, x4 < x5 else { continue }
            let box = page.bounds(for: .mediaBox)
            let headerBottom = page.characterBounds(at: remR.location).minY - 1

            // Tablonun altı: sol kenardaki ilk "… PROCEDURES" başlığı
            var tableBottom = box.minY
            let after = remR.location + remR.length
            for label in ["OPERATIONAL PROCEDURES", "MAINTENANCE PROCEDURES", "ALTERNATE PROCEDURES"] {
                var from = after
                while from < ns.length {
                    let r = ns.range(of: label, options: .caseInsensitive, range: NSRange(location: from, length: ns.length - from))
                    guard r.location != NSNotFound else { break }
                    let b = page.characterBounds(at: r.location)
                    if b.minX < x2, b.maxY < headerBottom { tableBottom = max(tableBottom, b.maxY + 1); break }
                    from = r.location + r.length
                }
            }
            let h = headerBottom - tableBottom
            guard h > 10 else { continue }

            func lines(_ rect: CGRect) -> [Line] {
                guard rect.width > 1, rect.height > 1, let sel = page.selection(for: rect) else { return [] }
                return sel.selectionsByLine().compactMap { l -> Line? in
                    let t = (l.string ?? "").replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !t.isEmpty, t.lowercased() != "(continued)" else { return nil }
                    return Line(text: t, y: l.bounds(for: page).midY)
                }.sorted { $0.y > $1.y }
            }
            let c1Right = x2 - 6, c5Left = (x4 + x5) / 2
            let c1 = lines(CGRect(x: box.minX, y: tableBottom, width: c1Right - box.minX, height: h))
            let cv = lines(CGRect(x: c1Right, y: tableBottom, width: c5Left - c1Right, height: h))
            let c5 = lines(CGRect(x: c5Left, y: tableBottom, width: box.maxX - c5Left, height: h))

            // 2–4. sütun değerleri (aynı satırdakiler birleşir)
            var values: [Values] = []
            for l in cv {
                let tokens = l.text.split(separator: " ").map(String.init)
                var v = values.last.flatMap { abs($0.y - l.y) < 5 ? $0 : nil } ?? Values(y: l.y)
                let isNew = values.last.map { abs($0.y - l.y) >= 5 } ?? true
                if tokens.count >= 3 {
                    v.cat = tokens[0]; v.inst = tokens[1]; v.req = tokens[2...].joined(separator: " ")
                } else {
                    // Tek tek gelen hücreler: x yerine sıraya göre doldur
                    for t in tokens {
                        if v.cat.isEmpty, t.range(of: #"^[A-D]$"#, options: .regularExpression) != nil { v.cat = t }
                        else if v.inst.isEmpty { v.inst = t }
                        else if v.req.isEmpty { v.req = t }
                    }
                }
                if isNew { values.append(v) } else { values[values.count - 1] = v }
            }

            // 1. sütun: madde ve alt madde satırları
            var codes: [CodeLine] = []
            var chapter = header.map { String($0.number.prefix(2)) } ?? ""
            for l in c1 {
                if MELParser.match(chapterRe, l.text) != nil {
                    chapter = String(l.text.prefix(2)); continue
                }
                if let m = MELParser.match(itemRe, l.text) {
                    chapter = String(m[0].prefix(2))
                    codes.append(CodeLine(y: l.y, code: m[0], isItem: true, title: m[1]))
                } else if let m = MELParser.match(subRe, l.text), !chapter.isEmpty {
                    codes.append(CodeLine(y: l.y, code: chapter + "-" + m[0], isItem: false, title: m[1]))
                } else if !codes.isEmpty {
                    codes[codes.count - 1].extra.append(l.text)
                }
            }
            // Değerler üstteki en yakın numara satırına
            for v in values where !v.cat.isEmpty {
                if let k = codes.lastIndex(where: { $0.y >= v.y - 6 }), codes[k].values == nil { codes[k].values = v }
            }

            var pageRows: [(index: Int, y: CGFloat)] = []
            for c in codes {
                let full = ([c.title] + c.extra).joined(separator: " ")
                let regs = applicability(full)
                let title = cleanTitle(full)
                if c.isItem && c.values == nil {
                    if header?.number != c.code { header = Header(number: c.code, title: title, applicable: regs) }
                    continue
                }
                if c.values == nil, let last = rows.indices.last, rows[last].code == c.code {
                    pageRows.append((last, c.y))          // önceki sayfadan devam
                    continue
                }
                let hdr = header.flatMap { c.code.hasPrefix(String($0.number.prefix(2))) ? $0 : nil }
                rows.append(Row(code: c.code,
                                number: c.isItem ? c.code : (hdr?.number ?? c.code),
                                headerTitle: c.isItem ? title : (hdr?.title ?? title),
                                subTitle: c.isItem ? "" : title,
                                cat: c.values?.cat ?? "", inst: c.values?.inst ?? "", req: c.values?.req ?? "",
                                applicable: regs.isEmpty ? (hdr?.applicable ?? []) : regs,
                                page: i, revision: revision))
                pageRows.append((rows.count - 1, c.y))
            }

            // 5. sütun: açıklama, üstündeki satıra ait; sayfanın başındakiler önceki sayfadan devam
            for l in c5 {
                if let r = pageRows.last(where: { $0.y >= l.y - 6 }) { rows[r.index].remarks.append(l.text) }
                else if !rows.isEmpty { rows[rows.count - 1].remarks.append(l.text) }
            }

            // Tablo altı: prosedür referansları ve alternate procedures
            if tableBottom > box.minY,
               let foot = page.selection(for: CGRect(x: box.minX, y: box.minY, width: box.width, height: tableBottom - box.minY))?.string {
                let targets = pageRows.isEmpty ? (rows.isEmpty ? [] : [rows.count - 1]) : Array(Set(pageRows.map(\.index)))
                let ops = section("OPERATIONAL PROCEDURES", foot).map { "(O) " + oneLine($0) }
                let maint = section("MAINTENANCE PROCEDURES", foot).map { "(M) " + oneLine($0) }
                let alt = section("ALTERNATE PROCEDURES", foot)
                for t in targets {
                    for ref in [ops, maint].compactMap({ $0 }) where !rows[t].refs.contains(ref) { rows[t].refs.append(ref) }
                    if let alt, !alt.isEmpty, !rows[t].alternate.contains(alt) { rows[t].alternate.append(alt) }
                }
            }
        }
        progress(1)

        var out: [MELEntry] = []
        for r in rows {
            let sub = MELSubItem(code: r.code, title: r.subTitle, interval: r.cat, installed: r.inst, required: r.req,
                                 text: join(r.remarks), refs: r.refs, page: r.page)
            out.append(MELEntry(kind: .item, number: r.number, title: r.headerTitle, ident: "B-\(r.code)",
                                revision: r.revision, applicable: r.applicable, subItems: [sub], page: r.page))
            for a in r.alternate {
                out.append(MELEntry(kind: .ops, number: r.code, title: "ALTERNATE PROCEDURES", ident: "B-ALT",
                                    revision: r.revision, applicable: r.applicable, text: a, page: r.page))
            }
        }
        return (out, aircraft)
    }

    // MARK: Yardımcılar

    private static func first(_ ns: NSString, _ labels: [String]) -> NSRange {
        for l in labels {
            let r = ns.range(of: l, options: .caseInsensitive)
            if r.location != NSNotFound { return r }
        }
        return NSRange(location: NSNotFound, length: 0)
    }

    private static func capture(_ pattern: String, _ s: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = MELParser.match(re, s), let v = m.first, !v.isEmpty else { return nil }
        return v
    }

    /// "AIRCRAFT: B737 MAX" / "AIRCRAFT:\nB737-800/-900ER"
    static func aircraftLabel(_ s: String) -> String? {
        if let r = s.range(of: #"B7[0-9]7\s?MAX"#, options: [.regularExpression, .caseInsensitive]) { return s[r].uppercased().replacingOccurrences(of: "B737MAX", with: "B737 MAX") }
        if let r = s.range(of: #"B7[0-9]7-[0-9]{3}[A-Z]{0,2}(?:\s?/\s?-?[0-9]{3}[A-Z]{0,2})*"#, options: .regularExpression) {
            return String(s[r]).replacingOccurrences(of: " ", with: "")
        }
        return nil
    }

    /// "(For TC- LAG, LAH, LAI, LAJ, LAK)" → [TC-LAG, TC-LAH, …]
    private static func applicability(_ text: String) -> [String] {
        guard let m = MELParser.match(forRe, text), let body = m.first else { return [] }
        let ns = body as NSString
        var prefix = "TC"
        var out: [String] = []
        for t in regTokenRe.matches(in: body, range: NSRange(location: 0, length: ns.length)) {
            if t.range(at: 1).location != NSNotFound {
                prefix = ns.substring(with: t.range(at: 1))
                out.append(prefix + "-" + ns.substring(with: t.range(at: 2)))
            } else {
                let tok = ns.substring(with: t.range(at: 3))
                if !["AND", "FOR", "ALL"].contains(tok) { out.append(prefix + "-" + tok) }
            }
        }
        return out
    }

    private static func cleanTitle(_ text: String) -> String {
        let ns = text as NSString
        let stripped = forRe.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns.length), withTemplate: "")
        return stripped.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    private static func section(_ name: String, _ text: String) -> String? {
        let pattern = NSRegularExpression.escapedPattern(for: name) + #"\s*:?\s*([\s\S]*?)(?=(?:OPERATIONAL|MAINTENANCE|ALTERNATE)\s+PROCEDURES|\z)"#
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = re.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) else { return nil }
        let body = (text as NSString).substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
        return body.isEmpty ? nil : body
    }

    private static func oneLine(_ s: String) -> String {
        (s.components(separatedBy: .newlines).first ?? s).trimmingCharacters(in: .whitespaces)
    }

    /// Satırları paragraflara birleştirir: madde işaretleri ve cümle sonları yeni satır.
    static func join(_ lines: [String]) -> String {
        var s = ""
        for l in lines {
            let starts = l.range(of: #"^([a-z]\)|\d+[.)]|•|-|Note|\()"#, options: .regularExpression) != nil
            if s.isEmpty { s = l }
            else if starts || s.hasSuffix(":") || s.hasSuffix(".") { s += "\n" + l }
            else { s += " " + l }
        }
        return s
    }
}
