import SwiftUI

@main
struct LittleBibiApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = Store.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environment(\.locale, Locale(identifier: "tr_TR"))
                .tint(Theme.primary)
                .fontDesign(.rounded)
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var store: Store
    @State private var showNursing = false
    @State private var showOnboarding = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            TodayView(showNursing: $showNursing)
                .tabItem { Label("Bugün", systemImage: "house.fill") }
            HistoryView()
                .tabItem { Label("Geçmiş", systemImage: "calendar") }
            HealthView()
                .tabItem { Label("Sağlık", systemImage: "cross.case.fill") }
            SettingsView()
                .tabItem { Label("Diğer", systemImage: "ellipsis.circle") }
        }
        .fullScreenCover(isPresented: $showNursing) {
            NursingView()
        }
        .sheet(isPresented: $showOnboarding) {
            OnboardingView()
                .interactiveDismissDisabled()
        }
        .onAppear {
            if !store.profile.onboarded { showOnboarding = true }
        }
        .task(id: scenePhase) {
            // Uygulama açıkken aile kayıtlarını düzenli olarak eşitle.
            guard scenePhase == .active else { return }
            Reminders.refresh(store)
            while !Task.isCancelled {
                await CloudSync.shared.sync()
                // Emzirme sürerken diğer telefonun dokunuşları çabuk görünsün.
                try? await Task.sleep(nanoseconds: store.nursing == nil ? 15_000_000_000 : 4_000_000_000)
            }
        }
        .onOpenURL { url in
            if url.host == "nursing", store.profile.onboarded { showNursing = true }
        }
    }
}

/// İlk açılışta bir kez sorulan temel bilgiler.
struct OnboardingView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var role = "Anne"
    @State private var customName = ""
    @State private var babyName = ""
    @State private var born = false
    @State private var birthDate = Date()

    private let roles = ["Anne", "Baba", "Diğer"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("LittleBabbi'ye hoş geldiniz")
                            .font(.title2.bold())
                            .foregroundStyle(Theme.ink)
                        Text("Küçük anlar, büyük anılar. Başlamak için birkaç bilgi yeterli; hepsini sonra Diğer sekmesinden değiştirebilirsiniz.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.muted)
                    }
                    .padding(.vertical, 4)
                }
                Section("Siz kimsiniz?") {
                    Picker("Kayıtlarda görünecek ad", selection: $role) {
                        ForEach(roles, id: \.self) { Text($0) }
                    }
                    .pickerStyle(.segmented)
                    if role == "Diğer" {
                        TextField("Adınız (ör. Babaanne)", text: $customName)
                    }
                }
                Section("Bebek") {
                    TextField("Bebeğin adı (isteğe bağlı)", text: $babyName)
                    Toggle("Bebek doğdu", isOn: $born)
                    if born {
                        DateRow("Doğum tarihi", selection: $birthDate, in: ...Date(), displayedComponents: .date)
                    }
                }
                Section {
                    Button("Başla") {
                        var p = store.profile
                        let custom = customName.trimmingCharacters(in: .whitespaces)
                        p.myName = role == "Diğer" ? (custom.isEmpty ? "Diğer" : custom) : role
                        p.babyName = babyName.trimmingCharacters(in: .whitespaces)
                        p.birthDate = born ? birthDate : nil
                        p.onboarded = true
                        store.updateProfile(p)
                        dismiss()
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            .keyboardDismissable()
            .navigationTitle("Kurulum")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
