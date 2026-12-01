import SwiftUI

struct HandSheet: View {
    @EnvironmentObject var game: Game
    @Environment(\.dismiss) private var dismiss

    @State private var e: Entry
    /// nil = seçilmedi, -1 = kimse bitmedi, 0...3 = bitiren
    @State private var finisher: Int?
    @State private var confirmDelete = false
    @FocusState private var focused: Int?

    let isNew: Bool
    let onSave: (Entry) -> Void

    init(entry: Entry, isNew: Bool, onSave: @escaping (Entry) -> Void) {
        _e = State(initialValue: entry)
        _finisher = State(initialValue: isNew ? nil : (entry.bitiren ?? -1))
        self.isNew = isNew
        self.onSave = onSave
    }

    private var handNo: Int { game.handNumber(before: e.id) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(0..<4, id: \.self) { i in
                        finisherRow(title: game.state.names[i], value: i, color: Palette.onSurface(i))
                    }
                    finisherRow(title: "Kimse bitmedi", value: -1, color: .primary)
                } header: {
                    Text("Kim bitirdi?")
                } footer: {
                    Text("\(handNo + 1). el · dağıtan \(game.state.names[game.dealer(forHand: handNo)])")
                }

                if let f = finisher, f >= 0 {
                    Section("Nasıl bitti?") {
                        Picker("Bitiş", selection: $e.kind) {
                            ForEach(FinishKind.allCases) { k in Text(k.title).tag(k) }
                        }
                        .pickerStyle(.segmented)
                        Toggle("Okey ile bitti", isOn: $e.okey)
                    }
                }

                if finisher != nil {
                    ForEach(0..<4, id: \.self) { i in playerSection(i) }
                }

                if !isNew {
                    Section {
                        Button("Bu eli sil", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isNew ? "El sonu" : "Eli düzenle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") { dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text(isNew ? "El sonu" : "Eli düzenle").font(.headline)
                        if e.multiplier > 1 {
                            Text("Çarpan ×\(e.multiplier)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") {
                        onSave(e)
                        dismiss()
                    }
                    .disabled(finisher == nil)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Tamam") { focused = nil }
                }
            }
            .confirmationDialog("Bu el silinsin mi?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Sil", role: .destructive) {
                    game.delete(e.id)
                    dismiss()
                }
            }
        }
        .tint(Palette.felt)
    }

    private func finisherRow(title: String, value: Int, color: Color) -> some View {
        Button {
            finisher = value
            if value < 0 {
                e.bitiren = nil
                e.kind = .normal
                e.okey = false
            } else {
                e.bitiren = value
            }
        } label: {
            HStack {
                Text(title).foregroundStyle(color)
                Spacer()
                if finisher == value {
                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Palette.felt)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func playerSection(_ i: Int) -> some View {
        let isFinisher = e.bitiren == i
        Section {
            if isFinisher {
                Text("Eli bitirdi: −\(game.state.rules.bitis) × \(e.multiplier)")
                    .foregroundStyle(.secondary)
            } else {
                HStack {
                    Text("Kalan taş toplamı")
                    Spacer()
                    TextField("0", text: $e.rows[i].kalan)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: 110)
                        .focused($focused, equals: i)
                        .disabled(e.rows[i].acmadi)
                }
                Toggle("Açmadı", isOn: Binding(
                    get: { e.rows[i].acmadi },
                    set: { v in
                        e.rows[i].acmadi = v
                        if v { e.rows[i].ciftGitti = false }
                    }
                ))
                Toggle("Çift gitti", isOn: Binding(
                    get: { e.rows[i].ciftGitti },
                    set: { v in
                        e.rows[i].ciftGitti = v
                        if v { e.rows[i].acmadi = false }
                    }
                ))
            }
            Stepper("Ceza: \(e.rows[i].ceza)", value: $e.rows[i].ceza, in: 0...20)
        } header: {
            HStack {
                Text(game.state.names[i])
                    .foregroundStyle(Palette.onSurface(i))
                Spacer()
                Text(fmt(game.score(e, player: i)))
                    .font(.title3.weight(.heavy))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            }
            .textCase(nil)
        }
    }
}
