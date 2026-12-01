import SwiftUI

struct ContentView: View {
    @EnvironmentObject var game: Game

    @State private var handSheet: Entry?
    @State private var tilePlayer: TilePick?
    @State private var showSettings = false
    @State private var penaltyToDelete: Entry?
    @State private var confirmUndo = false
    @State private var toast: Toast?

    struct TilePick: Identifiable { let id: Int }
    struct Toast: Equatable { let text: String; let undo: UUID? }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    header
                    if game.isDone { banner }
                    if game.state.rules.esli { teams }
                    tiles
                    addButton
                    history
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 40)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
            .background(
                RadialGradient(colors: [Palette.felt, Palette.feltDark],
                               center: .top, startRadius: 40, endRadius: 900)
                    .ignoresSafeArea()
            )
            .navigationTitle("101 Okey")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Palette.feltDark, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { confirmUndo = true } label: { Image(systemName: "arrow.uturn.backward") }
                        .disabled(game.state.log.isEmpty)
                        .accessibilityLabel("Son kaydı geri al")
                    ShareLink(item: game.summaryText) { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("Skoru paylaş")
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                        .accessibilityLabel("Oyuncular ve kurallar")
                }
            }
            .tint(.white)
        }
        .sheet(item: $handSheet) { e in
            HandSheet(entry: e, isNew: !game.state.log.contains { $0.id == e.id }) { saved in
                let isNew = !game.state.log.contains { $0.id == saved.id }
                game.saveHand(saved)
                Haptic.success()
                show(isNew ? "\(game.handCount). el kaydedildi" : "El güncellendi", undo: isNew ? saved.id : nil)
            }
            .environmentObject(game)
        }
        .sheet(item: $tilePlayer) { p in
            TilePicker(name: game.state.names[p.id], multiplier: game.state.rules.tasKat) { n in
                let id = game.addTilePenalty(player: p.id, tile: n)
                Haptic.tap()
                show("\(game.state.names[p.id]) +\(n * game.state.rules.tasKat) (taş \(n))", undo: id)
            }
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $showSettings) {
            SettingsView().environmentObject(game)
        }
        .confirmationDialog("Son kayıt silinsin mi?", isPresented: $confirmUndo, titleVisibility: .visible) {
            Button("Geri al", role: .destructive) { game.undoLast() }
        }
        .confirmationDialog("Bu ceza silinsin mi?", isPresented: Binding(
            get: { penaltyToDelete != nil }, set: { if !$0 { penaltyToDelete = nil } }
        ), titleVisibility: .visible) {
            Button("Sil", role: .destructive) {
                if let e = penaltyToDelete { game.delete(e.id) }
                penaltyToDelete = nil
            }
        }
        .overlay(alignment: .bottom) { toastView }
    }

    // MARK: Parçalar

    private var header: some View {
        HStack(spacing: 8) {
            Text(game.isDone ? "Oyun bitti"
                 : game.state.rules.eller > 0 ? "El \(game.handCount + 1) / \(game.state.rules.eller)"
                 : "El \(game.handCount + 1)")
                .pill()
            if !game.isDone {
                Menu {
                    ForEach(0..<4, id: \.self) { i in
                        Button(game.state.names[i]) { game.setDealer(i) }
                    }
                } label: {
                    Text("Dağıtan: \(game.state.names[game.currentDealer])").pill()
                }
                .accessibilityHint("Dağıtanı değiştirmek için dokunun")
            }
            Spacer()
        }
        .foregroundStyle(.white)
    }

    private var banner: some View {
        Text("\(game.state.rules.eller) el bitti. Kazanan: \(game.winnerText)")
            .font(.headline)
            .foregroundStyle(.black)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Palette.accent, in: RoundedRectangle(cornerRadius: 14))
    }

    private var teams: some View {
        let t = game.totals, n = game.state.names
        let a = t[0] + t[2], b = t[1] + t[3]
        return HStack(spacing: 10) {
            teamBox("\(n[0]) & \(n[2])", a, lead: a < b)
            teamBox("\(n[1]) & \(n[3])", b, lead: b < a)
        }
    }

    private func teamBox(_ title: String, _ v: Int, lead: Bool) -> some View {
        HStack {
            Text(title).font(.subheadline).lineLimit(1).foregroundStyle(.white.opacity(0.8))
            Spacer()
            Text(fmt(v)).font(.title2.bold()).monospacedDigit().foregroundStyle(.white)
        }
        .padding(12)
        .background(.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.accent, lineWidth: lead ? 2 : 0))
    }

    private var tiles: some View {
        let cols = [GridItem(.adaptive(minimum: 150), spacing: 12)]
        return LazyVGrid(columns: cols, spacing: 12) {
            ForEach(0..<4, id: \.self) { i in
                TileView(index: i,
                         onPenalty: {
                             let id = game.addPenalty(player: i)
                             Haptic.tap()
                             show("\(game.state.names[i]) +\(game.state.rules.ceza) ceza", undo: id)
                         },
                         onTile: { tilePlayer = TilePick(id: i) })
            }
        }
    }

    private var addButton: some View {
        Button {
            handSheet = Entry(type: .el, bitiren: nil)
        } label: {
            Text("El sonu ekle")
                .font(.title3.weight(.heavy))
                .frame(maxWidth: .infinity, minHeight: 58)
                .foregroundStyle(.black)
                .background(Palette.accent, in: RoundedRectangle(cornerRadius: 16))
                .shadow(color: .black.opacity(0.25), radius: 8, y: 6)
        }
        .buttonStyle(.plain)
    }

    private var history: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Eller").font(.headline).padding(.bottom, 8)
            if game.state.log.isEmpty {
                Text("Henüz el yok. Her elin sonunda “El sonu ekle”ye dokunun; masadaki cezalar için taşların altındaki butonları kullanın.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                HistoryTable(onEdit: { handSheet = $0 }, onPenalty: { penaltyToDelete = $0 })
                Text("Altı çizili puan eli bitireni gösterir. Düzenlemek ya da silmek için satıra dokunun.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.top, 8)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    @ViewBuilder private var toastView: some View {
        if let t = toast {
            HStack(spacing: 12) {
                Text(t.text).font(.subheadline).foregroundStyle(.white).lineLimit(2)
                if let id = t.undo {
                    Button("Geri al") {
                        game.delete(id)
                        withAnimation { toast = nil }
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Palette.accent, in: RoundedRectangle(cornerRadius: 10))
                    .foregroundStyle(.black)
                }
            }
            .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 8)
            .background(Color.black.opacity(0.9), in: RoundedRectangle(cornerRadius: 14))
            .padding(.bottom, 12)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func show(_ text: String, undo: UUID?) {
        let t = Toast(text: text, undo: undo)
        withAnimation { toast = t }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            if toast == t { withAnimation { toast = nil } }
        }
    }
}

// MARK: - Taş

struct TileView: View {
    @EnvironmentObject var game: Game
    let index: Int
    let onPenalty: () -> Void
    let onTile: () -> Void

    var body: some View {
        let color = Palette.players[index]
        let isDealer = !game.isDone && game.currentDealer == index
        let hasLog = !game.state.log.isEmpty
        let rank = game.rank(of: index)
        VStack(spacing: 6) {
            Text("Dağıtıyor")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.black)
                .padding(.horizontal, 9).padding(.vertical, 2)
                .background(Palette.accent, in: Capsule())
                .opacity(isDealer ? 1 : 0)
                .accessibilityHidden(!isDealer)
            Text(game.state.names[index])
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            Text(fmt(game.totals[index]))
                .font(.system(size: 50, weight: .heavy, design: .rounded))
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            Circle()
                .strokeBorder(color, lineWidth: 3)
                .background(Circle().fill(hasLog && rank == 1 ? color : .clear))
                .frame(width: 15, height: 15)
            Text(hasLog ? "\(rank). sırada" + (game.state.rules.esli ? " · Takım \(index % 2 + 1)" : "") : "—")
                .font(.footnote)
                .foregroundStyle(Color(white: 0.4))
            Button(action: onPenalty) {
                Text("Ceza +\(game.state.rules.ceza)")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(color, lineWidth: 1.5))
            }
            Button(action: onTile) {
                Text("Taş cezası ×\(game.state.rules.tasKat)")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(color, style: StrokeStyle(lineWidth: 1.5, dash: [5, 3])))
            }
        }
        .foregroundStyle(color)
        .buttonStyle(.plain)
        .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 16)
        .background(
            ZStack(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 14).fill(Palette.tileEdge)
                RoundedRectangle(cornerRadius: 14).fill(Palette.tile).padding(.bottom, 6)
            }
        )
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.accent, lineWidth: isDealer ? 4 : 0))
        .shadow(color: .black.opacity(0.3), radius: 10, y: 8)
        .environment(\.colorScheme, .light)
    }
}

// MARK: - Taş cezası seçici

struct TilePicker: View {
    let name: String
    let multiplier: Int
    let onPick: (Int) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("\(name): atılan taş kaç?").font(.title3.bold())
            Text("Taşın üstündeki sayıya dokunun. Ceza = sayı × \(multiplier).")
                .font(.subheadline).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                ForEach(1...13, id: \.self) { n in
                    Button {
                        onPick(n)
                        dismiss()
                    } label: {
                        Text("\(n)")
                            .font(.title2.weight(.heavy))
                            .foregroundStyle(.black)
                            .frame(maxWidth: .infinity, minHeight: 54)
                            .background(Palette.tile, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.tileEdge, lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(n) taşı, \(n * multiplier) ceza")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(20)
    }
}

// MARK: - Geçmiş tablosu

struct HistoryTable: View {
    @EnvironmentObject var game: Game
    let onEdit: (Entry) -> Void
    let onPenalty: (Entry) -> Void

    private func row<A: View, B: View>(@ViewBuilder first: () -> A, @ViewBuilder cell: @escaping (Int) -> B) -> some View {
        HStack(spacing: 6) {
            first().frame(width: 62, alignment: .leading)
            ForEach(0..<4, id: \.self) { i in
                cell(i).frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    var body: some View {
        let log = game.state.log
        var numbers: [UUID: Int] = [:]
        var k = 0
        for e in log where e.type == .el {
            k += 1
            numbers[e.id] = k
        }
        let t = game.totals
        let reversed = Array(log.reversed())
        return VStack(spacing: 0) {
            row(first: { Text("El").foregroundStyle(.secondary) }) { i in
                Text(game.state.names[i]).lineLimit(1).foregroundStyle(Palette.onSurface(i))
            }
            .font(.caption.weight(.semibold))
            .padding(.vertical, 6)
            Divider()
            ForEach(reversed) { e in
                row(first: {
                    Text(label(e, number: numbers[e.id] ?? 0)).foregroundStyle(.secondary)
                }) { i in
                    cellText(e, i)
                }
                .font(.subheadline.monospacedDigit())
                .padding(.vertical, 9)
                .contentShape(Rectangle())
                .onTapGesture {
                    if e.type == .el { onEdit(e) } else { onPenalty(e) }
                }
                Divider()
            }
            row(first: { Text("Toplam").foregroundStyle(.secondary) }) { i in
                Text(fmt(t[i])).fontWeight(.heavy)
            }
            .font(.subheadline.monospacedDigit())
            .padding(.top, 9)
        }
    }

    private func label(_ e: Entry, number: Int) -> String {
        if e.type == .el {
            return "\(number)" + (e.multiplier > 1 ? " ×\(e.multiplier)" : "")
        }
        if let n = e.tas { return "Taş \(n)" }
        return "Ceza"
    }

    private func cellText(_ e: Entry, _ i: Int) -> Text {
        let v = i < e.scores.count ? e.scores[i] : 0
        if e.type == .ceza {
            return Text(v != 0 ? "+\(v)" : "").foregroundColor(.secondary)
        }
        let won = e.bitiren == i
        return Text(fmt(v)).fontWeight(won ? .bold : .regular).underline(won)
    }
}

// MARK: - Yardımcı

extension View {
    func pill() -> some View {
        self.font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(.black.opacity(0.22), in: Capsule())
    }
}
