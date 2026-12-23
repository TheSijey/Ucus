import CloudKit
import Foundation
import SwiftUI
import UIKit
import UserNotifications

/// Aile eşitlemesi. Kayıtlar, paylaşımı başlatan kişinin iCloud'undaki "Family" bölgesinde durur;
/// davet linkiyle katılan kişi aynı bölgeyi okur ve yazar.
///
/// Her kayıt tek alanlı ("json") bir "Item" kaydıdır. Böylece uygulamaya yeni veri türleri
/// eklendiğinde CloudKit şemasını yeniden yayınlamak gerekmez.
@MainActor
final class CloudSync: ObservableObject {
    static let shared = CloudSync()

    static let containerID = "iCloud.com.cengiz.bebek"
    static let recordType = "Item"
    static let zoneName = "Family"

    enum Role: String, Codable {
        case none, owner, participant
    }

    struct State: Codable {
        var role: Role = .none
        /// Katılımcı için: bölgenin sahibi.
        var ownerName: String = ""
        var token: Data? = nil
        /// Buluta henüz gönderilmemiş kayıt adları.
        var dirty: Set<String> = []
        var shareURL: String? = nil
        var lastSync: Date? = nil
    }

    private enum SyncError: Error {
        case noAccount
        case badLink
        case ownLink
    }

    @Published private(set) var state = State()
    @Published private(set) var busy = false
    @Published private(set) var message: String?

    private weak var store: Store?
    private lazy var container = CKContainer(identifier: CloudSync.containerID)
    private let defaultsKey = "cloudSyncState"
    private var syncing = false
    private var shareChecked = false
    private var pending = false
    private var debounce: Task<Void, Never>?
    /// Uygulama davet linkiyle açıldıysa ve veri henüz yüklenmediyse bekleyen davet.
    private var waitingInvite: CKShare.Metadata?

    private init() {
        if let data = UserDefaults.standard.data(forKey: defaultsKey),
           let s = try? JSONDecoder().decode(State.self, from: data) {
            state = s
        }
    }

    func attach(_ store: Store) {
        self.store = store
        if let metadata = waitingInvite {
            waitingInvite = nil
            Task { @MainActor in
                await accept(metadata)
            }
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }

    private var database: CKDatabase {
        state.role == .participant ? container.sharedCloudDatabase : container.privateCloudDatabase
    }

    private var zoneID: CKRecordZone.ID {
        CKRecordZone.ID(
            zoneName: CloudSync.zoneName,
            ownerName: state.role == .participant ? state.ownerName : CKCurrentUserDefaultName
        )
    }

    // MARK: Yerel değişiklikler

    func markDirty(_ name: String, delay: Double = 1.5) {
        guard state.role != .none else { return }
        state.dirty.insert(name)
        persist()
        debounce?.cancel()
        debounce = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            if Task.isCancelled { return }
            await sync()
        }
    }

    private func markAllDirty() {
        guard let store else { return }
        state.dirty.formUnion(store.allRecordNames)
    }

    // MARK: Paylaşımı başlat (sahip)

    func startSharing() async {
        guard !busy, let store else { return }
        busy = true
        defer { busy = false }
        do {
            try await ensureAccount()
            let db = container.privateCloudDatabase
            let zid = CKRecordZone.ID(zoneName: CloudSync.zoneName, ownerName: CKCurrentUserDefaultName)
            _ = try await db.save(CKRecordZone(zoneID: zid))

            let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zid)
            var share: CKShare
            do {
                if let existing = try await db.record(for: shareID) as? CKShare {
                    share = existing
                } else {
                    share = CKShare(recordZoneID: zid)
                }
            } catch {
                share = CKShare(recordZoneID: zid)
            }
            share[CKShare.SystemFieldKey.title] = "LittleBabbi" as CKRecordValue
            // Linki alan herkes katılabilir; linki yalnızca aileyle paylaşın.
            share.publicPermission = .readWrite
            let saved = try await db.save(share)
            let url = (saved as? CKShare)?.url ?? share.url

            if state.role != .owner {
                state.role = .owner
                state.ownerName = ""
                state.token = nil
            }
            state.shareURL = url?.absoluteString
            store.stampProfileForSharing()
            markAllDirty()
            persist()
            message = nil
            await sync()
        } catch {
            report(error)
        }
    }

    /// Davet linkini geçersiz kılar. Kayıtlar kendi iCloud'unuzda durmaya devam eder.
    func stopSharing() async {
        guard !busy, state.role == .owner else { return }
        busy = true
        defer { busy = false }
        do {
            let zid = CKRecordZone.ID(zoneName: CloudSync.zoneName, ownerName: CKCurrentUserDefaultName)
            let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zid)
            _ = try await container.privateCloudDatabase.deleteRecord(withID: shareID)
            state.shareURL = nil
            persist()
            message = "Paylaşım durduruldu. Eski davet linki artık çalışmaz."
        } catch let e as CKError where e.code == .unknownItem {
            state.shareURL = nil
            persist()
        } catch {
            report(error)
        }
    }

    // MARK: Katıl (katılımcı)

    /// Yapıştırılan davet linkiyle katılır.
    func join(link: String) async {
        let trimmed = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme?.hasPrefix("http") == true else {
            report(SyncError.badLink)
            return
        }
        busy = true
        do {
            try await ensureAccount()
            let metadata = try await container.shareMetadata(for: url)
            busy = false
            await accept(metadata)
        } catch {
            busy = false
            report(error)
        }
    }

    /// Davet linkine dokunulduğunda sistemin verdiği bilgiyle katılır.
    func accept(_ metadata: CKShare.Metadata) async {
        guard let store else {
            waitingInvite = metadata
            return
        }
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            if metadata.participantRole == .owner {
                throw SyncError.ownLink
            }
            if metadata.participantStatus != .accepted {
                _ = try await container.accept(metadata)
            }
            let zid = metadata.share.recordID.zoneID
            state.role = .participant
            state.ownerName = zid.ownerName
            state.token = nil
            state.shareURL = nil
            state.dirty = []
            store.preferRemoteProfile()
            markAllDirty()
            persist()
            message = nil
            await sync()
        } catch {
            report(error)
        }
    }

    /// Aileden ayrılır. Telefondaki kayıtlar silinmez.
    func leave() async {
        guard !busy, state.role == .participant else { return }
        busy = true
        defer { busy = false }
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
        _ = try? await container.sharedCloudDatabase.deleteRecord(withID: shareID)
        state = State()
        persist()
        message = "Aileden ayrıldınız. Kayıtlar bu telefonda duruyor."
    }

    // MARK: Eşitleme

    /// Son hâli almaya çalışır ama internet yavaşsa en çok bu kadar bekler.
    func freshen(maxWait: Double) async {
        guard state.role != .none else { return }
        if !syncing, let last = state.lastSync, Date().timeIntervalSince(last) < 5 { return }
        if !syncing { Task { @MainActor in await self.sync() } }
        let deadline = Date().addingTimeInterval(maxWait)
        repeat {
            try? await Task.sleep(nanoseconds: 100_000_000)
        } while syncing && Date() < deadline
    }

    /// Çağıran görev iptal edilse de (ekran kapanması, yeni kayıt) başlamış eşitleme yarıda kesilmez.
    func sync() async {
        guard state.role != .none else { return }
        await Task { @MainActor in
            let background = UIApplication.shared.beginBackgroundTask(withName: "sync")
            await self.runSync()
            if background != .invalid { UIApplication.shared.endBackgroundTask(background) }
        }.value
    }

    private func runSync() async {
        guard state.role != .none, let store else { return }
        if syncing {
            pending = true
            return
        }
        syncing = true
        defer { syncing = false }
        repeat {
            pending = false
            do {
                try await pull(store)
                try await push(store)
                state.lastSync = Date()
                persist()
                message = nil
                await ensureSubscription()
                await verifyShare()
            } catch {
                persist()
                report(error)
                return
            }
        } while pending
    }

    /// Sahibin telefonunda "Paylaşım açık" yazısı iCloud'daki gerçek durumu göstersin (açılışta bir kez bakılır).
    private func verifyShare() async {
        guard state.role == .owner, state.shareURL != nil, !shareChecked, !busy else { return }
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
        do {
            let share = try await container.privateCloudDatabase.record(for: shareID) as? CKShare
            shareChecked = true
            if let url = share?.url?.absoluteString, url != state.shareURL {
                state.shareURL = url
                persist()
            }
        } catch let e as CKError where e.code == .unknownItem {
            shareChecked = true
            state.shareURL = nil
            persist()
            message = "Aile paylaşımı iCloud'da kapanmış. \"Davet linki oluştur\"a basıp yeni linki eşinize gönderin."
        } catch {
            // Bağlantı sorunu; sonraki eşitlemede yeniden bakılır.
        }
    }

    private func pull(_ store: Store) async throws {
        var more = true
        var retried = false
        while more {
            let token = state.token.flatMap {
                try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0)
            }
            do {
                let result = try await database.recordZoneChanges(inZoneWith: zoneID, since: token)
                var records: [(name: String, data: Data)] = []
                for (id, item) in result.modificationResultsByID {
                    guard case .success(let modification) = item else { continue }
                    let record = modification.record
                    guard record.recordType == CloudSync.recordType,
                          let json = record["json"] as? String,
                          let data = json.data(using: .utf8) else { continue }
                    records.append((name: id.recordName, data: data))
                }
                let won = store.applyRemote(records)
                state.dirty.subtract(won)
                state.token = try? NSKeyedArchiver.archivedData(withRootObject: result.changeToken, requiringSecureCoding: true)
                more = result.moreComing
            } catch let e as CKError where e.code == .changeTokenExpired && !retried {
                retried = true
                state.token = nil
            }
        }
    }

    private func push(_ store: Store) async throws {
        let names = Array(state.dirty)
        guard !names.isEmpty else { return }
        var failure: Error?
        var start = 0
        while start < names.count {
            var sent: [String: String] = [:]
            var records: [CKRecord] = []
            // iCloud tek istekte en çok 2 MB alır; fotoğraflar yüzünden boyuta göre bölünür.
            var bytes = 0
            while start < names.count, records.count < 200, bytes < 900_000 {
                let name = names[start]
                start += 1
                guard let json = store.cloudJSON(for: name) else {
                    state.dirty.remove(name)
                    continue
                }
                let record = CKRecord(recordType: CloudSync.recordType, recordID: CKRecord.ID(recordName: name, zoneID: zoneID))
                record["json"] = json as CKRecordValue
                records.append(record)
                sent[name] = json
                bytes += json.utf8.count
            }
            if records.isEmpty { continue }
            let result = try await database.modifyRecords(saving: records, deleting: [], savePolicy: .allKeys, atomically: false)
            for (id, item) in result.saveResults {
                switch item {
                case .success:
                    // Gönderim sırasında yeniden değiştiyse bir sonraki turda tekrar gönderilir.
                    if store.cloudJSON(for: id.recordName) == sent[id.recordName] {
                        state.dirty.remove(id.recordName)
                    }
                case .failure(let error):
                    failure = error
                }
            }
            persist()
        }
        if let failure { throw failure }
    }

    /// Diğer telefon bir şey değiştirdiğinde iCloud'un bu telefonu sessiz bildirimle uyandırması için.
    private func ensureSubscription() async {
        let key = "cloudSubscription-" + state.role.rawValue + "-" + state.ownerName
        guard state.role != .none, !UserDefaults.standard.bool(forKey: key) else { return }
        let subscription = CKDatabaseSubscription(subscriptionID: "family-changes")
        let info = CKSubscription.NotificationInfo()
        info.shouldSendContentAvailable = true
        subscription.notificationInfo = info
        do {
            _ = try await database.save(subscription)
            UserDefaults.standard.set(true, forKey: key)
        } catch {
            // Bir sonraki eşitlemede yeniden denenir; uygulama açıkken eşitleme zaten sürüyor.
        }
    }

    private func ensureAccount() async throws {
        let status = try await container.accountStatus()
        guard status == .available else { throw SyncError.noAccount }
    }

    // MARK: Hatalar

    private func report(_ error: Error) {
        if let e = error as? SyncError {
            switch e {
            case .noAccount:
                message = "Bu telefonda iCloud'a giriş yapılmamış ya da iCloud Drive kapalı. Ayarlar'dan iCloud'u açıp tekrar deneyin."
            case .badLink:
                message = "Bu bir davet linkine benzemiyor. Linkin tamamını yapıştırın."
            case .ownLink:
                message = "Bu sizin kendi davet linkiniz. Linki eşinize gönderin."
            }
            return
        }
        guard let ck = error as? CKError else {
            message = "Eşitlenemedi: \(error.localizedDescription)"
            return
        }
        switch ck.code {
        case .operationCancelled:
            // Yarıda kesilmiş; sonraki eşitleme kaldığı yerden sürdürür.
            message = nil
        case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy:
            message = "Şu an iCloud'a ulaşılamıyor. Bağlantı gelince kendiliğinden eşitlenecek."
        case .notAuthenticated:
            message = "Bu telefonda iCloud'a giriş yapılmamış. Ayarlar'dan iCloud'u açıp tekrar deneyin."
        case .quotaExceeded:
            message = "iCloud saklama alanı dolu. Yer açılınca eşitleme devam eder."
        case .zoneNotFound, .userDeletedZone:
            if state.role == .participant {
                message = "Paylaşılan aile alanına ulaşılamadı. Yeni katıldıysanız birkaç saniye içinde düzelir. Sürerse eşinizden davet linkini yeniden isteyip linke dokunun; kayıtlarınız silinmez."
            } else {
                state.token = nil
                persist()
                message = "iCloud'daki aile alanı bulunamadı. \"Davet linki oluştur\" ile yeniden kurabilirsiniz."
            }
        case .serverRejectedRequest:
            message = "iCloud kaydı kabul etmedi. Veri yapısı (Item) henüz yayına alınmamış olabilir. Ayrıntı: \(ck.localizedDescription)"
        case .unknownItem:
            message = "iCloud veri yapısı henüz yayına alınmamış görünüyor (Item kaydı bulunamadı)."
        case .partialFailure:
            let inner = ck.partialErrorsByItemID?.values.first
            if let inner, (inner as? CKError)?.code != .partialFailure {
                report(inner)
            } else {
                message = "Bazı kayıtlar eşitlenemedi: \(ck.localizedDescription)"
            }
        default:
            message = "Eşitlenemedi (\(ck.code.rawValue)): \(ck.localizedDescription)"
        }
    }
}

// MARK: Davet linkine dokunulduğunda

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        _ = Store.shared
        UNUserNotificationCenter.current().delegate = self
        Reminders.registerCategories()
        application.registerForRemoteNotifications()
        return true
    }

    // Bu iki yöntem bilerek completionHandler'lı: async sürümleri bitişi arka planda bildiriyor ve
    // bildirime dokununca iOS "Call must be made on main thread" ile uygulamayı kapatıyor.

    /// Uygulama açıkken de hatırlatma görünsün.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        DispatchQueue.main.async {
            completionHandler([.banner, .sound, .list])
        }
    }

    /// Bildirime dokunma ve ilaç bildirimindeki "Aldım".
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        guard response.actionIdentifier == "taken",
              let medText = info["med"] as? String, let med = UUID(uuidString: medText),
              let dayText = info["day"] as? String, let minute = info["minute"] as? Int else {
            DispatchQueue.main.async { completionHandler() }
            return
        }
        DispatchQueue.main.async {
            Task { @MainActor in
                let parts = dayText.split(separator: "-").compactMap { Int($0) }
                var comps = DateComponents()
                if parts.count == 3 { comps.year = parts[0]; comps.month = parts[1]; comps.day = parts[2] }
                let day = Calendar.current.date(from: comps) ?? Date()
                Store.shared.setDose(taken: true, med: med, on: day, minute: minute)
                await CloudSync.shared.sync()
                completionHandler()
            }
        }
    }

    /// iCloud'dan gelen sessiz bildirim: diğer telefonda bir şey değişti.
    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        _ = Store.shared
        await CloudSync.shared.sync()
        return .newData
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        config.delegateClass = SceneDelegate.self
        return config
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let metadata = connectionOptions.cloudKitShareMetadata {
            Task { @MainActor in
                await CloudSync.shared.accept(metadata)
            }
        }
    }

    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        Task { @MainActor in
            await CloudSync.shared.accept(cloudKitShareMetadata)
        }
    }
}
