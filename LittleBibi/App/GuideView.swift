import SwiftUI

/// Sağlık › Rehber: hafta hafta bebekte neler olur, neler yapılır.
struct GuideList: View {
    @EnvironmentObject private var store: Store
    /// nil: şu anki dönem.
    @State private var chosen: Int?

    var body: some View {
        if let birth = store.profile.birthDate, let current = Guide.index(birth: birth, now: Date()) {
            content(birth: birth, current: current)
        } else {
            List {
                Text("Diğer sekmesinde \"Bebek doğdu\"yu açıp doğum tarihini girdiğinizde hafta hafta rehber burada açılır.")
                    .font(.footnote)
                    .foregroundStyle(Theme.muted)
            }
            .scrollContentBackground(.hidden)
        }
    }

    private func content(birth: Date, current: Int) -> some View {
        let index = min(max(chosen ?? current, 0), Guide.stages.count - 1)
        let stage = Guide.stages[index]
        return List {
            Section {
                header(stage, index: index, current: current, birth: birth)
            }
            Section("Bebekte neler oluyor") {
                ForEach(stage.baby, id: \.self) { bullet($0, symbol: "sparkle", color: Theme.sleepInk) }
            }
            Section {
                ForEach(stage.tasks) { task in
                    GuideTaskRow(task: task)
                }
            } header: {
                Text("Yapılacaklar")
            } footer: {
                Text("İşaretler eşinizin telefonunda da görünür. Kontrol ve aşılar Takvim'deki işaretle aynıdır.")
            }
            if !stage.parents.isEmpty {
                Section("Anne ve baba için") {
                    ForEach(stage.parents, id: \.self) { bullet($0, symbol: "heart.fill", color: Theme.feedInk) }
                }
            }
            if !stage.ask.isEmpty {
                Section("Doktorunuza danışın") {
                    ForEach(stage.ask, id: \.self) { bullet($0, symbol: "stethoscope", color: Theme.noteInk) }
                }
            }
            Section {
                DisclosureGroup {
                    ForEach(Guide.babyUrgent, id: \.self) { bullet($0, symbol: "exclamationmark.circle.fill", color: Theme.noteInk) }
                } label: {
                    Text("Bebek için").font(.body.weight(.semibold))
                }
                DisclosureGroup {
                    ForEach(Guide.motherUrgent, id: \.self) { bullet($0, symbol: "exclamationmark.circle.fill", color: Theme.noteInk) }
                } label: {
                    Text("Anne için").font(.body.weight(.semibold))
                }
            } header: {
                Text("Beklemeden doktora")
            } footer: {
                Text("Bunlardan biri varsa kontrol gününü beklemeyin. Acil durumda 112'yi arayın. İçiniz rahat değilse listede olmasa da arayın.")
            }
            Section {
                DisclosureGroup("Kaynaklar") {
                    ForEach(Guide.sources, id: \.url) { source in
                        if let url = URL(string: source.url) {
                            Link(source.title, destination: url)
                                .font(.footnote)
                        }
                    }
                }
            } footer: {
                Text("Genel bilgidir, muayenenin yerini tutmaz. Doktorunuzun söylediği her zaman önceliklidir. Her bebek kendi hızında gelişir. Bebek 37. haftadan önce doğduysa gelişim zamanları daha geç olabilir, doktorunuza sorun.")
            }
        }
        .scrollContentBackground(.hidden)
    }

    private func header(_ stage: GuideStage, index: Int, current: Int, birth: Date) -> some View {
        VStack(spacing: 8) {
            HStack {
                arrow("chevron.left", label: "Önceki dönem", enabled: index > 0) { chosen = index - 1 }
                Spacer()
                VStack(spacing: 2) {
                    Text(stage.title)
                        .font(.title2.bold())
                        .foregroundStyle(Theme.ink)
                    Text(Guide.rangeText(index, birth: birth))
                        .font(.subheadline)
                        .foregroundStyle(Theme.muted)
                }
                .accessibilityElement(children: .combine)
                Spacer()
                arrow("chevron.right", label: "Sonraki dönem", enabled: index < Guide.stages.count - 1) { chosen = index + 1 }
            }
            if index == current {
                Text("Şu an buradasınız")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.sleepInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Theme.sleep, in: Capsule())
            } else {
                Button("Şu anki döneme dön") { chosen = nil }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 4)
    }

    private func arrow(_ symbol: String, label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.headline)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private func bullet(_ text: String, symbol: String, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .font(.footnote)
                .foregroundStyle(color)
                .frame(width: 18)
                .accessibilityHidden(true)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Dokununca yapıldı/yapılmadı.
struct GuideTaskRow: View {
    @EnvironmentObject private var store: Store
    let task: GuideTask

    var body: some View {
        let done = store.isDone(task.key)
        Button {
            store.setDone(task.key, !done)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(done ? Theme.burpInk : Theme.muted)
                VStack(alignment: .leading, spacing: 3) {
                    Text(task.text)
                        .font(.subheadline)
                        .foregroundStyle(done ? Theme.muted : Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if let a = store.appointment(for: task.key) {
                        Label("Randevu: \(Fmt.dateTime(a.date))", systemImage: "calendar")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.sleepInk)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityValue(done ? "Yapıldı" : "Yapılmadı")
    }
}
