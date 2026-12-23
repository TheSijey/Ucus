import AppIntents
import Foundation

/// Kilit ekranı ve Dynamic Island'daki emzirme butonları.
/// Widget eklentisinde de derlenir ama çalıştığında uygulamanın içinde çalışır (LiveActivityIntent).
struct NursingControlIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Emzirme sayacı"
    static var description = IntentDescription("Emzirme sayacını duraklatır, memeyi değiştirir ya da bitirir.")
    static var isDiscoverable: Bool = false
    /// Kilit açılmadan çalışsın: emzirme verisi telefon kilitliyken de okunabilir durumda.
    static var authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed
    static var openAppWhenRun: Bool = false

    /// iOS 26: uygulamayı öne getirmeden, arka planda çalış.
    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    /// "pause", "resume", "left", "right", "finish". Ne isteneceği açık yazılır: kart gecikmişse
    /// "tersine çevir" yanlış sonuç verirdi. ("toggle" ve "switch" eski kartlar için duruyor.)
    @Parameter(title: "İşlem")
    var action: String

    init() {
        action = "toggle"
    }

    init(action: String) {
        self.action = action
    }

    func perform() async throws -> some IntentResult {
        #if LB_APP
        await NursingControl.handle(action)
        #endif
        return .result()
    }
}
