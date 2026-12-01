import Foundation
import SwiftUI
import UIKit

// MARK: - Veri

enum FinishKind: String, Codable, CaseIterable, Identifiable {
    case normal, cift, elden
    var id: String { rawValue }
    var title: String {
        switch self {
        case .normal: return "Normal"
        case .cift: return "Çift"
        case .elden: return "Elden"
        }
    }
}

struct PlayerRow: Codable, Equatable {
    var kalan: String = ""
    var acmadi: Bool = false
    var ciftGitti: Bool = false
    var ceza: Int = 0
}

enum EntryType: String, Codable { case el, ceza }

struct Entry: Codable, Identifiable, Equatable {
    var id = UUID()
    var type: EntryType
    /// El için: bitiren oyuncu (nil = kimse bitmedi)
    var bitiren: Int? = nil
    var kind: FinishKind = .normal
    var okey: Bool = false
    var rows: [PlayerRow] = Array(repeating: PlayerRow(), count: 4)
    var scores: [Int] = [0, 0, 0, 0]
    /// Ceza için: cezayı alan oyuncu ve (taş cezasıysa) taşın sayısı
    var player: Int? = nil
    var tas: Int? = nil

    var multiplier: Int {
        guard bitiren != nil else { return 1 }
        return (kind == .normal ? 1 : 2) * (okey ? 2 : 1)
    }
}

struct Rules: Codable, Equatable {
    var ceza = 101
    var acmadi = 202
    var bitis = 101
    var eller = 11
    var tasKat = 10
    var esli = false
    var ilk = 0
}

struct GameState: Codable {
    var names = ["Oyuncu 1", "Oyuncu 2", "Oyuncu 3", "Oyuncu 4"]
    var rules = Rules()
    var log: [Entry] = []
}

// MARK: - Oyun

final class Game: ObservableObject {
    @Published var state: GameState {
        didSet { save() }
    }

    private static let key = "okey101.state.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: Game.key),
           let s = try? JSONDecoder().decode(GameState.self, from: data) {
            state = s
        } else {
            state = GameState()
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: Game.key)
        }
    }

    // Hesaplar
    var totals: [Int] {
        var t = [0, 0, 0, 0]
        for e in state.log {
            for i in 0..<4 where i < e.scores.count { t[i] += e.scores[i] }
        }
        return t
    }

    var handCount: Int { state.log.filter { $0.type == .el }.count }

    var isDone: Bool { state.rules.eller > 0 && handCount >= state.rules.eller }

    func dealer(forHand k: Int) -> Int { ((state.rules.ilk + k) % 4 + 4) % 4 }

    var currentDealer: Int { dealer(forHand: handCount) }

    func setDealer(_ p: Int) {
        state.rules.ilk = ((p - handCount) % 4 + 4) % 4
    }

    func rank(of i: Int) -> Int {
        let t = totals
        return (t.sorted().firstIndex(of: t[i]) ?? 0) + 1
    }

    /// Bu girişten önce kaç el oynandı (0'dan başlar)
    func handNumber(before id: UUID) -> Int {
        var k = 0
        for e in state.log {
            if e.id == id { break }
            if e.type == .el { k += 1 }
        }
        return k
    }

    func score(_ e: Entry, player i: Int) -> Int {
        let r = state.rules
        let row = e.rows[i]
        let m = e.multiplier
        let pen = row.ceza * r.ceza
        if e.bitiren == i { return -r.bitis * m + pen }
        if row.acmadi { return r.acmadi * m + pen }
        let v = Int(row.kalan.trimmingCharacters(in: .whitespaces)) ?? 0
        return v * (row.ciftGitti ? 2 : 1) * m + pen
    }

    // Değişiklikler
    @discardableResult
    func addPenalty(player i: Int) -> UUID {
        var s = [0, 0, 0, 0]
        s[i] = state.rules.ceza
        let e = Entry(type: .ceza, scores: s, player: i)
        state.log.append(e)
        return e.id
    }

    @discardableResult
    func addTilePenalty(player i: Int, tile n: Int) -> UUID {
        var s = [0, 0, 0, 0]
        s[i] = n * state.rules.tasKat
        let e = Entry(type: .ceza, scores: s, player: i, tas: n)
        state.log.append(e)
        return e.id
    }

    func saveHand(_ e: Entry) {
        var entry = e
        entry.scores = (0..<4).map { score(e, player: $0) }
        if let idx = state.log.firstIndex(where: { $0.id == e.id }) {
            state.log[idx] = entry
        } else {
            state.log.append(entry)
        }
    }

    func delete(_ id: UUID) {
        state.log.removeAll { $0.id == id }
    }

    func undoLast() {
        if !state.log.isEmpty { state.log.removeLast() }
    }

    func newGame() {
        state.log = []
    }

    var winnerText: String {
        let t = totals, n = state.names
        if state.rules.esli {
            let a = t[0] + t[2], b = t[1] + t[3]
            if a == b { return "Berabere" }
            return a < b ? "\(n[0]) & \(n[2])" : "\(n[1]) & \(n[3])"
        }
        let best = t.min() ?? 0
        return (0..<4).filter { t[$0] == best }.map { n[$0] }.joined(separator: " & ")
    }

    var summaryText: String {
        let t = totals
        let order = (0..<4).sorted { t[$0] < t[$1] }
        var lines = ["101 Okey · \(handCount) el"]
        for (k, i) in order.enumerated() { lines.append("\(k + 1). \(state.names[i]): \(t[i])") }
        if state.rules.esli {
            lines.append("\(state.names[0]) & \(state.names[2]): \(t[0] + t[2])")
            lines.append("\(state.names[1]) & \(state.names[3]): \(t[1] + t[3])")
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - Görünüm yardımcıları

enum Palette {
    static let felt = Color(red: 0.11, green: 0.42, blue: 0.26)
    static let feltDark = Color(red: 0.06, green: 0.24, blue: 0.15)
    static let tile = Color(red: 0.98, green: 0.96, blue: 0.89)
    static let tileEdge = Color(red: 0.84, green: 0.80, blue: 0.66)
    static let accent = Color(red: 1.0, green: 0.82, blue: 0.25)
    static let players: [Color] = [
        Color(red: 0.77, green: 0.13, blue: 0.19),  // kırmızı
        Color(red: 0.11, green: 0.31, blue: 0.68),  // mavi
        Color(red: 0.11, green: 0.11, blue: 0.11),  // siyah
        Color(red: 0.70, green: 0.40, blue: 0.0)    // sarı
    ]
    /// Koyu zeminde okunur oyuncu rengi
    static func onSurface(_ i: Int) -> Color {
        i == 2 ? Color.primary : players[i]
    }
}

func fmt(_ n: Int) -> String { n < 0 ? "−\(-n)" : "\(n)" }

enum Haptic {
    static func tap() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}
