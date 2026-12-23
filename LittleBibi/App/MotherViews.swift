import SwiftUI

/// Bir dozun satırı: dokununca alındı/alınmadı.
struct DoseRow: View {
    @EnvironmentObject private var store: Store
    let med: Medication
    let minute: Int
    let taken: MedDose?
    let day: Date

    var body: some View {
        Button {
            store.setDose(taken: taken == nil, med: med.id, on: day, minute: minute)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: taken == nil ? "circle" : "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(taken == nil ? Theme.muted : Theme.burpInk)
                Text(Medication.timeText(minute))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(late ? Theme.noteInk : Theme.ink)
                Text(med.title)
                    .font(.subheadline)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let taken {
                    Text("alındı \(Fmt.time(taken.takenAt))")
                        .font(.caption)
                        .foregroundStyle(Theme.muted)
                }
            }
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityHint(taken == nil ? "Alındı olarak işaretle" : "İşareti kaldır")
    }

    private var late: Bool {
        taken == nil && Medication.date(minute, on: day) < Date()
    }
}

/// Sağlık › Anne: annenin ilaçları.
struct MotherList: View {
    @EnvironmentObject private var store: Store
    @AppStorage(Reminders.medKey) private var remindMeds = false
    @State private var editing: MedTarget?

    struct MedTarget: Identifiable {
        let med: Medication
        let isNew: Bool
        var id: UUID { med.id }
    }

    var body: some View {
        let now = Date()
        let today = store.doses(on: now)
        let active = store.medications.filter { $0.endDate == nil || Calendar.current.startOfDay(for: $0.endDate!) >= Calendar.current.startOfDay(for: now) }
        let ended = store.medications.filter { !active.contains($0) }
        List {
            if !store.medications.isEmpty && !remindMeds {
                Section {
                    Toggle(isOn: $remindMeds) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Bu telefonda hatırlat")
                                .font(.subheadline.weight(.semibold))
                            Text("Annenin telefonuysa açın. Hatırlatma yalnızca açıldığı telefona gelir.")
                                .font(.caption)
                                .foregroundStyle(Theme.muted)
                        }
                    }
                    .onChange(of: remindMeds) { _, on in
                        Task {
                            if on { _ = await Reminders.requestPermission() }
                            Reminders.refresh(store)
                        }
                    }
                }
            }
            if !today.isEmpty {
                Section("Bugün") {
                    ForEach(Array(today.enumerated()), id: \.offset) { _, item in
                        DoseRow(med: item.med, minute: item.minute, taken: item.taken, day: now)
                    }
                }
            }
            Section {
                ForEach(active) { med in
                    medRow(med)
                }
                Button {
                    editing = MedTarget(med: Medication(), isNew: true)
                } label: {
                    Label("İlaç ekle", systemImage: "plus.circle.fill")
                        .font(.body.weight(.semibold))
                }
            } header: {
                Text("İlaçlar")
            } footer: {
                Text("İlaçları doktorunuzun verdiği şekilde girin. Uygulama yalnızca hatırlatır, ilaç ya da doz önermez.")
            }
            let history = pastDays(now: now)
            if !history.isEmpty {
                Section("Son 7 gün") {
                    ForEach(history, id: \.day) { row in
                        HStack(alignment: .top) {
                            Text(Fmt.day(row.day))
                                .font(.subheadline)
                                .foregroundStyle(Theme.ink)
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("\(row.taken)/\(row.total) doz")
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(row.taken == row.total ? Theme.burpInk : Theme.noteInk)
                                if !row.missed.isEmpty {
                                    Text("Alınmadı: \(row.missed.joined(separator: ", "))")
                                        .font(.caption)
                                        .foregroundStyle(Theme.muted)
                                        .multilineTextAlignment(.trailing)
                                }
                            }
                        }
                    }
                }
            }
            if !ended.isEmpty {
                Section("Biten ilaçlar") {
                    ForEach(ended) { med in
                        medRow(med)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .sheet(item: $editing) { target in
            MedicationEditor(med: target.med, isNew: target.isNew)
                .environmentObject(store)
        }
    }

    private func medRow(_ med: Medication) -> some View {
        Button {
            editing = MedTarget(med: med, isNew: false)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "pills.fill")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.noteInk)
                    .frame(width: 36, height: 36)
                    .background(Theme.note, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(med.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                    Text(med.timesText + (med.endDate.map { " · \(Fmt.date($0)) tarihine kadar" } ?? " · sürekli"))
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                    if !med.note.isEmpty {
                        Text(med.note)
                            .font(.footnote)
                            .foregroundStyle(Theme.muted)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private struct DayRow {
        let day: Date
        let taken: Int
        let total: Int
        let missed: [String]
    }

    /// Dünden geriye 7 gün; yalnızca dozu olan günler.
    private func pastDays(now: Date) -> [DayRow] {
        let cal = Calendar.current
        return (1...7).compactMap { offset -> DayRow? in
            guard let day = cal.date(byAdding: .day, value: -offset, to: cal.startOfDay(for: now)) else { return nil }
            let items = store.doses(on: day)
            guard !items.isEmpty else { return nil }
            let missed = items.filter { $0.taken == nil }.map { "\($0.med.name) \(Medication.timeText($0.minute))" }
            return DayRow(day: day, taken: items.count - missed.count, total: items.count, missed: missed)
        }
    }
}

/// İlaç ekleme ve düzenleme.
struct MedicationEditor: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Reminders.medKey) private var remindMeds = false
    @State private var med: Medication
    @State private var times: [Date]
    @State private var continuous: Bool
    @State private var end: Date
    @State private var confirmDelete = false
    let isNew: Bool

    init(med: Medication, isNew: Bool) {
        _med = State(initialValue: med)
        let today = Calendar.current.startOfDay(for: Date())
        _times = State(initialValue: med.times.map { Medication.date($0, on: today) })
        _continuous = State(initialValue: med.endDate == nil)
        _end = State(initialValue: med.endDate ?? (Calendar.current.date(byAdding: .day, value: 14, to: today) ?? today))
        self.isNew = isNew
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("İlacın adı (ör. Demir)", text: $med.name)
                    TextField("Doz (ör. 1 tablet)", text: $med.dose)
                }
                Section {
                    ForEach(times.indices, id: \.self) { i in
                        HStack {
                            DateRow("\(i + 1). saat", selection: $times[i], displayedComponents: [.hourAndMinute])
                            if times.count > 1 {
                                Button(role: .destructive) {
                                    times.remove(at: i)
                                } label: {
                                    Image(systemName: "minus.circle.fill")
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("\(i + 1). saati sil")
                            }
                        }
                    }
                    Button {
                        let last = times.last ?? Date()
                        times.append(last.addingTimeInterval(4 * 3600))
                    } label: {
                        Label("Saat ekle", systemImage: "plus")
                    }
                    .buttonStyle(.borderless)
                } header: {
                    Text("Saatler")
                }
                Section {
                    DateRow("Başlangıç", selection: $med.startDate, displayedComponents: [.date])
                    Toggle("Sürekli", isOn: $continuous)
                    if !continuous {
                        DateRow("Son gün", selection: $end, in: med.startDate...Date.distantFuture, displayedComponents: [.date])
                    }
                }
                Section("Not (isteğe bağlı)") {
                    TextField("Ör. tok karnına", text: $med.note, axis: .vertical)
                        .lineLimit(1...4)
                }
                Section {
                    Toggle("Bu telefonda hatırlat", isOn: $remindMeds)
                } footer: {
                    Text("Hatırlatma yalnızca bu ayarın açık olduğu telefona gelir; ilaç listesi eşinizde de görünür. Tekrar hatırlatmayı Diğer sekmesinden ayarlayabilirsiniz.")
                }
                if !isNew {
                    Section {
                        Button("İlacı sil", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .keyboardDismissable()
            .navigationTitle(isNew ? "Yeni ilaç" : "İlaç")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") { save() }
                        .fontWeight(.bold)
                        .disabled(med.name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .confirmationDialog("İlaç silinsin mi?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Sil", role: .destructive) {
                    store.remove(med)
                    dismiss()
                }
            }
        }
    }

    private func save() {
        var m = med
        let cal = Calendar.current
        m.name = m.name.trimmingCharacters(in: .whitespacesAndNewlines)
        m.dose = m.dose.trimmingCharacters(in: .whitespacesAndNewlines)
        m.note = m.note.trimmingCharacters(in: .whitespacesAndNewlines)
        m.times = Array(Set(times.map { cal.component(.hour, from: $0) * 60 + cal.component(.minute, from: $0) })).sorted()
        m.startDate = cal.startOfDay(for: m.startDate)
        m.endDate = continuous ? nil : cal.startOfDay(for: max(end, m.startDate))
        let remind = remindMeds
        Task {
            if remind { _ = await Reminders.requestPermission() }
            store.save(m)
        }
        dismiss()
    }
}
