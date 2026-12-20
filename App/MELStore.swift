import Foundation
import PDFKit

// MARK: - Eşleştirme

struct MELMatch {
    var code: String
    var title: String               // madde başlığı ("NAV 1 Light")
    var subs: [MELSubItem]          // harf/alt numara verildiyse tek alt madde
    var procedures: [MELEntry]      // Airbus MO blokları / Boeing alternate procedures
    var revision: String
    var regVerified: Bool           // tescil "Applicable to" / "(For …)" listesinde bulundu ya da hepsine uygun
    var itemPage: Int?              // PDF'teki madde sayfası
    var bookID: String?
    var bookLabel: String?
    var found: Bool { !subs.isEmpty || !procedures.isEmpty }
}

// MARK: - Depo (sadece bu cihazda, filo başına bir kitap)

@MainActor
final class MELStore: ObservableObject {
    static let shared = MELStore()

    @Published private(set) var books: [MELManual] = []
    @Published private(set) var importing = false
    @Published private(set) var progress: Double = 0
    private var index: [String: [String: [MELEntry]]] = [:]     // kitap → numara → bloklar

    nonisolated static var dir: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("MEL", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    nonisolated static func jsonURL(_ id: String) -> URL { dir.appendingPathComponent("book-\(id).json") }
    nonisolated static func pdfURL(_ id: String) -> URL { dir.appendingPathComponent("book-\(id).pdf") }

    private init() {
        migrateLegacy()
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.dir, includingPropertiesForKeys: nil)) ?? []
        books = files.filter { $0.lastPathComponent.hasPrefix("book-") && $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(MELManual.self, from: Data(contentsOf: $0)) }
            .sorted { $0.label < $1.label }
        rebuildIndex()
    }

    /// 2.11'deki tek kitap (mel.json / mel.pdf) yeni düzene taşınır.
    private func migrateLegacy() {
        let old = Self.dir.appendingPathComponent("mel.json")
        guard let data = try? Data(contentsOf: old), var m = try? JSONDecoder().decode(MELManual.self, from: data) else { return }
        m.id = "legacy"
        m.format = m.format ?? .airbus
        if let d = try? JSONEncoder().encode(m) { try? d.write(to: Self.jsonURL(m.id), options: [.atomic, .completeFileProtection]) }
        let oldPDF = Self.dir.appendingPathComponent("mel.pdf")
        if FileManager.default.fileExists(atPath: oldPDF.path) { try? FileManager.default.moveItem(at: oldPDF, to: Self.pdfURL(m.id)) }
        try? FileManager.default.removeItem(at: old)
    }

    private func rebuildIndex() {
        index = Dictionary(uniqueKeysWithValues: books.map { b in (b.id, Dictionary(grouping: b.entries, by: \.number)) })
    }

    func book(_ id: String?) -> MELManual? { books.first { $0.id == id } }
    func hasPages(_ id: String?) -> Bool {
        guard let id, let b = book(id) else { return false }
        return FileManager.default.fileExists(atPath: Self.pdfURL(id).path) && b.entries.contains { $0.page != nil }
    }

    // MARK: Kitap seçimi

    enum Family { case airbus, max, ng, other }

    /// CDM / AeroDataBox tip kodundan filo: 7M8, B38M → MAX; 738, 739, 73H → NG; 32Q, 320, A21N → Airbus.
    nonisolated static func family(ofType type: String) -> Family {
        let t = type.uppercased().replacingOccurrences(of: " ", with: "")
        if t.contains("MAX") || t.hasPrefix("7M") || ["38M", "39M", "B38M", "B39M", "37M"].contains(t) { return .max }
        if t.hasPrefix("73") || t.hasPrefix("B73") || t.contains("737") { return .ng }
        if t.hasPrefix("3") || t.hasPrefix("A3") || t.hasPrefix("A2") || t.hasPrefix("A1") { return .airbus }
        return .other
    }

    nonisolated static func family(of book: MELManual) -> Family {
        let l = book.label.uppercased()
        if l.contains("MAX") { return .max }
        if book.format == .boeing || l.contains("737") { return .ng }
        if book.format == .airbus || l.hasPrefix("A3") { return .airbus }
        return .other
    }

    /// Uçuşa uygun kitap: kullanıcının seçtiği, yoksa uçak tipine uyan, yoksa tescilin geçtiği, yoksa ilki.
    func book(forType type: String, reg: String?, preferred: String?) -> MELManual? {
        if let p = preferred, let b = book(p) { return b }
        guard books.count > 1 else { return books.first }
        let fam = Self.family(ofType: type)
        if fam != .other, let b = books.first(where: { Self.family(of: $0) == fam }) { return b }
        if let reg = reg?.uppercased(), !reg.isEmpty,
           let b = books.first(where: { $0.entries.contains { $0.applicable.contains(reg) } }) { return b }
        return books.first
    }

    // MARK: Yükleme

    /// PDF'i arka planda okur; maddeler ve PDF'in kopyası sadece bu cihazda tutulur.
    /// Aynı uçak için kitap varsa yeni revizyon onun yerine geçer.
    func importPDF(_ url: URL) async throws -> MELManual {
        importing = true
        progress = 0
        defer { importing = false }
        let name = url.lastPathComponent
        let newID = UUID().uuidString
        let parsed: (entries: [MELEntry], format: MELManual.Format, aircraft: String?) = try await Task.detached(priority: .userInitiated) {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let doc = PDFDocument(url: url) else { throw MELError.unreadable }
            guard let format = MELParser.detectFormat(doc) else { throw MELError.noItems }
            let report: @Sendable (Double) -> Void = { p in Task { @MainActor in MELStore.shared.progress = p } }
            let entries: [MELEntry]
            let aircraft: String?
            switch format {
            case .airbus:
                var text = ""
                for i in 0..<doc.pageCount {
                    text += MELParser.pageMarker + "\(i)\n" + (doc.page(at: i)?.string ?? "") + "\n"
                    if i % 50 == 0 { report(Double(i) / Double(max(doc.pageCount, 1))) }
                }
                entries = MELParser.parse(text)
                aircraft = MELParser.airbusAircraft(text)
            case .boeing:
                let r = BoeingMELParser.parse(doc, progress: report)
                entries = r.entries
                aircraft = r.aircraft
            }
            guard entries.contains(where: { $0.kind == .item }) else { throw MELError.noItems }
            // Sayfaları açabilmek için PDF'in kopyası (sadece bu cihazda)
            let dest = MELStore.pdfURL(newID)
            try? FileManager.default.removeItem(at: dest)
            try? FileManager.default.copyItem(at: url, to: dest)
            try? (dest as NSURL).setResourceValue(URLFileProtection.complete, forKey: .fileProtectionKey)
            return (entries, format, aircraft)
        }.value

        let m = MELManual(id: newID, fileName: name, importedAt: Date(), entries: parsed.entries, aircraft: parsed.aircraft, format: parsed.format)
        let data = try JSONEncoder().encode(m)
        try data.write(to: Self.jsonURL(m.id), options: [.atomic, .completeFileProtection])
        // Aynı uçağın eski revizyonu silinir
        for old in books where old.label == m.label { removeFiles(old.id) }
        books.removeAll { $0.label == m.label }
        books.append(m)
        books.sort { $0.label < $1.label }
        rebuildIndex()
        return m
    }

    func delete(_ id: String) {
        removeFiles(id)
        books.removeAll { $0.id == id }
        rebuildIndex()
    }

    private func removeFiles(_ id: String) {
        try? FileManager.default.removeItem(at: Self.jsonURL(id))
        try? FileManager.default.removeItem(at: Self.pdfURL(id))
    }

    /// En yeni revizyon tarihi.
    func latestRevision(_ b: MELManual) -> String? {
        let fs = ["dd MMM yy", "dd MMM yyyy", "d MMM yyyy"].map { fmt -> DateFormatter in
            let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = fmt; return f
        }
        let revs = Set(b.entries.map(\.revision)).compactMap { r -> (Date, String)? in
            for f in fs { if let d = f.date(from: r) { return (d, r) } }
            return nil
        }
        return revs.max { $0.0 < $1.0 }?.1
    }

    // MARK: Eşleştirme

    static func normalize(_ code: String) -> String {
        code.uppercased().replacingOccurrences(of: " ", with: "").trimmingCharacters(in: .whitespaces)
    }

    func match(_ rawCode: String, reg: String?, bookID: String?) -> MELMatch {
        let code = Self.normalize(rawCode)
        guard let b = book(bookID) ?? books.first, let idx = index[b.id] else {
            return MELMatch(code: code, title: "", subs: [], procedures: [], revision: "", regVerified: true, itemPage: nil, bookID: nil, bookLabel: nil)
        }
        let items = b.entries.filter { $0.kind == .item }

        // 1) Alt madde numarası birebir (33-40-01B, 35-21-02-01, 22-01A)
        var hits = items.filter { $0.subItems.contains { $0.code == code } }
        var exact = true
        // 2) Madde numarası (33-40-01 → tüm alt maddeleri)
        if hits.isEmpty { hits = idx[code, default: []].filter { $0.kind == .item }; exact = false }
        // 3) Önek (OFP harfsiz verdiyse)
        if hits.isEmpty { hits = items.filter { $0.subItems.contains { $0.code.hasPrefix(code) } }; exact = false }

        let forReg = hits.filter { $0.applies(to: reg) }
        let pick = forReg.isEmpty ? hits : forReg
        var subs = pick.flatMap(\.subItems)
        if exact { subs = subs.filter { $0.code == code } } else { subs = subs.filter { $0.code.hasPrefix(code) || pick.contains(where: { e in e.number == code }) } }
        // Aynı alt madde birden çok blokta (farklı tescil grupları) tekrar etmesin
        var seen = Set<String>()
        subs = subs.filter { seen.insert($0.code + $0.text).inserted }

        let subCodes = Set(subs.map(\.code))
        let procs = b.entries.filter { e in
            e.kind == .ops && (e.number == code || e.number.hasPrefix(code) || subCodes.contains(e.number))
        }
        let procsForReg = procs.filter { $0.applies(to: reg) }

        return MELMatch(code: code,
                        title: pick.first?.title ?? "",
                        subs: subs,
                        procedures: procsForReg.isEmpty ? procs : procsForReg,
                        revision: pick.first?.revision ?? "",
                        regVerified: hits.isEmpty || !forReg.isEmpty,
                        itemPage: subs.first?.page ?? pick.first?.page,
                        bookID: b.id,
                        bookLabel: b.label)
    }

    func search(_ q: String, bookID: String) -> [MELEntry] {
        guard let b = book(bookID) else { return [] }
        let q = q.trimmingCharacters(in: .whitespaces).lowercased()
        let items = b.entries.filter { $0.kind == .item }
        guard !q.isEmpty else { return Array(items.prefix(50)) }
        return items.filter { $0.number.lowercased().contains(q) || $0.title.lowercased().contains(q) || $0.subItems.contains { $0.code.lowercased().contains(q) || $0.title.lowercased().contains(q) } }
            .prefix(50).map { $0 }
    }
}

enum MELError: LocalizedError {
    case unreadable, noItems
    var errorDescription: String? {
        switch self {
        case .unreadable: return L("PDF açılamadı.", "Couldn't open the PDF.")
        case .noItems: return L("Bu PDF'te MEL maddesi bulunamadı (Airbus \"Ident.: MI-\" ya da Boeing \"REMARKS OR EXCEPTIONS\" tablosu yok).", "No MEL items found in this PDF (no Airbus \"Ident.: MI-\" lines or Boeing \"REMARKS OR EXCEPTIONS\" tables).")
        }
    }
}
