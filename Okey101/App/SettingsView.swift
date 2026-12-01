import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var game: Game
    @Environment(\.dismiss) private var dismiss
    @AppStorage("ekranAcik") private var keepAwake = true
    @State private var confirmReset = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(0..<4, id: \.self) { i in
                        HStack {
                            Circle().fill(Palette.onSurface(i)).frame(width: 10, height: 10)
                            TextField("\(i + 1). oyuncu", text: $game.state.names[i])
                                .textInputAutocapitalization(.words)
                                .autocorrectionDisabled()
                        }
                    }
                } header: {
                    Text("Oyuncular")
                } footer: {
                    Text("İsimleri dağıtım sırasına göre yazın (1 → 2 → 3 → 4). Her el kaydedildiğinde dağıtma sırası bir sonrakine geçer.")
                }

                Section("Dağıtım") {
                    Picker("Şu an dağıtan", selection: Binding(
                        get: { game.currentDealer },
                        set: { game.setDealer($0) }
                    )) {
                        ForEach(0..<4, id: \.self) { i in Text(game.state.names[i]).tag(i) }
                    }
                }

                Section {
                    numberRow("Ceza puanı", $game.state.rules.ceza)
                    numberRow("Açmayan (elde)", $game.state.rules.acmadi)
                    numberRow("Bitiren alır (eksi)", $game.state.rules.bitis)
                    numberRow("Taş cezası katı", $game.state.rules.tasKat)
                    Stepper(value: $game.state.rules.eller, in: 0...30) {
                        HStack {
                            Text("El sayısı")
                            Spacer()
                            Text(game.state.rules.eller == 0 ? "Sınırsız" : "\(game.state.rules.eller)")
                                .foregroundStyle(.secondary)
                        }
                    }
                    Toggle("Eşli oyun (1–3 ve 2–4)", isOn: $game.state.rules.esli)
                } header: {
                    Text("Kurallar")
                } footer: {
                    Text("Bitiren −101, açmayan 202, diğerleri elinde kalan taşların toplamını yazar. Çift, elden veya okey ile bitişte puanlar ×2, okey ile çift/elden bitişte ×4. Cezalar çarpılmaz. Atılan taşı alma cezası taşın sayısı ×10. En düşük toplam kazanır.")
                }

                Section {
                    Toggle("Oyun sırasında ekran kapanmasın", isOn: $keepAwake)
                }

                Section {
                    Button("Yeni oyun başlat", role: .destructive) { confirmReset = true }
                } footer: {
                    Text("Tüm eller ve cezalar silinir; isimler ve kurallar kalır.")
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Oyuncular ve kurallar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bitti") { dismiss() }
                }
            }
            .confirmationDialog("Tüm eller silinsin mi?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Yeni oyun", role: .destructive) {
                    game.newGame()
                    dismiss()
                }
            }
        }
        .tint(Palette.felt)
    }

    private func numberRow(_ title: String, _ value: Binding<Int>) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField("0", value: value, format: .number)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 90)
        }
    }
}
