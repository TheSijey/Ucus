import Foundation

/// OFP'den ekibe söylenen bilgiler: yol boyu irtifa (rotanın altındaki "F290 NOKTA/F310 …") ve trip süresi.
struct OFPInfo: Codable, Hashable {
    struct Step: Codable, Hashable { var fix: String; var level: Int }
    var initialLevel: Int?          // 290
    var climbs: [Step] = []         // yol boyunca daha yükseğe geçilen noktalar
    var tripTime: String?           // "00:49"
    var tripFuel: String?           // "2414"

    var maxLevel: Int? { ([initialLevel].compactMap { $0 } + climbs.map(\.level)).max() }
    var isEmpty: Bool { initialLevel == nil && tripTime == nil }

    /// "FL290 → BIBAN FL310 → KUMRU FL330"
    var levelProfile: String? {
        guard let i = initialLevel else { return nil }
        return (["FL\(i)"] + climbs.map { "\($0.fix) FL\($0.level)" }).joined(separator: " → ")
    }

    /// "Trip 00:49" → "49 dk" / "1 sa 25 dk"
    var tripSpoken: String? {
        guard let t = tripTime else { return nil }
        let p = t.split(separator: ":").compactMap { Int($0) }
        guard p.count == 2 else { return t }
        return p[0] > 0 ? L("\(p[0]) sa \(p[1]) dk", "\(p[0]) h \(p[1]) min") : L("\(p[1]) dk", "\(p[1]) min")
    }
}

enum OFPInfoParser {
    private static let levelRe = try! NSRegularExpression(pattern: #"(?:^|\s)(?:([A-Z0-9]{2,7})/)?(?:[NMK]\d{4})?F(\d{3})(?=\s|$)"#)
    private static let tripRe = try! NSRegularExpression(pattern: #"\bTRIP\s+(\d{3,6})\s+(\d{1,2}:\d{2})\b"#)

    static func parse(_ text: String) -> OFPInfo? {
        var info = OFPInfo()
        let ns = text as NSString

        if let m = tripRe.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) {
            info.tripFuel = ns.substring(with: m.range(at: 1))
            info.tripTime = ns.substring(with: m.range(at: 2))
        }

        // İrtifa satırı rotanın altında, "DEST ALTN ROUTE"tan hemen önce
        let anchor = ns.range(of: "DEST ALTN ROUTE")
        if anchor.location != NSNotFound {
            let start = max(0, anchor.location - 1500)
            let region = ns.substring(with: NSRange(location: start, length: anchor.location - start))
            let rns = region as NSString
            let tokens = levelRe.matches(in: region, range: NSRange(location: 0, length: rns.length)).map { m -> (fix: String?, level: Int) in
                let fix = m.range(at: 1).location == NSNotFound ? nil : rns.substring(with: m.range(at: 1))
                return (fix, Int(rns.substring(with: m.range(at: 2))) ?? 0)
            }
            // Başlangıç: noktasız ilk "F290"; sonrasında daha yükseğe geçilen noktalar tırmanma, düşükler iniş
            if let first = tokens.firstIndex(where: { $0.fix == nil && $0.level >= 100 }) {
                var top = tokens[first].level
                info.initialLevel = top
                for t in tokens[(first + 1)...] {
                    if let fix = t.fix, t.level > top { info.climbs.append(.init(fix: fix, level: t.level)); top = t.level }
                }
            }
        }
        return info.isEmpty ? nil : info
    }
}

extension BriefingStore {
    /// OFP'deki irtifa ve trip süresini o günün uçuşuna kaydeder. Bulunduysa true.
    @discardableResult
    func addOFPInfo(from text: String, key: String) -> Bool {
        guard let info = OFPInfoParser.parse(text) else { return false }
        update(key) { $0.ofp = info }
        return true
    }
}
