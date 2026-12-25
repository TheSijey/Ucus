import ActivityKit
import Foundation
import SwiftUI

/// Uygulamanın tüm verisi. Tek bir JSON dosyasında, cihazda saklanır.
@MainActor
final class Store: ObservableObject {
    /// Tek örnek: kilit ekranı butonları ve arka plan bildirimleri de aynı veriyi kullanır.
    static let shared = Store()

    private struct Database: Codable {
        var profile: Profile
        var entries: [Entry]
        var nursing: ActiveNursing?
        var gifts: [Gift]?
        var questions: [Question]?
        var measurements: [Measurement]?
        var marks: [ScheduleMark]?
        var vitamins: [VitaminMark]?
        var photos: [Photo]?
        var appointments: [Appointment]?
        var medications: [Medication]?
        var doses: [MedDose]?
        var nursingMeta: SharedNursing?
    }

    /// Silinmemiş kayıtlar, en yeni en üstte.
    @Published private(set) var entries: [Entry] = []
    @Published private(set) var profile = Profile()
    @Published private(set) var nursing: ActiveNursing?

    /// Silinmiş olanlar da dahil ham listeler (eşitleme için). Ekranlar aşağıdaki süzülmüş hâllerini kullanır.
    @Published private(set) var giftsRaw: [Gift] = []
    @Published private(set) var questionsRaw: [Question] = []
    @Published private(set) var measurementsRaw: [Measurement] = []
    @Published private(set) var marksRaw: [ScheduleMark] = []
    @Published private(set) var vitaminsRaw: [VitaminMark] = []
    @Published private(set) var photosRaw: [Photo] = []
    @Published private(set) var appointmentsRaw: [Appointment] = []
    @Published private(set) var medicationsRaw: [Medication] = []
    @Published private(set) var dosesRaw: [MedDose] = []

    private var all: [Entry] = []
    /// Ortak sayacın kimin başlattığı, son değişme zamanı ve biten emzirmeler ("active" burada kullanılmaz).
    private var nursingMeta = SharedNursing(active: nil, author: "", device: "", modified: .distantPast)
    private let fileURL: URL

    /// Bu telefonun kimliği; kendi emzirme sayacımızı diğerininkinden ayırır.
    static let deviceID: String = {
        if let id = UserDefaults.standard.string(forKey: "deviceID") { return id }
        let id = UUID().uuidString
        UserDefaults.standard.set(id, forKey: "deviceID")
        return id
    }()

    private init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("littlebibi.json")
        if let data = try? Data(contentsOf: fileURL),
           let db = try? JSONDecoder().decode(Database.self, from: data) {
            profile = db.profile
            all = db.entries
            nursing = db.nursing
            giftsRaw = db.gifts ?? []
            questionsRaw = db.questions ?? []
            measurementsRaw = db.measurements ?? []
            marksRaw = db.marks ?? []
            vitaminsRaw = db.vitamins ?? []
            photosRaw = db.photos ?? []
            appointmentsRaw = db.appointments ?? []
            medicationsRaw = db.medications ?? []
            dosesRaw = db.doses ?? []
            if let meta = db.nursingMeta {
                nursingMeta = meta
            } else if let n = db.nursing {
                nursingMeta = SharedNursing(active: nil, author: db.profile.myName, device: Store.deviceID, modified: n.startedAt)
            }
        }
        refresh()
        NursingActivity.sync(self)
        CloudSync.shared.attach(self)
    }

    private func refresh() {
        entries = all.filter { !$0.deleted }.sorted { $0.start > $1.start }
    }

    private func save() {
        let db = Database(profile: profile, entries: all, nursing: nursing, gifts: giftsRaw, questions: questionsRaw,
                          measurements: measurementsRaw, marks: marksRaw, vitamins: vitaminsRaw, photos: photosRaw,
                          appointments: appointmentsRaw, medications: medicationsRaw, doses: dosesRaw, nursingMeta: nursingMeta)
        guard let data = try? JSONEncoder().encode(db) else { return }
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    // MARK: Profil

    func updateProfile(_ p: Profile) {
        var new = p
        let babyChanged = new.babyName != profile.babyName || new.birthDate != profile.birthDate || new.babySex != profile.babySex
        if babyChanged { new.babyModified = Date() }
        profile = new
        save()
        if babyChanged { CloudSync.shared.markDirty(Store.profileRecordName) }
        Reminders.refresh(self)
    }

    // MARK: Kayıtlar

    func upsert(_ entry: Entry) {
        var e = entry
        e.modified = Date()
        if e.author.isEmpty { e.author = profile.myName }
        if let i = all.firstIndex(where: { $0.id == e.id }) {
            all[i] = e
        } else {
            all.append(e)
        }
        refresh()
        save()
        CloudSync.shared.markDirty(Store.recordName(e.id))
        Reminders.refresh(self)
    }

    func delete(_ entry: Entry) {
        guard let i = all.firstIndex(where: { $0.id == entry.id }) else { return }
        all[i].deleted = true
        all[i].modified = Date()
        refresh()
        save()
        CloudSync.shared.markDirty(Store.recordName(entry.id))
        Reminders.refresh(self)
    }

    // MARK: Hızlı kayıtlar

    func logBurp() {
        upsert(Entry(kind: .burp, start: Date()))
    }

    var activeSleep: Entry? {
        entries.first { $0.kind == .sleep && $0.end == nil }
    }

    func startSleep() {
        guard activeSleep == nil else { return }
        upsert(Entry(kind: .sleep, start: Date()))
    }

    func endSleep() {
        guard var e = activeSleep else { return }
        e.end = Date()
        upsert(e)
    }

    // MARK: Özetler

    var lastFeed: Entry? { entries.first { $0.isFeed } }

    /// Bir önceki beslenmeyle aynı öğüne sayılan kayıtlar (öğünün ilki hariç).
    var mealContinuations: Set<UUID> {
        var ids = Set<UUID>()
        for meal in Meals.group(entries) {
            for e in meal.entries.dropFirst() { ids.insert(e.id) }
        }
        return ids
    }

    /// En son öğün (yakın beslenmeler birlikte). Son 12 saatin beslenmelerine bakar.
    var lastMeal: Meal? {
        guard let last = lastFeed else { return nil }
        let from = last.start.addingTimeInterval(-12 * 3600)
        return Meals.group(entries.filter { $0.isFeed && $0.start >= from }).first
    }
    var lastNursing: Entry? { entries.first { $0.kind == .nursing } }
    var lastDiaper: Entry? { entries.first { $0.kind == .diaper } }
    var lastBottle: Entry? { entries.first { $0.kind == .bottle } }

    func summary(from: Date, to: Date) -> Summary {
        Summary.make(entries, from: from, to: to)
    }

    // MARK: Emzirme sayacı

    /// Bir tarafa dokunuldu: o taraf çalışıyorsa duraklat, değilse o tarafa geç.
    func nursingTap(_ side: Side) {
        let now = Date()
        var n = nursing ?? ActiveNursing(startedAt: now)
        let wasRunningHere = n.isRunning && n.side == side
        n.stopClock(at: now)
        n.side = side
        if !wasRunningHere { n.runningSince = now }
        setNursing(n)
    }

    /// Diğer memeye geç ve sayacı orada başlat.
    func nursingSwitchSide() {
        guard let n = nursing else { return }
        let other: Side = n.side == .left ? .right : .left
        nursingTap(other)
    }

    func nursingPauseResume() {
        guard var n = nursing, n.side != nil else { return }
        let now = Date()
        if n.isRunning {
            n.stopClock(at: now)
        } else {
            n.runningSince = now
        }
        setNursing(n)
    }

    /// Sayacı başlatmakta gecikildiyse seçili memeye dakika ekler (eksi: eklenmişi geri alır).
    func nursingAddMissed(minutes: Int) {
        guard var n = nursing, n.side != nil else { return }
        n.addMissed(Double(minutes) * 60)
        guard n != nursing else { return }
        setNursing(n)
    }

    /// Sayacı bitirip kayda çevirir. Bir saniyeden kısa ise kayıt oluşturmaz.
    /// Durdurmak unutulduysa `end` ile gerçekte bittiği an verilir.
    func finishNursing(at end: Date? = nil) {
        guard let n = nursing else { return }
        let author = nursingMeta.author
        setNursing(nil)
        record(n, author: author, end: end)
    }

    /// Sayacı kayda çevirir. Kaydın kimliği sayacınkiyle aynıdır; iki telefon birden bitirse de tek kayıt olur.
    private func record(_ session: ActiveNursing, author: String, end: Date? = nil) {
        var n = session
        var now = Date()
        if let end { now = min(now, max(end, n.earliestEnd(at: now))) }
        n.stopClock(at: now)
        guard n.left + n.right >= 1 else { return }
        var e = Entry(kind: .nursing, start: n.startedAt)
        e.author = author
        e.id = n.id
        e.end = now
        e.leftSeconds = Int(n.left.rounded())
        e.rightSeconds = Int(n.right.rounded())
        e.lastSide = n.side
        upsert(e)
    }

    func discardNursing() {
        setNursing(nil)
    }

    /// Emzirmeyi başka bir telefon başlattıysa başlatanın adı.
    var nursingStarter: String? {
        guard nursing != nil, nursingMeta.device != Store.deviceID else { return nil }
        return nursingMeta.author.isEmpty ? "Ailenizden biri" : nursingMeta.author
    }

    private func setNursing(_ n: ActiveNursing?) {
        if nursing == nil, n != nil {
            nursingMeta.author = profile.myName
            nursingMeta.device = Store.deviceID
        }
        if n == nil, let old = nursing { markEnded([old.id]) }
        nursing = n
        // Üzerine dokunduğumuz hâlden her zaman yeni olsun (telefon saatleri farklı olsa da).
        nursingMeta.modified = max(Date(), nursingMeta.modified.addingTimeInterval(0.001))
        save()
        NursingActivity.sync(self)
        CloudSync.shared.markDirty(Store.nursingRecordName, delay: 0.2)
    }

    private func markEnded(_ ids: [UUID]) {
        var list = nursingMeta.ended ?? []
        for id in ids where !list.contains(id) { list.append(id) }
        nursingMeta.ended = Array(list.suffix(20))
    }

    /// Buluttaki sayacı bu telefondakiyle birleştirir. Bizde gönderilecek bir fark kalmadıysa true döner.
    private func mergeNursing(_ rn: SharedNursing) -> Bool {
        defer {
            save()
            NursingActivity.sync(self)
        }
        markEnded(rn.ended ?? [])
        let ended = Set(nursingMeta.ended ?? [])
        func alive(_ n: ActiveNursing?) -> ActiveNursing? {
            guard let n, !ended.contains(n.id), !all.contains(where: { $0.id == n.id }) else { return nil }
            return n
        }
        func adopt(_ n: ActiveNursing) {
            nursing = n
            nursingMeta.author = rn.author
            nursingMeta.device = rn.device
            nursingMeta.modified = rn.modified
        }
        let cloudKnowsEnded = ended.isSubset(of: Set(rn.ended ?? []))
        let local = alive(nursing)
        let remote = alive(rn.active)

        switch (local, remote) {
        case (nil, nil):
            nursing = nil
            if rn.active != nil {
                // Bulutta bitmiş bir emzirme sürüyor görünüyor; düzelt.
                nursingMeta.modified = max(Date(), rn.modified.addingTimeInterval(0.001))
                CloudSync.shared.markDirty(Store.nursingRecordName, delay: 0.2)
                return false
            }
            nursingMeta.modified = max(nursingMeta.modified, rn.modified)
            return cloudKnowsEnded
        case (nil, .some(let r)):
            adopt(r)
            return cloudKnowsEnded
        case (.some, nil):
            CloudSync.shared.markDirty(Store.nursingRecordName, delay: 0.2)
            return false
        case (.some(let l), .some(let r)) where l.id == r.id:
            if rn.modified > nursingMeta.modified {
                adopt(r)
                return cloudKnowsEnded
            }
            if rn.modified < nursingMeta.modified {
                CloudSync.shared.markDirty(Store.nursingRecordName, delay: 0.2)
                return false
            }
            return cloudKnowsEnded
        case (.some(let l), .some(let r)):
            // İki telefon aynı anda ayrı sayaç başlatmış: önce başlayan kalır (arada 4 saatten çok varsa yeni olan).
            let gap = abs(l.startedAt.timeIntervalSince(r.startedAt))
            let remoteWins = gap == 0 ? r.id.uuidString < l.id.uuidString
                : (gap > 4 * 3600 ? r.startedAt > l.startedAt : r.startedAt < l.startedAt)
            if remoteWins {
                let author = nursingMeta.author
                markEnded([l.id])
                adopt(r)
                // Bir dakikadan uzunsa emek kaybolmasın, ayrı kayıt olarak dursun.
                if l.total(at: Date()) >= 60 { record(l, author: author) }
            }
            CloudSync.shared.markDirty(Store.nursingRecordName, delay: 0.2)
            return false
        }
    }

    // MARK: Takı, sorular, gelişim, takvim, D vitamini

    var gifts: [Gift] { giftsRaw.filter { !$0.deleted }.sorted { $0.date > $1.date } }
    var questions: [Question] { questionsRaw.filter { !$0.deleted }.sorted { $0.created > $1.created } }
    var measurements: [Measurement] { measurementsRaw.filter { !$0.deleted }.sorted { $0.date > $1.date } }

    private func put<T: SyncRecord>(_ item: T, in list: ReferenceWritableKeyPath<Store, [T]>) {
        var x = item
        x.modified = Date()
        if x.author.isEmpty { x.author = profile.myName }
        if let i = self[keyPath: list].firstIndex(where: { $0.recordName == x.recordName }) {
            self[keyPath: list][i] = x
        } else {
            self[keyPath: list].append(x)
        }
        save()
        CloudSync.shared.markDirty(x.recordName)
    }

    func save(_ gift: Gift) { put(gift, in: \.giftsRaw) }
    func remove(_ gift: Gift) { var g = gift; g.deleted = true; put(g, in: \.giftsRaw) }

    func save(_ question: Question) { put(question, in: \.questionsRaw) }
    func remove(_ question: Question) { var q = question; q.deleted = true; put(q, in: \.questionsRaw) }

    func save(_ photo: Photo) { put(photo, in: \.photosRaw) }
    func photo(_ id: UUID) -> Photo? { photosRaw.first { $0.id == id && !$0.deleted } }

    /// Soruyu ve ona bağlı fotoğrafları siler.
    func removeWithPhotos(_ question: Question) {
        for id in question.photos {
            if var p = photosRaw.first(where: { $0.id == id }) {
                p.deleted = true
                put(p, in: \.photosRaw)
            }
        }
        remove(question)
    }

    func entry(_ id: UUID) -> Entry? { entries.first { $0.id == id } }

    func save(_ measurement: Measurement) { put(measurement, in: \.measurementsRaw) }
    func remove(_ measurement: Measurement) { var m = measurement; m.deleted = true; put(m, in: \.measurementsRaw) }

    func isDone(_ key: String) -> Bool {
        marksRaw.contains { $0.key == key && !$0.deleted && $0.doneAt != nil }
            || appointments.contains { $0.scheduleKey == key && $0.date < Date() }
    }

    /// Takvimdeki kontrole bağlanmış randevu.
    func appointment(for key: String) -> Appointment? {
        appointments.filter { $0.scheduleKey == key }.max { $0.date < $1.date }
    }

    // MARK: Randevular

    // MARK: Annenin ilaçları

    var medications: [Medication] { medicationsRaw.filter { !$0.deleted }.sorted { $0.name.localizedCompare($1.name) == .orderedAscending } }

    func save(_ med: Medication) {
        put(med, in: \.medicationsRaw)
        Reminders.refresh(self)
    }

    func remove(_ med: Medication) {
        var m = med
        m.deleted = true
        put(m, in: \.medicationsRaw)
        Reminders.refresh(self)
    }

    func dose(_ med: UUID, on day: Date, minute: Int) -> MedDose? {
        let key = MedDose.key(med, VitaminMark.dayKey(day), minute)
        return dosesRaw.first { $0.key == key && !$0.deleted }
    }

    func setDose(taken: Bool, med: UUID, on day: Date, minute: Int) {
        let dayKey = VitaminMark.dayKey(day)
        let key = MedDose.key(med, dayKey, minute)
        var d = dosesRaw.first { $0.key == key } ?? MedDose(medID: med, day: dayKey, minute: minute)
        d.deleted = !taken
        d.takenAt = Date()
        d.author = profile.myName
        put(d, in: \.dosesRaw)
        Reminders.refresh(self)
    }

    /// Bir günün dozları, saate göre.
    func doses(on day: Date) -> [(med: Medication, minute: Int, taken: MedDose?)] {
        medications.filter { $0.isActive(on: day) }
            .flatMap { m in m.times.map { (med: m, minute: $0, taken: dose(m.id, on: day, minute: $0)) } }
            .sorted { $0.minute < $1.minute }
    }

    var appointments: [Appointment] { appointmentsRaw.filter { !$0.deleted }.sorted { $0.date < $1.date } }

    func save(_ appointment: Appointment) {
        put(appointment, in: \.appointmentsRaw)
        Reminders.refresh(self)
    }

    func remove(_ appointment: Appointment) {
        var a = appointment
        a.deleted = true
        put(a, in: \.appointmentsRaw)
        Reminders.refresh(self)
    }

    func setDone(_ key: String, _ done: Bool) {
        var mark = marksRaw.first { $0.key == key } ?? ScheduleMark(key: key)
        mark.deleted = false
        mark.doneAt = done ? Date() : nil
        mark.author = profile.myName
        put(mark, in: \.marksRaw)
        Reminders.refresh(self)
    }

    /// Yapılmamış ve tarihi en yakın takvim maddesi.
    func nextScheduleItem() -> (item: ScheduleItem, due: Date)? {
        guard let birth = profile.birthDate else { return nil }
        return Schedule.items
            .filter { !isDone($0.key) }
            .map { (item: $0, due: $0.due(birth: birth)) }
            .min { $0.due < $1.due }
    }

    func vitaminMark(on date: Date) -> VitaminMark? {
        let key = VitaminMark.dayKey(date)
        return vitaminsRaw.first { $0.day == key && !$0.deleted }
    }

    func setVitamin(given: Bool, on date: Date = Date()) {
        let key = VitaminMark.dayKey(date)
        var mark = vitaminsRaw.first { $0.day == key } ?? VitaminMark(day: key)
        mark.deleted = !given
        mark.givenAt = Date()
        mark.author = profile.myName
        put(mark, in: \.vitaminsRaw)
        Reminders.refresh(self)
    }

    /// Son emzirmeye göre hangi taraftan başlanacağı önerisi:
    /// iki taraf da kullanıldıysa son biten taraf, tek taraf kullanıldıysa diğeri.
    var suggestedSide: Side? {
        guard let last = lastNursing else { return nil }
        if last.leftSeconds > 0 && last.rightSeconds > 0 { return last.lastSide }
        if last.leftSeconds > 0 { return .right }
        if last.rightSeconds > 0 { return .left }
        return nil
    }

    // MARK: Toplu temizlik

    var hasAnyRecords: Bool {
        !entries.isEmpty || !gifts.isEmpty || !questions.isEmpty || !measurements.isEmpty
            || marksRaw.contains { !$0.deleted } || vitaminsRaw.contains { !$0.deleted } || photosRaw.contains { !$0.deleted } || nursing != nil
            || appointmentsRaw.contains { !$0.deleted }
            || medicationsRaw.contains { !$0.deleted } || dosesRaw.contains { !$0.deleted }
    }

    /// Deneme kayıtlarını siler. Silinenler "silindi" işaretiyle eşitlenir ki diğer telefondan da kalksın.
    func clearAllRecords() {
        let now = Date()
        var names: [String] = []
        func wipe<T: SyncRecord>(_ list: inout [T]) {
            for i in list.indices where !list[i].deleted {
                list[i].deleted = true
                list[i].modified = now
                names.append(list[i].recordName)
            }
        }
        for i in all.indices where !all[i].deleted {
            all[i].deleted = true
            all[i].modified = now
            names.append(Store.recordName(all[i].id))
        }
        wipe(&giftsRaw)
        wipe(&questionsRaw)
        wipe(&measurementsRaw)
        wipe(&marksRaw)
        wipe(&vitaminsRaw)
        wipe(&photosRaw)
        wipe(&appointmentsRaw)
        wipe(&medicationsRaw)
        wipe(&dosesRaw)
        refresh()
        save()
        for name in names { CloudSync.shared.markDirty(name) }
        if nursing != nil { setNursing(nil) }
        Reminders.refresh(self)
    }

    /// Toplu temizlikte silinen kayıtlar. Hepsi aynı anda işaretlendiği için tek tek silinenlerden ayrılır.
    struct ClearedBatch: Identifiable {
        let date: Date
        let count: Int
        var id: Date { date }
    }

    private static func batchKey(_ d: Date) -> Int { Int((d.timeIntervalSinceReferenceDate * 1000).rounded()) }

    /// Son 30 günde topluca temizlenenler, en yeni önce.
    var clearedBatches: [ClearedBatch] {
        var dates: [Date] = all.filter(\.deleted).map(\.modified)
        func collect<T: SyncRecord>(_ list: [T]) { dates += list.filter { $0.deleted }.map { $0.modified } }
        collect(giftsRaw)
        collect(questionsRaw)
        collect(measurementsRaw)
        collect(marksRaw)
        collect(vitaminsRaw)
        collect(photosRaw)
        collect(appointmentsRaw)
        collect(medicationsRaw)
        collect(dosesRaw)
        let limit = Date().addingTimeInterval(-30 * 86_400)
        return Dictionary(grouping: dates.filter { $0 > limit }, by: Store.batchKey)
            .values
            .filter { $0.count >= 2 }
            .map { ClearedBatch(date: $0[0], count: $0.count) }
            .sorted { $0.date > $1.date }
    }

    /// Topluca temizlenen kayıtları geri getirir; ailedeki diğer telefonlara da geri gelir.
    func restore(_ batch: ClearedBatch) {
        let key = Store.batchKey(batch.date)
        let now = Date()
        var names: [String] = []
        func revive<T: SyncRecord>(_ list: inout [T]) {
            for i in list.indices where list[i].deleted && Store.batchKey(list[i].modified) == key {
                list[i].deleted = false
                list[i].modified = now
                names.append(list[i].recordName)
            }
        }
        for i in all.indices where all[i].deleted && Store.batchKey(all[i].modified) == key {
            all[i].deleted = false
            all[i].modified = now
            names.append(Store.recordName(all[i].id))
        }
        revive(&giftsRaw)
        revive(&questionsRaw)
        revive(&measurementsRaw)
        revive(&marksRaw)
        revive(&vitaminsRaw)
        revive(&photosRaw)
        revive(&appointmentsRaw)
        revive(&medicationsRaw)
        revive(&dosesRaw)
        refresh()
        save()
        for name in names { CloudSync.shared.markDirty(name) }
        Reminders.refresh(self)
    }

    // MARK: Aile eşitlemesi

    static let profileRecordName = "profile"
    static let nursingRecordName = "nursing"
    static func recordName(_ id: UUID) -> String { "e-" + id.uuidString }

    /// Buluta gönderilebilecek her şeyin adı (silinmiş kayıtlar dahil).
    var allRecordNames: [String] {
        var names = all.map { Store.recordName($0.id) }
        names += giftsRaw.map(\.recordName) + questionsRaw.map(\.recordName) + measurementsRaw.map(\.recordName)
        names += marksRaw.map(\.recordName) + vitaminsRaw.map(\.recordName) + photosRaw.map(\.recordName)
        names += appointmentsRaw.map(\.recordName)
        names += medicationsRaw.map(\.recordName) + dosesRaw.map(\.recordName)
        if profile.babyModified != nil { names.append(Store.profileRecordName) }
        return names
    }

    private func encode<T: Encodable>(_ value: T?) -> String? {
        // Alan sırası sabit olsun: gönderilen metin sonradan karşılaştırılıyor, sıra değişirse kayıt hep "bekliyor" kalır.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let value, let data = try? encoder.encode(value) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Bir kaydın buluta yazılacak hâli.
    func cloudJSON(for name: String) -> String? {
        if name == Store.profileRecordName {
            guard let modified = profile.babyModified else { return nil }
            return encode(SharedProfile(babyName: profile.babyName, birthDate: profile.birthDate, modified: modified, babySex: profile.babySex))
        }
        if name == Store.nursingRecordName {
            return encode(SharedNursing(active: nursing, author: nursingMeta.author, device: nursingMeta.device,
                                        modified: nursingMeta.modified, ended: nursingMeta.ended))
        }
        switch name.prefix(2) {
        case "e-": return encode(all.first { Store.recordName($0.id) == name })
        case "g-": return encode(giftsRaw.first { $0.recordName == name })
        case "q-": return encode(questionsRaw.first { $0.recordName == name })
        case "m-": return encode(measurementsRaw.first { $0.recordName == name })
        case "s-": return encode(marksRaw.first { $0.recordName == name })
        case "v-": return encode(vitaminsRaw.first { $0.recordName == name })
        case "p-": return encode(photosRaw.first { $0.recordName == name })
        case "a-": return encode(appointmentsRaw.first { $0.recordName == name })
        case "i-": return encode(medicationsRaw.first { $0.recordName == name })
        case "k-": return encode(dosesRaw.first { $0.recordName == name })
        default: return nil
        }
    }

    private func merge<T: SyncRecord>(_ data: Data, as type: T.Type, into list: ReferenceWritableKeyPath<Store, [T]>) -> Bool {
        guard let remote = try? JSONDecoder().decode(type, from: data) else { return false }
        if let i = self[keyPath: list].firstIndex(where: { $0.recordName == remote.recordName }) {
            guard remote.modified > self[keyPath: list][i].modified else { return false }
            self[keyPath: list][i] = remote
        } else {
            self[keyPath: list].append(remote)
        }
        return true
    }

    /// Buluttan gelenleri yerel veriyle birleştirir: yeni tarihli olan kazanır.
    /// Bulut sürümünün kazandığı kayıtların adlarını döndürür.
    func applyRemote(_ records: [(name: String, data: Data)]) -> Set<String> {
        var won = Set<String>()
        var entriesChanged = false
        var sharedNursing: SharedNursing?
        var index: [UUID: Int] = [:]
        for (i, e) in all.enumerated() { index[e.id] = i }
        let decoder = JSONDecoder()

        for record in records {
            let name = record.name
            if name == Store.profileRecordName {
                if let rp = try? decoder.decode(SharedProfile.self, from: record.data),
                   rp.modified > (profile.babyModified ?? .distantPast) {
                    profile.babyName = rp.babyName
                    profile.birthDate = rp.birthDate
                    profile.babySex = rp.babySex
                    profile.babyModified = rp.modified
                    won.insert(name)
                }
                continue
            }
            if name == Store.nursingRecordName {
                sharedNursing = try? decoder.decode(SharedNursing.self, from: record.data)
                continue
            }
            switch name.prefix(2) {
            case "e-":
                guard let r = try? decoder.decode(Entry.self, from: record.data) else { continue }
                if let i = index[r.id] {
                    if r.modified > all[i].modified {
                        all[i] = r
                        won.insert(name)
                        entriesChanged = true
                    }
                } else {
                    all.append(r)
                    index[r.id] = all.count - 1
                    won.insert(name)
                    entriesChanged = true
                }
            case "g-": if merge(record.data, as: Gift.self, into: \.giftsRaw) { won.insert(name) }
            case "q-": if merge(record.data, as: Question.self, into: \.questionsRaw) { won.insert(name) }
            case "m-": if merge(record.data, as: Measurement.self, into: \.measurementsRaw) { won.insert(name) }
            case "s-": if merge(record.data, as: ScheduleMark.self, into: \.marksRaw) { won.insert(name) }
            case "v-": if merge(record.data, as: VitaminMark.self, into: \.vitaminsRaw) { won.insert(name) }
            case "p-": if merge(record.data, as: Photo.self, into: \.photosRaw) { won.insert(name) }
            case "a-": if merge(record.data, as: Appointment.self, into: \.appointmentsRaw) { won.insert(name) }
            case "i-": if merge(record.data, as: Medication.self, into: \.medicationsRaw) { won.insert(name) }
            case "k-": if merge(record.data, as: MedDose.self, into: \.dosesRaw) { won.insert(name) }
            default: continue
            }
        }
        if entriesChanged { refresh() }
        // Kayıtlardan sonra: biten emzirmenin kaydı aynı pakette gelmiş olabilir.
        if let sharedNursing, mergeNursing(sharedNursing) { won.insert(Store.nursingRecordName) }
        if !won.isEmpty {
            save()
            Reminders.refresh(self)
        }
        return won
    }

    /// Paylaşım başlarken, daha önce girilmiş bebek bilgileri de gönderilsin.
    func stampProfileForSharing() {
        guard profile.babyModified == nil, !profile.babyName.isEmpty || profile.birthDate != nil else { return }
        profile.babyModified = Date()
        save()
    }

    /// Başka bir aileye katılırken oradaki bebek bilgileri geçerli olsun.
    func preferRemoteProfile() {
        profile.babyModified = nil
        save()
    }

    // MARK: Dışa aktarma

    /// Tüm kayıtları Excel'in açabildiği CSV dosyasına yazar.
    func exportCSV() -> URL? {
        var lines = ["tarih;saat;tür;detay;not;giren"]
        for e in entries.reversed() {
            let note = e.kind == .note ? "" : e.note
            let cols = [Fmt.stamp(e.start), e.kind.title, e.detail, note, e.author]
            lines.append(cols.map { $0.replacingOccurrences(of: ";", with: ",").replacingOccurrences(of: "\n", with: " ") }.joined(separator: ";"))
        }
        let text = "\u{FEFF}" + lines.joined(separator: "\n")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("LittleBibi-kayitlar.csv")
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        } catch {
            return nil
        }
    }
}

/// Emzirme sayacını kilit ekranında ve Dynamic Island'da gösterir.
/// Emzirmeyi hangi telefon başlatmış olursa olsun butonlar her telefonda çalışır.
@MainActor
enum NursingActivity {
    private static var task: Task<Void, Never>?

    static func sync(_ store: Store) {
        let nursing = store.nursing
        let starter = store.nursingStarter
        let name = store.profile.babyName
        let previous = task
        task = Task { @MainActor in
            await previous?.value
            await update(nursing: nursing, author: starter, babyName: name)
        }
    }

    /// Bekleyen güncellemenin bitmesini bekler (kilit ekranı butonları için).
    static func flush() async {
        await task?.value
    }

    private static func update(nursing: ActiveNursing?, author: String?, babyName: String) async {
        var state: NursingAttributes.ContentState?
        if let n = nursing, let side = n.side {
            state = .init(side: side.rawValue, runningSince: n.runningSince, left: n.left, right: n.right)
        }
        let activities = Activity<NursingAttributes>.activities
        guard let state else {
            for a in activities { await a.end(nil, dismissalPolicy: .immediate) }
            return
        }
        let content = ActivityContent(state: state, staleDate: nil)
        let isRemote = author != nil
        var kept = false
        for a in activities {
            if !kept, a.attributes.isRemote == isRemote {
                await a.update(content)
                kept = true
            } else {
                await a.end(nil, dismissalPolicy: .immediate)
            }
        }
        if !kept, ActivityAuthorizationInfo().areActivitiesEnabled {
            _ = try? Activity.request(
                attributes: NursingAttributes(babyName: babyName, remoteAuthor: author),
                content: content,
                pushType: nil
            )
        }
    }
}

/// Kilit ekranındaki emzirme butonlarından gelen komutlar.
@MainActor
enum NursingControl {
    static func handle(_ action: String) async {
        let store = Store.shared
        // Diğer telefon bu arada bitirmiş ya da duraklatmış olabilir; önce son hâli al.
        await CloudSync.shared.freshen(maxWait: 2.5)
        let n = store.nursing
        switch action {
        case "pause": if n?.isRunning == true { store.nursingPauseResume() }
        case "resume": if n?.isRunning == false { store.nursingPauseResume() }
        case "left": if let n, n.side != .left || !n.isRunning { store.nursingTap(.left) }
        case "right": if let n, n.side != .right || !n.isRunning { store.nursingTap(.right) }
        case "toggle": store.nursingPauseResume()
        case "switch": store.nursingSwitchSide()
        case "finish": store.finishNursing()
        default: break
        }
        await NursingActivity.flush()
        await CloudSync.shared.sync()
    }
}
