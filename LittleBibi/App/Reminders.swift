import Foundation
import UserNotifications

/// Kontrol, aşı ve D vitamini hatırlatmaları. Ayarlar her telefonda ayrıdır.
@MainActor
enum Reminders {
    static let scheduleKey = "remindSchedule"
    static let vitaminKey = "remindVitamin"
    static let vitaminMinutesKey = "vitaminMinutes"
    static let feedKey = "remindFeed"
    static let feedIntervalKey = "feedIntervalMinutes"
    static let defaultFeedInterval = 180
    static let feedFromEndKey = "feedFromEnd"
    static let appointmentKey = "remindAppointments"
    /// Annenin ilaç hatırlatmaları yalnızca açıldığı telefonda (varsayılan kapalı).
    static let medKey = "remindMeds"
    /// İşaretlenmeyen doz için tekrar hatırlatma, dakika (0: kapalı).
    static let medRepeatKey = "medRepeatMinutes"
    static let defaultMedRepeat = 30
    static let medCategory = "lb-med"

    /// Bildirimdeki "Aldım" butonu.
    static func registerCategories() {
        let taken = UNNotificationAction(identifier: "taken", title: "Aldım", options: [])
        let category = UNNotificationCategory(identifier: medCategory, actions: [taken], intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([category])
    }

    /// Randevu hatırlatmaları varsayılan olarak açık.
    static var remindsAppointments: Bool {
        UserDefaults.standard.object(forKey: appointmentKey) as? Bool ?? true
    }

    /// Aralık bitişten mi sayılıyor (varsayılan: evet).
    static var countsFromEnd: Bool {
        UserDefaults.standard.object(forKey: feedFromEndKey) as? Bool ?? true
    }

    /// Sıradaki beslenmenin yaklaşık zamanı: son öğünün bitişi (ya da başlangıcı) + seçilen aralık.
    static func nextFeed(after last: Meal?) -> Date? {
        guard let last else { return nil }
        let minutes = UserDefaults.standard.object(forKey: feedIntervalKey) as? Int ?? defaultFeedInterval
        let base = countsFromEnd ? last.end : last.start
        return base.addingTimeInterval(Double(minutes) * 60)
    }

    static func intervalText() -> String {
        let minutes = UserDefaults.standard.object(forKey: feedIntervalKey) as? Int ?? defaultFeedInterval
        return Fmt.duration(Double(minutes) * 60)
    }

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Bekleyen hatırlatmaları güncel verilere göre yeniden kurar.
    static func refresh(_ store: Store) {
        let defaults = UserDefaults.standard
        let cal = Calendar.current
        let now = Date()
        var requests: [UNNotificationRequest] = []

        func add(_ id: String, _ title: String, _ body: String, at date: Date,
                 category: String? = nil, info: [String: Any] = [:]) {
            guard date > now else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            if let category { content.categoryIdentifier = category }
            content.userInfo = info
            let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            requests.append(UNNotificationRequest(identifier: "lb-" + id, content: content,
                                                  trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)))
        }

        // Sıradaki beslenme: emzirme devam etmiyorsa ve son beslenme 12 saatten eskiyse kurulmaz.
        if defaults.bool(forKey: feedKey), store.nursing == nil, let last = store.lastMeal,
           now.timeIntervalSince(last.start) < 12 * 3600, let due = nextFeed(after: last) {
            add("feed", "Beslenme zamanı yaklaşıyor",
                "Son öğün \(Fmt.time(last.start)) (\(last.title)). Ayarlanan aralık: \(intervalText()), \(countsFromEnd ? "bitişten" : "başlangıçtan") sayılıyor.", at: due)
        }

        // Annenin ilaçları: önümüzdeki 3 gün, yalnızca bu telefonda açıksa.
        if defaults.bool(forKey: medKey) {
            let repeatMinutes = defaults.object(forKey: medRepeatKey) as? Int ?? defaultMedRepeat
            for offset in 0..<3 {
                guard let day = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: now)) else { continue }
                for item in store.doses(on: day) where item.taken == nil {
                    let at = Medication.date(item.minute, on: day)
                    let id = "i-" + MedDose.key(item.med.id, VitaminMark.dayKey(day), item.minute)
                    let info: [String: Any] = ["med": item.med.id.uuidString, "day": VitaminMark.dayKey(day), "minute": item.minute]
                    let note = item.med.note.isEmpty ? "" : " · \(item.med.note)"
                    add(id, "İlaç zamanı: \(item.med.name)", "\(Medication.timeText(item.minute))\(item.med.dose.isEmpty ? "" : " · \(item.med.dose)")\(note)",
                        at: at, category: medCategory, info: info)
                    if repeatMinutes > 0 {
                        add(id + "-r", "Hatırlatma: \(item.med.name)", "\(Medication.timeText(item.minute)) dozu henüz işaretlenmedi.",
                            at: at.addingTimeInterval(Double(repeatMinutes) * 60), category: medCategory, info: info)
                    }
                }
            }
        }

        // Randevular: bir gün önce ve iki saat önce.
        if remindsAppointments {
            for a in store.appointments where a.date > now {
                let place = a.place.isEmpty ? "" : " · \(a.place)"
                if let dayBefore = cal.date(byAdding: .day, value: -1, to: a.date) {
                    add("a-\(a.id.uuidString)-1d", "Yarın: \(a.displayTitle)", "Saat \(Fmt.time(a.date))\(place)", at: dayBefore)
                }
                add("a-\(a.id.uuidString)-2h", "2 saat sonra: \(a.displayTitle)", "Saat \(Fmt.time(a.date))\(place)", at: a.date.addingTimeInterval(-2 * 3600))
            }
        }

        if let birth = store.profile.birthDate {
            let name = store.profile.babyName.isEmpty ? "Bebeğiniz" : store.profile.babyName

            if defaults.bool(forKey: scheduleKey) {
                // Randevusu girilmiş kontroller randevu hatırlatmasıyla hatırlatılır.
                for item in Schedule.items where !store.isDone(item.key) && store.appointment(for: item.key) == nil {
                    let due = item.due(birth: birth)
                    let dayBefore = cal.date(byAdding: .day, value: -1, to: due) ?? due
                    if let t = cal.date(bySettingHour: 10, minute: 0, second: 0, of: dayBefore), t > now {
                        add("s-" + item.key, "Yarın: \(item.title)", "\(name) için \(item.detail)", at: t)
                    } else if let t = cal.date(bySettingHour: 9, minute: 0, second: 0, of: due) {
                        add("s-" + item.key, "Bugün: \(item.title)", "\(name) için \(item.detail)", at: t)
                    }
                }
            }

            let ageDays = cal.dateComponents([.day], from: birth, to: now).day ?? 0
            if defaults.bool(forKey: vitaminKey), ageDays < 366 {
                let minutes = defaults.object(forKey: vitaminMinutesKey) as? Int ?? 9 * 60
                for offset in 0..<14 {
                    guard let day = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: now)), day >= cal.startOfDay(for: birth) else { continue }
                    if store.vitaminMark(on: day) != nil { continue }
                    if let t = cal.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) {
                        add("v-" + VitaminMark.dayKey(day), "D vitamini zamanı", "\(name) bugünkü D vitaminini aldı mı?", at: t)
                    }
                }
            }
        }

        let center = UNUserNotificationCenter.current()
        // iOS en fazla 64 bekleyen bildirim tutar; en yakınları kalsın.
        let pending = Array(requests.sorted { a, b in
            let da = (a.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() ?? .distantFuture
            let db = (b.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate() ?? .distantFuture
            return da < db
        }.prefix(60))
        center.getPendingNotificationRequests { existing in
            let ours = existing.map(\.identifier).filter { $0.hasPrefix("lb-") }
            center.removePendingNotificationRequests(withIdentifiers: ours)
            for request in pending {
                center.add(request)
            }
        }
    }
}
