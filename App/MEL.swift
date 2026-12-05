import Foundation
import PDFKit
import Vision
import UIKit

// MARK: - Model

/// MEL PDF'inden okunan bir blok. Ident öneki türü söyler: MI = madde, MO = operasyon prosedürü, MM = bakım prosedürü.
struct MELEntry: Codable, Hashable, Identifiable {
    enum Kind: String, Codable { case item, ops, maint }
    var id = UUID()
    var kind: Kind
    var number: String          // "33-40-01" (madde) ya da "33-40-04A" (prosedür)
    var title: String           // "NAV 1 Light"
    var ident: String           // "MI-33-40-00007645.0002001"
    var revision: String        // "19 JUL 19"
    var applicable: [String]    // boş = ALL
    var subItems: [MELSubItem] = []
    var text: String = ""       // prosedür metni (MO/MM)
    var page: Int? = nil        // PDF'teki sayfa (0'dan)

    var appliesToAll: Bool { applicable.isEmpty }
    func applies(to reg: String?) -> Bool {
        guard let reg = reg?.uppercased(), !reg.isEmpty else { return appliesToAll }
        return appliesToAll || applicable.contains(reg)
    }
}

struct MELSubItem: Codable, Hashable {
    var code: String            // "33-40-01B"
    var title: String           // "All NAV 2 lights operative"
    var interval = ""           // A/B/C/D
    var installed = ""
    var required = ""
    var placard = ""
    var text = ""               // orijinal İngilizce açıklama
    var refs: [String] = []     // "(o) Refer to OpsProc 33-40-04A …"
    var page: Int? = nil

    var hasOps: Bool { text.contains("(o)") || refs.contains { $0.hasPrefix("(o)") } }
    var hasMaint: Bool { text.contains("(m)") || refs.contains { $0.hasPrefix("(m)") } }
}

struct MELManual: Codable {
    var fileName: String
    var importedAt: Date
    var entries: [MELEntry]

    var itemCount: Int { entries.filter { $0.kind == .item }.count }
    var opsCount: Int { entries.filter { $0.kind == .ops }.count }
}

/// Uçuşa eklenen MEL maddesi (OFP'den ya da elle).
struct MELDefect: Codable, Hashable, Identifiable {
    var id = UUID()
    var code: String            // "33-40-01B"
    var ofpText: String = ""    // OFP'deki satır (MEL'de bulunamazsa gösterilir)
}

// MARK: - MEL PDF ayrıştırıcı

enum MELParser {
    private static let identRe = try! NSRegularExpression(pattern: #"^Ident\.?\s*:?\s*(M[IOM])-([A-Z0-9.\-]+)\s*(?:/\s*(.+))?$"#, options: [.caseInsensitive])
    private static let codeLineRe = try! NSRegularExpression(pattern: #"^(\d{2}-\d{2}-\d{2}[A-Z]?)\b\s*(.*)$"#)
    private static let subRe = try! NSRegularExpression(pattern: #"^(\d{2}-\d{2}-\d{2}[A-Z])\s+(.+)$"#)
    private static let regRe = try! NSRegularExpression(pattern: #"\b([A-Z0-9]{1,2}-[A-Z0-9]{3,5})\b"#)
    private static let tableLabels: Set<String> = ["repair interval", "nbr installed", "nbr required", "placard"]

    /// Sayfa üst/alt bilgisi ve filigran gibi gürültü satırları.
    private static func isNoise(_ l: String) -> Bool {
        let low = l.lowercased()
        if low.contains("uncontrolled copy") || low == "controlled copy" { return true }
        if low.range(of: #"^page\s*\d+(\s*(/|of)\s*\d+)?$"#, options: .regularExpression) != nil { return true }
        if low.range(of: #"^\d+\s*/\s*\d+$"#, options: .regularExpression) != nil { return true }
        return false
    }

    /// Sayfa ayracı: importPDF her sayfanın başına koyar, ayrıştırıcı sayfa numarasını buradan bilir.
    static let pageMarker = "\u{1E}PAGE:"

    static func parse(_ text: String) -> [MELEntry] {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !isNoise($0) }

        // Ident satırlarının hemen üstündeki madde başlıkları (açıklamaya karışmasın diye önce işaretlenir)
        var headerFor: [Int: (number: String, title: String)] = [:]
        var headerLines = Set<Int>()
        for (i, l) in lines.enumerated() where match(identRe, l) != nil {
            for j in stride(from: i - 1, through: max(0, i - 4), by: -1) {
                if lines[j].hasPrefix(pageMarker) { continue }
                if let m = match(codeLineRe, lines[j]) {
                    var title = m[1]
                    headerLines.insert(j)
                    if title.isEmpty, j + 1 < i { title = lines[j + 1]; headerLines.insert(j + 1) }
                    headerFor[i] = (m[0], title)
                    break
                }
            }
        }

        var out: [MELEntry] = []
        var cur: MELEntry?
        var sub: MELSubItem?
        var lastHeader: (number: String, title: String)?
        var inApplicable = false, inTable = false, inRefs = false
        var tableBuf: [String] = []

        func flushSub() {
            if let s = sub, cur != nil { cur!.subItems.append(s) }
            sub = nil; inTable = false; inRefs = false; tableBuf = []
        }
        func flush() {
            flushSub()
            if var c = cur {
                c.text = c.text.trimmingCharacters(in: .whitespacesAndNewlines)
                out.append(c)
            }
            cur = nil
        }
        func appendText(_ l: String, to s: inout String) {
            // "(o)" ile başlayan ya da önceki satır cümleyle bitmişse yeni satır; değilse boşlukla birleştir
            func isHeading(_ x: String) -> Bool { x.count > 3 && x == x.uppercased() && x.rangeOfCharacter(from: .letters) != nil }
            let lastLine = s.components(separatedBy: "\n").last ?? ""
            if s.isEmpty { s = l }
            else if isHeading(l) || isHeading(lastLine) { s += "\n" + l }
            else if l.hasPrefix("(") || s.hasSuffix(".") || s.hasSuffix(":") { s += "\n" + l }
            else { s += " " + l }
        }

        var page: Int?
        for (i, l) in lines.enumerated() {
            if l.hasPrefix(pageMarker) { page = Int(l.dropFirst(pageMarker.count)); continue }
            if let m = match(identRe, l) {
                flush()
                let kind: MELEntry.Kind = m[0].uppercased() == "MO" ? .ops : (m[0].uppercased() == "MM" ? .maint : .item)
                let h = headerFor[i] ?? lastHeader
                lastHeader = h
                cur = MELEntry(kind: kind, number: h?.number ?? "", title: h?.title ?? "",
                               ident: "\(m[0].uppercased())-\(m[1])", revision: m[2], applicable: [], page: page)
                inApplicable = false
                continue
            }
            if headerLines.contains(i) { continue }
            guard cur != nil else { continue }
            // Tek harfli satırlar genelde filigran parçası; tablo değerleri (C, 3, 0) hariç
            if l.count <= 2 && !inTable && !l.contains("(") { continue }

            if l.lowercased().hasPrefix("applicable to") {
                let rest = l.drop { $0 != ":" }.dropFirst().trimmingCharacters(in: .whitespaces)
                cur!.applicable = regs(rest)
                inApplicable = !rest.uppercased().hasPrefix("ALL")
                continue
            }
            if inApplicable {
                let r = regs(l)
                let leftover = l.replacingOccurrences(of: #"[A-Z0-9]{1,2}-[A-Z0-9]{3,5}|[,;\s]"#, with: "", options: .regularExpression)
                if !r.isEmpty && leftover.isEmpty { cur!.applicable += r; continue }
                inApplicable = false
            }

            if cur!.kind == .item {
                if let m = match(subRe, l), m[0].hasPrefix(cur!.number.isEmpty ? String(m[0].prefix(8)) : cur!.number) {
                    flushSub()
                    if cur!.number.isEmpty { cur!.number = String(m[0].prefix(8)) }
                    sub = MELSubItem(code: m[0], title: m[1], page: page)
                    continue
                }
                guard sub != nil else { continue }
                let low = l.lowercased()
                if low.hasPrefix("repair interval") { inTable = true; tableBuf = []; continue }
                if inTable {
                    if tableLabels.contains(low) { continue }
                    tableBuf += l.split(separator: " ").map(String.init).filter { !tableLabels.contains($0.lowercased()) }
                    if let p = tableBuf.firstIndex(where: { $0 == "Yes" || $0 == "No" }) {
                        let vals = Array(tableBuf[..<p])
                        sub!.interval = vals.first ?? ""
                        sub!.installed = vals.count > 1 ? vals[1] : ""
                        sub!.required = vals.count > 2 ? vals[2...].joined(separator: " ") : ""
                        sub!.placard = tableBuf[p]
                        inTable = false
                    } else if tableBuf.count > 8 { inTable = false }
                    continue
                }
                if low.hasPrefix("reference(s)") || low == "references" { inRefs = true; continue }
                if inRefs {
                    if l.hasPrefix("(") || sub!.refs.isEmpty { sub!.refs.append(l) }
                    else { sub!.refs[sub!.refs.count - 1] += " " + l }
                } else {
                    appendText(l, to: &sub!.text)
                }
            } else {
                appendText(l, to: &cur!.text)
            }
        }
        flush()
        return out.filter { !$0.number.isEmpty }
    }

    static func regs(_ s: String) -> [String] {
        let ns = s as NSString
        return regRe.matches(in: s, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range(at: 1)).uppercased() }
    }

    /// İlk yakalama gruplarını döndürür (eksik grup = "").
    static func match(_ re: NSRegularExpression, _ s: String) -> [String]? {
        let ns = s as NSString
        guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (1..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)).trimmingCharacters(in: .whitespaces) }
    }

    /// PDF bir MEL kitabı mı? İlk sayfalarda "Ident.: MI-" geçiyorsa evet.
    static func looksLikeManual(_ doc: PDFDocument) -> Bool {
        let n = min(doc.pageCount, 30)
        var hits = 0
        for i in 0..<n {
            if let s = doc.page(at: i)?.string {
                hits += s.components(separatedBy: "Ident").count - 1
                if hits >= 3 && s.contains("MI-") { return true }
            }
        }
        return false
    }
}

// MARK: - OFP MEL sayfası

enum OFPMelParser {
    private static let lineRe = try! NSRegularExpression(pattern: #"(?m)^\s*(\d{2}-\d{2}-\d{2}[A-Z]?)\b[ \t]*([^\n]*)$"#)
    private static let tcRe = try! NSRegularExpression(pattern: #"\b(TC-[A-Z]{3})\b"#)

    /// OFP metninden MEL maddelerini ve tescili çıkarır. "$B" ayraçları varsa sadece onların içine bakar.
    /// lenient: ekran görüntüsünden okunduysa sayfa başlığı aranmaz (kullanıcı MEL sayfasını kendisi seçti).
    static func parse(_ text: String, lenient: Bool = false) -> (reg: String?, items: [MELDefect]) {
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        // "$B" ayraçları listenin başında ve sonunda olabilir; aradaki TÜM madde satırları alınır
        var matches: [NSTextCheckingResult] = []
        let first = ns.range(of: "$B"), last = ns.range(of: "$B", options: .backwards)
        if first.location != NSNotFound {
            let end = last.location > first.location ? last.location : ns.length
            matches = lineRe.matches(in: text, range: NSRange(location: first.location, length: end - first.location))
        }
        if matches.isEmpty, lenient || isMelPage(text) { matches = lineRe.matches(in: text, range: range) }
        var seen = Set<String>()
        var items: [MELDefect] = []
        for m in matches {
            let code = ns.substring(with: m.range(at: 1))
            guard seen.insert(code).inserted else { continue }
            let desc = ns.substring(with: m.range(at: 2)).replacingOccurrences(of: #"\s{2,}"#, with: " · ", options: .regularExpression)
            items.append(MELDefect(code: code, ofpText: desc.trimmingCharacters(in: .whitespaces)))
        }
        let reg = tcRe.firstMatch(in: text, range: range).map { ns.substring(with: $0.range(at: 1)) }
        return (reg, items)
    }

    /// $B yoksa (ör. ekran görüntüsü okunurken kaçtıysa) sayfanın bir MEL sayfası olduğundan emin olmak için.
    private static func isMelPage(_ text: String) -> Bool {
        text.prefix(400).uppercased().contains("MEL") && text.count < 6000
    }

    /// Metin tanımada madde numarasındaki O/I/l karışmalarını düzeltir (33-40-O1B → 33-40-01B), "SB" → "$B".
    static func normalizeCodes(_ text: String) -> String {
        let re = try! NSRegularExpression(pattern: #"\b([0-9OIl]{2})\s?-\s?([0-9OIl]{2})\s?-\s?([0-9OIl]{2})([A-Z]?)\b"#)
        let ns = text as NSString
        var out = text
        for m in re.matches(in: text, range: NSRange(location: 0, length: ns.length)).reversed() {
            let parts = (1...3).map { ns.substring(with: m.range(at: $0)).replacingOccurrences(of: "O", with: "0").replacingOccurrences(of: "I", with: "1").replacingOccurrences(of: "l", with: "1") }
            let letter = m.range(at: 4).location == NSNotFound ? "" : ns.substring(with: m.range(at: 4))
            out = (out as NSString).replacingCharacters(in: m.range, with: parts.joined(separator: "-") + letter)
        }
        return out.replacingOccurrences(of: #"(?m)^\s*[S5]B\s*$"#, with: "$B", options: .regularExpression)
    }

    /// Ekran görüntüsündeki yazıyı cihaz içinde okur.
    static func recognize(_ image: UIImage) async -> String {
        guard let cg = image.cgImage else { return "" }
        return await withCheckedContinuation { cont in
            let req = VNRecognizeTextRequest { req, _ in
                // Aynı satırdaki parçalar (madde no, başlık, açıklama sütunları) soldan sağa birleştirilir
                let obs = (req.results as? [VNRecognizedTextObservation] ?? []).sorted { $0.boundingBox.midY > $1.boundingBox.midY }
                var rows: [[VNRecognizedTextObservation]] = []
                for o in obs {
                    if let last = rows.last?.first, abs(last.boundingBox.midY - o.boundingBox.midY) < max(last.boundingBox.height, o.boundingBox.height) * 0.5 {
                        rows[rows.count - 1].append(o)
                    } else {
                        rows.append([o])
                    }
                }
                let text = rows.map { $0.sorted { $0.boundingBox.minX < $1.boundingBox.minX }.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "  ") }
                    .joined(separator: "\n")
                cont.resume(returning: normalizeCodes(text))
            }
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = false
            req.recognitionLanguages = ["en-US"]
            DispatchQueue.global(qos: .userInitiated).async {
                try? VNImageRequestHandler(cgImage: cg).perform([req])
            }
        }
    }
}

// MARK: - Eşleştirme

struct MELMatch {
    var code: String
    var title: String               // madde başlığı ("NAV 1 Light")
    var subs: [MELSubItem]          // harf verildiyse tek alt madde
    var procedures: [MELEntry]      // MO blokları
    var revision: String
    var regVerified: Bool           // tescil "Applicable to" listesinde bulundu ya da ALL
    var itemPage: Int?              // PDF'teki madde sayfası
    var found: Bool { !subs.isEmpty || !procedures.isEmpty }
}

// MARK: - Depo (sadece bu cihazda)

@MainActor
final class MELStore: ObservableObject {
    static let shared = MELStore()

    @Published private(set) var manual: MELManual?
    @Published private(set) var importing = false
    private var index: [String: [MELEntry]] = [:]

    nonisolated private static var fileURL: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MEL", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("mel.json")
    }

    /// MEL PDF'inin bu cihazdaki kopyası (sayfaları açmak için).
    nonisolated static var pdfURL: URL { fileURL.deletingLastPathComponent().appendingPathComponent("mel.pdf") }
    var hasPages: Bool { FileManager.default.fileExists(atPath: Self.pdfURL.path) && manual?.entries.contains { $0.page != nil } == true }

    private init() {
        if let data = try? Data(contentsOf: Self.fileURL), let m = try? JSONDecoder().decode(MELManual.self, from: data) {
            setManual(m)
        }
    }

    private func setManual(_ m: MELManual?) {
        manual = m
        index = Dictionary(grouping: m?.entries ?? [], by: \.number)
    }

    /// En yeni revizyon tarihi (Ident satırlarından).
    var latestRevision: String? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "dd MMM yy"
        return manual?.entries.compactMap { e in f.date(from: e.revision).map { ($0, e.revision) } }.max { $0.0 < $1.0 }?.1
    }

    /// PDF'i arka planda okur; maddeler ve PDF'in kopyası sadece bu cihazda tutulur.
    func importPDF(_ url: URL) async throws -> Int {
        importing = true
        defer { importing = false }
        let name = url.lastPathComponent
        let entries: [MELEntry] = try await Task.detached(priority: .userInitiated) {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let doc = PDFDocument(url: url) else { throw MELError.unreadable }
            var text = ""
            for i in 0..<doc.pageCount { text += MELParser.pageMarker + "\(i)\n" + (doc.page(at: i)?.string ?? "") + "\n" }
            let e = MELParser.parse(text)
            guard e.contains(where: { $0.kind == .item }) else { throw MELError.noItems }
            // Sayfaları açabilmek için PDF'in kopyası (sadece bu cihazda)
            let dest = MELStore.pdfURL
            try? FileManager.default.removeItem(at: dest)
            try? FileManager.default.copyItem(at: url, to: dest)
            try? (dest as NSURL).setResourceValue(URLFileProtection.complete, forKey: .fileProtectionKey)
            return e
        }.value
        let m = MELManual(fileName: name, importedAt: Date(), entries: entries)
        let data = try JSONEncoder().encode(m)
        try data.write(to: Self.fileURL, options: [.atomic, .completeFileProtection])
        setManual(m)
        return m.itemCount
    }

    func delete() {
        try? FileManager.default.removeItem(at: Self.fileURL)
        try? FileManager.default.removeItem(at: Self.pdfURL)
        setManual(nil)
    }

    func match(_ code: String, reg: String?) -> MELMatch {
        let code = code.uppercased().trimmingCharacters(in: .whitespaces)
        let base = String(code.prefix(8))
        let letter = code.count > 8 ? code : nil

        let items = index[base, default: []].filter { $0.kind == .item }
        let forReg = items.filter { $0.applies(to: reg) }
        let pick = forReg.isEmpty ? items : forReg
        var subs = pick.flatMap(\.subItems)
        if let letter { subs = subs.filter { $0.code == letter } }

        let procKeys = letter.map { [$0] } ?? index.keys.filter { $0.hasPrefix(base) && $0.count > 8 }
        let procs = procKeys.flatMap { index[$0, default: []] }.filter { $0.kind == .ops }
        let procsForReg = procs.filter { $0.applies(to: reg) }

        return MELMatch(code: code,
                        title: pick.first?.title ?? "",
                        subs: subs,
                        procedures: procsForReg.isEmpty ? procs : procsForReg,
                        revision: pick.first?.revision ?? "",
                        regVerified: items.isEmpty || !forReg.isEmpty,
                        itemPage: subs.first?.page ?? pick.first?.page)
    }

    func search(_ q: String) -> [MELEntry] {
        guard let m = manual else { return [] }
        let q = q.trimmingCharacters(in: .whitespaces).lowercased()
        let items = m.entries.filter { $0.kind == .item }
        guard !q.isEmpty else { return Array(items.prefix(50)) }
        return items.filter { $0.number.contains(q) || $0.title.lowercased().contains(q) || $0.subItems.contains { $0.code.lowercased().contains(q) } }.prefix(50).map { $0 }
    }
}

enum MELError: LocalizedError {
    case unreadable, noItems
    var errorDescription: String? {
        switch self {
        case .unreadable: return L("PDF açılamadı.", "Couldn't open the PDF.")
        case .noItems: return L("Bu PDF'te MEL maddesi bulunamadı (\"Ident.: MI-\" satırları yok).", "No MEL items found in this PDF (no \"Ident.: MI-\" lines).")
        }
    }
}
