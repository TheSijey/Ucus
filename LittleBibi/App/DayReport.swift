import SwiftUI
import UIKit

/// Bir günün toplamları. Tamamı girilmiş kayıtlardan hesaplanır.
struct DayReport {
    let day: Date
    /// Rapor o günün sonuna, bugünse şu ana kadar.
    let until: Date
    let summary: Summary
    let meals: [Meal]
    var nursingOnly = 0
    var bottleOnly = 0
    var mixed = 0
    var leftSeconds = 0
    var rightSeconds = 0
    /// İçeriğe göre biberon: (ad, adet, ml)
    var bottles: [(title: String, count: Int, ml: Int)] = []
    var wetOnly = 0
    var dirtyOnly = 0
    var both = 0
    let diapers: [Entry]
    let sleeps: [(start: Date, end: Date)]
    let isEmpty: Bool

    init(day anyTime: Date, entries: [Entry], now: Date) {
        let cal = Calendar.current
        let start = cal.startOfDay(for: anyTime)
        let next = cal.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        // Tam gece yarısındaki kayıt yalnızca yeni günde sayılsın.
        let last = min(next.addingTimeInterval(-0.001), max(now, start))
        day = start
        until = last
        summary = Summary.make(entries, from: start, to: last)
        let inDay = entries.filter { $0.start >= start && $0.start <= last }
        meals = Meals.group(inDay)
        for meal in meals {
            let hasNursing = meal.entries.contains { $0.kind == .nursing }
            let hasBottle = meal.entries.contains { $0.kind == .bottle }
            if hasNursing && hasBottle { mixed += 1 } else if hasNursing { nursingOnly += 1 } else { bottleOnly += 1 }
        }
        for e in inDay where e.kind == .nursing {
            leftSeconds += e.leftSeconds
            rightSeconds += e.rightSeconds
        }
        let contents: [(BottleContent?, String)] = [(.formula, "Mama"), (.breastMilk, "Biberonla anne sütü"), (nil, "Biberon, içeriği girilmemiş")]
        for (content, title) in contents {
            let list = inDay.filter { $0.kind == .bottle && $0.bottleContent == content }
            if !list.isEmpty {
                bottles.append((title: title, count: list.count, ml: list.reduce(0) { $0 + ($1.amountML ?? 0) }))
            }
        }
        diapers = inDay.filter { $0.kind == .diaper }
        for e in diapers {
            switch e.diaper ?? .wet {
            case .wet: wetOnly += 1
            case .dirty: dirtyOnly += 1
            case .both: both += 1
            }
        }
        sleeps = entries.filter { $0.kind == .sleep }.compactMap { e in
            let a = max(e.start, start)
            let b = min(e.end ?? last, last)
            return b > a ? (start: a, end: b) : nil
        }
        isEmpty = inDay.isEmpty && sleeps.isEmpty
    }
}

/// Gün raporu ekranı; oklarla günler arasında geçilir, resim olarak paylaşılır.
struct DayReportView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State var day: Date
    @State private var shared: SharedImage?

    private struct SharedImage: Identifiable {
        let id = UUID()
        let image: UIImage
    }

    var body: some View {
        let cal = Calendar.current
        let now = Date()
        let report = DayReport(day: day, entries: store.entries, now: now)
        let vitamin = store.vitaminMark(on: report.day)?.givenAt
        let first = store.entries.map(\.start).min() ?? now
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    HStack {
                        arrow("chevron.left", label: "Önceki gün", enabled: report.day > cal.startOfDay(for: first)) { move(-1) }
                        Spacer()
                        VStack(spacing: 2) {
                            Text(Fmt.day(report.day))
                                .font(.headline)
                                .foregroundStyle(Theme.ink)
                            if cal.isDateInToday(report.day) {
                                Text("Şu ana kadar")
                                    .font(.caption)
                                    .foregroundStyle(Theme.muted)
                            }
                        }
                        Spacer()
                        arrow("chevron.right", label: "Sonraki gün", enabled: report.day < cal.startOfDay(for: now)) { move(1) }
                    }
                    if report.isEmpty {
                        Card {
                            Text("Bu gün için kayıt yok.")
                                .font(.subheadline)
                                .foregroundStyle(Theme.muted)
                        }
                    } else {
                        DayReportCards(report: report, vitaminAt: vitamin, showVitamin: store.profile.birthDate != nil)
                    }
                }
                .padding(16)
            }
            .background(Theme.bg.ignoresSafeArea())
            .navigationTitle("Gün raporu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Kapat") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        share(report, vitamin: vitamin, now: now)
                    } label: {
                        Label("Paylaş", systemImage: "square.and.arrow.up")
                    }
                    .disabled(report.isEmpty)
                }
            }
            .sheet(item: $shared) { item in
                ActivitySheet(items: [item.image])
                    .presentationDetents([.medium, .large])
            }
        }
    }

    private func arrow(_ symbol: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.headline)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private func move(_ days: Int) {
        day = Calendar.current.date(byAdding: .day, value: days, to: day) ?? day
    }

    /// Paylaşılan resim her zaman açık renkli; doktorun ekranında ve baskıda rahat okunur.
    private func share(_ report: DayReport, vitamin: Date?, now: Date) {
        let name = store.profile.babyName
        let isToday = Calendar.current.isDateInToday(report.day)
        let page = VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name.isEmpty ? "Gün raporu" : "\(name) · Gün raporu")
                    .font(.title3.bold())
                    .foregroundStyle(Theme.ink)
                Text(Fmt.date(report.day) + (isToday ? ", saat \(Fmt.time(now)) itibarıyla" : ""))
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
            }
            DayReportCards(report: report, vitaminAt: vitamin, showVitamin: store.profile.birthDate != nil)
            Text("LittleBabbi")
                .font(.caption)
                .foregroundStyle(Theme.muted)
        }
        .padding(18)
        .frame(width: 400)
        .background(Theme.bg)
        .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: page)
        renderer.scale = 3
        renderer.isOpaque = true
        if let image = renderer.uiImage { shared = SharedImage(image: image) }
    }
}

/// Raporun kartları; hem ekranda hem paylaşılan resimde kullanılır.
private struct DayReportCards: View {
    let report: DayReport
    let vitaminAt: Date?
    let showVitamin: Bool

    private let nursingColor = Theme.primary
    private let bottleColor = Theme.feedInk
    private let mixedColor = Theme.noteInk
    private let wetColor = Theme.diaperInk
    private let dirtyColor = Theme.feedInk
    private let bothColor = Theme.burpInk

    var body: some View {
        VStack(spacing: 14) {
            feeding
            diapers
            others
            flow
        }
    }

    private var feeding: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                title("Beslenme", value: "\(report.meals.count) öğün", kind: .nursing)
                if !report.meals.isEmpty {
                    bar([(report.nursingOnly, nursingColor), (report.bottleOnly, bottleColor), (report.mixed, mixedColor)])
                    row("Yalnızca emzirme", "\(report.nursingOnly) öğün", dot: nursingColor)
                    row("Yalnızca biberon", "\(report.bottleOnly) öğün", dot: bottleColor)
                    row("Emzirme ve biberon", "\(report.mixed) öğün", dot: mixedColor)
                    Divider().overlay(Theme.line)
                    if report.summary.nursingCount > 0 {
                        row("Emzirme süresi", Fmt.duration(report.summary.nursingSeconds))
                        row("Sol / Sağ", "\(Fmt.duration(Double(report.leftSeconds))) / \(Fmt.duration(Double(report.rightSeconds)))")
                    }
                    ForEach(report.bottles, id: \.title) { b in
                        row(b.title, "\(b.count) biberon · \(b.ml) ml")
                    }
                }
            }
        }
    }

    private var diapers: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                title("Alt değiştirme", value: "\(report.diapers.count) kez", kind: .diaper)
                if !report.diapers.isEmpty {
                    bar([(report.wetOnly, wetColor), (report.dirtyOnly, dirtyColor), (report.both, bothColor)])
                    row("Islak", "\(report.wetOnly)", dot: wetColor)
                    row("Kirli", "\(report.dirtyOnly)", dot: dirtyColor)
                    row("İkisi de", "\(report.both)", dot: bothColor)
                }
            }
        }
    }

    private var others: some View {
        Card {
            VStack(spacing: 8) {
                row("Uyku", report.summary.sleepSeconds > 0 ? Fmt.duration(report.summary.sleepSeconds) : "Kayıt yok")
                row("Gaz", "\(report.summary.burps) kez")
                if showVitamin {
                    row("D vitamini", vitaminAt.map { "Verildi, \(Fmt.time($0))" } ?? "İşaretlenmedi")
                }
            }
        }
    }

    private var flow: some View {
        Card {
            VStack(alignment: .leading, spacing: 8) {
                Text("Günün akışı")
                    .font(.headline)
                    .foregroundStyle(Theme.ink)
                lane("Öğün", marks: report.meals.map { (at: $0.start, color: mealColor($0)) })
                lane("Bez", marks: report.diapers.map { (at: $0.start, color: diaperColor($0)) })
                lane("Uyku", spans: report.sleeps)
                HStack {
                    ForEach(["00", "06", "12", "18", "24"], id: \.self) { h in
                        Text(h)
                        if h != "24" { Spacer() }
                    }
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(Theme.muted)
                .padding(.leading, 52)
            }
        }
        .accessibilityHidden(true)
    }

    private func mealColor(_ meal: Meal) -> Color {
        let kinds = Set(meal.entries.map(\.kind))
        if kinds.count > 1 { return mixedColor }
        return kinds.contains(.nursing) ? nursingColor : bottleColor
    }

    private func diaperColor(_ e: Entry) -> Color {
        switch e.diaper ?? .wet {
        case .wet: return wetColor
        case .dirty: return dirtyColor
        case .both: return bothColor
        }
    }

    private func title(_ text: String, value: String, kind: EntryKind) -> some View {
        HStack(spacing: 8) {
            Image(systemName: kind.symbol)
                .foregroundStyle(Theme.tileInk(kind))
            Text(text)
                .font(.headline)
                .foregroundStyle(Theme.ink)
            Spacer()
            Text(value)
                .font(.title3.bold())
                .foregroundStyle(Theme.ink)
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ label: String, _ value: String, dot: Color? = nil) -> some View {
        HStack(spacing: 8) {
            if let dot {
                Circle().fill(dot).frame(width: 9, height: 9)
            }
            Text(label)
                .foregroundStyle(Theme.muted)
            Spacer(minLength: 8)
            Text(value)
                .foregroundStyle(Theme.ink)
                .multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }

    private func bar(_ parts: [(Int, Color)]) -> some View {
        let shown = parts.filter { $0.0 > 0 }
        let total = max(1, shown.reduce(0) { $0 + $1.0 })
        return GeometryReader { geo in
            let usable = geo.size.width - CGFloat(max(0, shown.count - 1)) * 2
            HStack(spacing: 2) {
                ForEach(Array(shown.enumerated()), id: \.offset) { _, part in
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(part.1)
                        .frame(width: max(0, usable * CGFloat(part.0) / CGFloat(total)))
                }
            }
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }

    private func fraction(_ date: Date) -> CGFloat {
        CGFloat(min(1, max(0, date.timeIntervalSince(report.day) / 86_400)))
    }

    private func lane(_ label: String, marks: [(at: Date, color: Color)] = [], spans: [(start: Date, end: Date)] = []) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(Theme.muted)
                .frame(width: 44, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Theme.line)
                    ForEach(Array(spans.enumerated()), id: \.offset) { _, s in
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(Theme.sleepInk)
                            .frame(width: max(3, (fraction(s.end) - fraction(s.start)) * geo.size.width), height: 10)
                            .offset(x: fraction(s.start) * geo.size.width)
                    }
                    ForEach(Array(marks.enumerated()), id: \.offset) { _, m in
                        Capsule()
                            .fill(m.color)
                            .frame(width: 5, height: 12)
                            .offset(x: fraction(m.at) * (geo.size.width - 5))
                    }
                }
            }
            .frame(height: 18)
        }
    }
}

/// Apple'ın paylaşım penceresi.
private struct ActivitySheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
