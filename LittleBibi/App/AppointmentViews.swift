import EventKit
import EventKitUI
import SwiftUI

/// Sağlık › Takvim'deki randevu satırı.
struct AppointmentRow: View {
    let appointment: Appointment
    let now: Date

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "stethoscope")
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.sleepInk)
                .frame(width: 36, height: 36)
                .background(Theme.sleep, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(appointment.displayTitle)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Text(appointment.date > now
                     ? "\(Fmt.dateTime(appointment.date)) · \(Fmt.relativeDay(appointment.date, now: now))"
                     : Fmt.dateTime(appointment.date))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(appointment.date > now ? Theme.sleepInk : Theme.muted)
                if !appointment.place.isEmpty {
                    Text(appointment.place)
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                }
                if !appointment.note.isEmpty {
                    Text(appointment.note)
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }
}

/// Randevu ekleme ve düzenleme.
struct AppointmentEditor: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State var appointment: Appointment
    let isNew: Bool
    @State private var confirmDelete = false
    @State private var showCalendar = false

    init(appointment: Appointment, isNew: Bool) {
        _appointment = State(initialValue: appointment)
        self.isNew = isNew
    }

    /// Yarın saat 10:00.
    static func blank(scheduleKey: String? = nil) -> Appointment {
        let cal = Calendar.current
        let tomorrow = cal.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        let date = cal.date(bySettingHour: 10, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        return Appointment(date: date, scheduleKey: scheduleKey)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(placeholder, text: $appointment.title)
                    DateRow("Tarih ve saat", selection: $appointment.date, displayedComponents: [.date, .hourAndMinute])
                    TextField("Doktor ya da yer (isteğe bağlı)", text: $appointment.place)
                }
                Section {
                    Picker("Takvimdeki kontrol", selection: $appointment.scheduleKey) {
                        Text("Bağlama").tag(String?.none)
                        ForEach(Schedule.items) { item in
                            Text(item.title).tag(String?.some(item.key))
                        }
                    }
                } footer: {
                    Text("Bu randevu takvimdeki bir kontrolse bağlayın. Randevu saati geçince o kontrol yapıldı sayılır.")
                }
                Section("Not (isteğe bağlı)") {
                    TextField("Ör. aşı kartını götür", text: $appointment.note, axis: .vertical)
                        .lineLimit(2...5)
                }
                Section {
                    Button {
                        showCalendar = true
                    } label: {
                        Label("iPhone Takvimi'ne ekle", systemImage: "calendar.badge.plus")
                    }
                } footer: {
                    Text(Reminders.remindsAppointments
                         ? "Bir gün önce ve iki saat önce hatırlatılır. Randevu eşinizin telefonunda da görünür."
                         : "Randevu hatırlatmaları Diğer sekmesinde kapalı. Randevu eşinizin telefonunda da görünür.")
                }
                if !isNew {
                    Section {
                        Button("Randevuyu sil", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .keyboardDismissable()
            .navigationTitle(isNew ? "Yeni randevu" : "Randevu")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") { save() }
                        .fontWeight(.bold)
                }
            }
            .confirmationDialog("Randevu silinsin mi?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Sil", role: .destructive) {
                    store.remove(appointment)
                    dismiss()
                }
            }
            .sheet(isPresented: $showCalendar) {
                CalendarEventSheet(appointment: cleaned)
                    .ignoresSafeArea()
            }
        }
    }

    private var placeholder: String {
        if let key = appointment.scheduleKey, let item = Schedule.items.first(where: { $0.key == key }) {
            return item.title
        }
        return "Başlık (ör. Çocuk doktoru kontrolü)"
    }

    private var cleaned: Appointment {
        var a = appointment
        a.title = a.title.trimmingCharacters(in: .whitespacesAndNewlines)
        a.place = a.place.trimmingCharacters(in: .whitespacesAndNewlines)
        a.note = a.note.trimmingCharacters(in: .whitespacesAndNewlines)
        return a
    }

    private func save() {
        let a = cleaned
        Task {
            if Reminders.remindsAppointments { _ = await Reminders.requestPermission() }
            store.save(a)
        }
        dismiss()
    }
}

/// Apple'ın kendi "etkinlik ekle" ekranı. iOS 17'de takvime erişim izni istemez.
struct CalendarEventSheet: UIViewControllerRepresentable {
    let appointment: Appointment
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: dismiss) }

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let eventStore = EKEventStore()
        let event = EKEvent(eventStore: eventStore)
        event.title = appointment.displayTitle
        event.startDate = appointment.date
        event.endDate = appointment.date.addingTimeInterval(3600)
        if !appointment.place.isEmpty { event.location = appointment.place }
        if !appointment.note.isEmpty { event.notes = appointment.note }
        let controller = EKEventEditViewController()
        controller.eventStore = eventStore
        controller.event = event
        controller.editViewDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        let dismiss: DismissAction

        init(dismiss: DismissAction) {
            self.dismiss = dismiss
        }

        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
            dismiss()
        }
    }
}
