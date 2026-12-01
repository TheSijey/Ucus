import SwiftUI
import UIKit

@main
struct Okey101App: App {
    @StateObject private var game = Game()
    @AppStorage("ekranAcik") private var keepAwake = true
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(game)
                .onAppear { UIApplication.shared.isIdleTimerDisabled = keepAwake }
                .onChange(of: keepAwake) { _, v in UIApplication.shared.isIdleTimerDisabled = v }
                .onChange(of: phase) { _, p in
                    UIApplication.shared.isIdleTimerDisabled = (p == .active) && keepAwake
                }
        }
    }
}
