import SwiftUI

/// Tek bir sheet(item:) ile açılan kayıt formları.
struct EditorTarget: Identifiable {
    let id = UUID()
    let entry: Entry
    let isNew: Bool
}

struct TodayView: View {
    @EnvironmentObject private var store: Store
    @Binding var showNursing: Bool
    @State private var showReport = false
    @State private var showGuide = false
    @State private var editor: EditorTarget?
    @State private var toast: String?
    @State private var toastID = 0

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let now = context.date
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        header(now: now)
                        if let n = store.nursing {
                            nursingBanner(n)
                        }
                        statusCard(now: now)
                        Text("Hızlı kayıt")
                            .font(.headline)
                            .foregroundStyle(Theme.ink)
                        quickGrid
                        handoverCard(now: now)
                        healthCard(now: now)
                        medsCard(now: now)
                        guideCard(now: now)
                        todayList(now: now)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
                }
                .background(Theme.bg.ignoresSafeArea())
            }
            .toolbar(.hidden, for: .navigationBar)
            .overlay(alignment: .bottom) {
                if let toast {
                    Text(toast)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)
                        .background(Color(hex: 0x35274F), in: Capsule())
                        .padding(.bottom, 12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .accessibilityAddTraits(.isStaticText)
                }
            }
            .sheet(item: $editor) { target in
                EntryEditor(entry: target.entry, isNew: target.isNew)
            }
        }
    }

    // MARK: Parçalar

    private func header(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(now.formatted(.dateTime.day().month(.wide).weekday(.wide)))
                .font(.subheadline)
                .foregroundStyle(Theme.muted)
            Text(title(now: now))
                .font(.largeTitle.bold())
                .foregroundStyle(Theme.ink)
        }
        .padding(.top, 12)
        .accessibilityElement(children: .combine)
    }

    private func title(now: Date) -> String {
        let name = store.profile.babyName.isEmpty ? "Bebeğimiz" : store.profile.babyName
        if let birth = store.profile.birthDate {
            let age = Fmt.age(birth: birth, now: now)
            return age.isEmpty ? name : "\(name) · \(age)"
        }
        return name
    }

    private func nursingBanner(_ n: ActiveNursing) -> some View {
        Button {
            showNursing = true
        } label: {
            HStack {
                Image(systemName: "heart.fill")
                VStack(alignment: .leading, spacing: 2) {
                    Text(n.isRunning ? (store.nursingStarter.map { "\($0) emziriyor" } ?? "Emzirme devam ediyor") : "Emzirme duraklatıldı")
                        .font(.subheadline.weight(.bold))
                    Text("\(n.side?.title ?? "") meme · sayaca dönmek için dokunun")
                        .font(.footnote)
                }
                Spacer()
                Image(systemName: "chevron.right")
            }
            .foregroundStyle(Theme.onPrimary)
            .padding(14)
            .background(Theme.primary, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    /// Bu haftanın (12 haftadan sonra bu ayın) rehberi.
    @ViewBuilder
    private func guideCard(now: Date) -> some View {
        if let birth = store.profile.birthDate, let index = Guide.index(birth: birth, now: now) {
            let stage = Guide.stages[index]
            let left = stage.tasks.filter { !store.isDone($0.key) }.count
            Button {
                showGuide = true
            } label: {
                Card {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("\(stage.isWeek ? "Bu hafta" : "Bu dönem") · \(stage.title)")
                                .font(.headline)
                                .foregroundStyle(Theme.ink)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(Theme.muted)
                        }
                        if let first = stage.baby.first {
                            Text(first)
                                .font(.subheadline)
                                .foregroundStyle(Theme.ink)
                                .multilineTextAlignment(.leading)
                        }
                        Text(left == 0 ? "Yapılacakların hepsi tamam" : "\(left) yapılacak var")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(left == 0 ? Theme.burpInk : Theme.sleepInk)
                    }
                }
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $showGuide) {
                NavigationStack {
                    GuideList()
                        .background(Theme.bg.ignoresSafeArea())
                        .navigationTitle("Hafta hafta rehber")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Kapat") { showGuide = false }
                            }
                        }
                }
                .environmentObject(store)
            }
        }
    }

    /// Annenin bugünkü ilaçları. İlaç girildiyse görünür.
    @ViewBuilder
    private func medsCard(now: Date) -> some View {
        let today = store.doses(on: now)
        if !today.isEmpty {
            Card {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Annenin ilaçları")
                            .font(.headline)
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        Text("\(today.filter { $0.taken != nil }.count)/\(today.count)")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Theme.muted)
                    }
                    ForEach(Array(today.enumerated()), id: \.offset) { _, item in
                        DoseRow(med: item.med, minute: item.minute, taken: item.taken, day: now)
                    }
                }
            }
        }
    }

    /// D vitamini, sıradaki kontrol ve bekleyen sorular. Yalnızca doğumdan sonra görünür.
    @ViewBuilder
    private func healthCard(now: Date) -> some View {
        if store.profile.birthDate != nil {
            let mark = store.vitaminMark(on: now)
            let openQuestions = store.questions.filter { !$0.answered }.count
            Card {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Sağlık")
                        .font(.headline)
                        .foregroundStyle(Theme.ink)
                    Button {
                        store.setVitamin(given: mark == nil, on: now)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: mark == nil ? "circle" : "checkmark.circle.fill")
                                .font(.title3)
                                .foregroundStyle(mark == nil ? Theme.muted : Theme.burpInk)
                            Text(mark.map { "D vitamini bugün verildi · \(Fmt.time($0.givenAt))" } ?? "D vitamini bugün verilmedi")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.ink)
                            Spacer()
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(mark == nil ? "Verildi olarak işaretle" : "İşareti kaldır")
                    if let next = store.nextScheduleItem() {
                        Text("Sıradaki: \(next.item.title) · \(Fmt.relativeDay(next.due, now: now))\(openQuestions > 0 ? " · \(openQuestions) soru hazır" : "")")
                            .font(.footnote)
                            .foregroundStyle(Theme.muted)
                    }
                }
            }
        }
    }

    private func statusCard(now: Date) -> some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                Text("Son beslenme")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.muted)
                if let meal = store.lastMeal {
                    Text(Fmt.ago(meal.start, now: now))
                        .font(.system(.largeTitle, design: .rounded).weight(.bold))
                        .foregroundStyle(Theme.ink)
                    Text("\(Fmt.time(meal.start)) öğün · \(meal.detail)")
                        .font(.subheadline)
                        .foregroundStyle(Theme.ink)
                    if store.nursing == nil, let due = Reminders.nextFeed(after: meal) {
                        Label(due > now
                              ? "Sıradaki beslenme yaklaşık \(Fmt.time(due)) · \(Fmt.duration(due.timeIntervalSince(now))) sonra"
                              : "Sıradaki beslenme zamanı geldi · \(Fmt.time(due))",
                              systemImage: "clock")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(due > now ? Theme.feedInk : Theme.noteInk)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(due > now ? Theme.feed : Theme.note, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    if let last = store.lastNursing, let side = last.lastSide {
                        Text(store.suggestedSide.map { "Sıradaki öneri: \($0.title) · son biten taraf \(side.title)" } ?? "Son emzirilen taraf: \(side.title)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.sleepInk)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.sleep, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                } else {
                    Text("Henüz kayıt yok")
                        .font(.title2.bold())
                        .foregroundStyle(Theme.ink)
                    Text("İlk kaydı aşağıdaki butonlardan ekleyebilirsiniz.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                }
                HStack(spacing: 8) {
                    chip(store.lastDiaper.map { "Son bez · \(Fmt.ago($0.start, now: now))" } ?? "Bez kaydı yok")
                    chip(store.activeSleep.map { "Uyuyor · \(Fmt.duration(now.timeIntervalSince($0.start)))" } ?? "Uyanık")
                }
            }
        }
    }

    private func chip(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.bg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var quickGrid: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            quickButton("Emzirme", symbol: "heart.fill", kind: .nursing) {
                showNursing = true
            }
            .contextMenu {
                Button {
                    showNursing = true
                } label: {
                    Label("Sayaçla başlat", systemImage: "timer")
                }
                Button {
                    editor = EditorTarget(entry: Entry(kind: .nursing, start: Date().addingTimeInterval(-15 * 60)), isNew: true)
                } label: {
                    Label("Elle gir", systemImage: "square.and.pencil")
                }
            }
            quickButton("Biberon", symbol: "waterbottle.fill", kind: .bottle) {
                var e = Entry(kind: .bottle, start: Date())
                e.amountML = store.lastBottle?.amountML ?? 60
                e.bottleContent = store.lastBottle?.bottleContent ?? .formula
                editor = EditorTarget(entry: e, isNew: true)
            }
            quickButton("Bez", symbol: "drop.fill", kind: .diaper) {
                var e = Entry(kind: .diaper, start: Date())
                e.diaper = .wet
                editor = EditorTarget(entry: e, isNew: true)
            }
            quickButton(store.activeSleep == nil ? "Uyudu" : "Uyandı", symbol: store.activeSleep == nil ? "moon.zzz.fill" : "sun.max.fill", kind: .sleep) {
                if store.activeSleep == nil {
                    store.startSleep()
                    show("Uyku başladı")
                } else {
                    store.endSleep()
                    show("Uyku kaydedildi")
                }
            }
            quickButton("Gaz çıktı", symbol: "wind", kind: .burp) {
                store.logBurp()
                show("Gaz kaydedildi")
            }
            quickButton("Not", symbol: "square.and.pencil", kind: .note) {
                editor = EditorTarget(entry: Entry(kind: .note, start: Date()), isNew: true)
            }
        }
    }

    private func quickButton(_ title: String, symbol: String, kind: EntryKind, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.title2.weight(.semibold))
                Text(title)
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(Theme.tileInk(kind))
            .frame(maxWidth: .infinity, minHeight: 84)
            .background(Theme.tile(kind), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func handoverCard(now: Date) -> some View {
        let s = store.summary(from: now.addingTimeInterval(-4 * 3600), to: now)
        let day = store.summary(from: Calendar.current.startOfDay(for: now), to: now)
        return Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Nöbet devri")
                        .font(.headline)
                        .foregroundStyle(Theme.ink)
                    Spacer()
                    Text("Son 4 saat")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    metric("\(s.mealCount) öğün", feedDetail(s), kind: .nursing)
                    metric("\(s.diapers) bez", "\(s.wet) ıslak · \(s.dirty) kirli", kind: .diaper)
                    metric(s.sleepSeconds > 0 ? Fmt.duration(s.sleepSeconds) : "Uyku yok", "Uyku", kind: .sleep)
                    metric("\(s.burps) kez", "Gaz", kind: .burp)
                }
                Divider().overlay(Theme.line)
                Text("Bugün toplam: \(day.mealCount) öğün · \(day.wet) ıslak, \(day.dirty) kirli bez · uyku \(day.sleepSeconds > 0 ? Fmt.duration(day.sleepSeconds) : "yok")")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
                Button {
                    showReport = true
                } label: {
                    Label("Günün raporu", systemImage: "chart.bar.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.primary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Theme.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .sheet(isPresented: $showReport) {
                    DayReportView(day: Date())
                }
            }
        }
    }

    private func feedDetail(_ s: Summary) -> String {
        var parts: [String] = []
        if s.nursingCount > 0 { parts.append("Emzirme \(Fmt.duration(s.nursingSeconds))") }
        if s.bottleCount > 0 { parts.append("Biberon \(s.bottleML) ml") }
        return parts.isEmpty ? "Kayıt yok" : parts.joined(separator: " · ")
    }

    private func metric(_ value: String, _ label: String, kind: EntryKind) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.headline)
                .foregroundStyle(Theme.tileInk(kind))
            Text(label)
                .font(.caption)
                .foregroundStyle(Theme.tileInk(kind))
                .lineLimit(2)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
        .background(Theme.tile(kind), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private func todayList(now: Date) -> some View {
        let start = Calendar.current.startOfDay(for: now)
        let items = store.entries.filter { $0.start >= start }
        return VStack(alignment: .leading, spacing: 10) {
            Text("Bugünün akışı")
                .font(.headline)
                .foregroundStyle(Theme.ink)
            if items.isEmpty {
                Text("Bugün henüz kayıt yok.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.muted)
            } else {
                let joined = store.mealContinuations
                ForEach(items) { entry in
                    Button {
                        editor = EditorTarget(entry: entry, isNew: false)
                    } label: {
                        EntryRow(entry: entry, sameMeal: joined.contains(entry.id))
                            .padding(12)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Düzenlemek için dokunun")
                }
            }
        }
    }

    private func show(_ message: String) {
        toastID += 1
        let id = toastID
        withAnimation { toast = message }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if id == toastID {
                withAnimation { toast = nil }
            }
        }
    }
}
