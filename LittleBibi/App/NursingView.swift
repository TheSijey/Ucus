import SwiftUI

/// Gece kullanımı için karanlık emzirme sayacı.
struct NursingView: View {
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDiscard = false
    @State private var burpLogged = false
    @State private var manual: EditorTarget?
    @State private var lastBefore: UUID?
    @State private var askEarlier = false
    /// "Daha önce bitti"ye basıldığı an; saatler pencere açıkken kaymasın.
    @State private var askedAt = Date()

    private let night = Color(hex: 0x15111C)
    private let panel = Color(hex: 0x261E36)
    private let lilac = Color(hex: 0xBCA2EC)
    private let soft = Color(hex: 0xB5ABC8)

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            content(now: context.date)
        }
        .preferredColorScheme(.dark)
        .onChange(of: store.nursing?.id) { old, new in
            // Başka bir telefondan bitirildi ya da vazgeçildi.
            if old != nil, new == nil { dismiss() }
        }
    }

    private func content(now: Date) -> some View {
        let n = store.nursing
        return VStack(spacing: 14) {
            HStack {
                Button {
                    dismiss()
                } label: {
                    Label("Bugün", systemImage: "chevron.left")
                        .font(.body.weight(.semibold))
                        .frame(minHeight: 44)
                }
                .foregroundStyle(lilac)
                Spacer()
                if n != nil {
                    Button("Vazgeç") { confirmDiscard = true }
                        .font(.body)
                        .foregroundStyle(soft)
                        .frame(minHeight: 44)
                }
            }

            VStack(spacing: 6) {
                Text(statusText(n))
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(lilac)
                Text(clockText(currentSeconds(n, now: now)))
                    .font(.system(size: 76, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                Text("Bu seans toplam · \(clockText(n?.total(at: now) ?? 0))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(soft)
            }
            .padding(.top, 8)
            .accessibilityElement(children: .combine)

            HStack(spacing: 14) {
                sideButton(.left, n: n, now: now)
                sideButton(.right, n: n, now: now)
            }
            .layoutPriority(1)

            if let n {
                missedRow(n)
            } else {
                Text(store.suggestedSide.map { "Öneri: \($0.title) taraftan başlayın" } ?? "Başlamak için emzirdiğiniz tarafa dokunun")
                    .font(.footnote)
                    .foregroundStyle(soft)
                Button {
                    lastBefore = store.lastNursing?.id
                    manual = EditorTarget(entry: Entry(kind: .nursing, start: Date().addingTimeInterval(-15 * 60)), isNew: true)
                } label: {
                    Label("Sayaç olmadan elle gir", systemImage: "square.and.pencil")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .foregroundStyle(lilac)
            }

            Spacer(minLength: 0)

            HStack(spacing: 10) {
                Button {
                    store.nursingPauseResume()
                } label: {
                    Text(n?.isRunning == true ? "Duraklat" : "Devam et")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(panel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .disabled(n?.side == nil)
                .opacity(n?.side == nil ? 0.4 : 1)

                Button {
                    store.logBurp()
                    burpLogged = true
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        burpLogged = false
                    }
                } label: {
                    Text(burpLogged ? "Kaydedildi" : "Gaz çıktı")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(panel, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
            .foregroundStyle(.white)

            Button {
                store.finishNursing()
                dismiss()
            } label: {
                Text("Bitir ve kaydet")
                    .font(.headline)
                    .foregroundStyle(night)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .background(Color(hex: 0xF1EAFB), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .disabled(n == nil)
            .opacity(n == nil ? 0.4 : 1)

            if let n, !earlierOptions(n, at: now).isEmpty {
                Button("Daha önce bitti") {
                    askedAt = Date()
                    askEarlier = true
                }
                .font(.body.weight(.semibold))
                .foregroundStyle(lilac)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
                .confirmationDialog("Emzirme ne zaman bitti?", isPresented: $askEarlier, titleVisibility: .visible) {
                    ForEach(store.nursing.map { earlierOptions($0, at: askedAt) } ?? [], id: \.self) { m in
                        let end = askedAt.addingTimeInterval(Double(-m) * 60)
                        Button("\(m) dk önce · \(Fmt.time(end))") {
                            store.finishNursing(at: end)
                            dismiss()
                        }
                    }
                    Button("Vazgeç", role: .cancel) {}
                } message: {
                    Text("Durdurmayı unuttuğunuz dakikalar süreden düşülür ve emzirme kaydedilir.")
                }
            }

            if n == nil || store.nursingStarter != nil {
                Text(store.nursingStarter.map { "\($0) başlattı. Buradan da duraklatabilir ya da bitirebilirsiniz." }
                     ?? "Sayaç kilit ekranında da görünür. Bu ekranı kapatsanız da çalışmaya devam eder.")
                    .font(.caption)
                    .foregroundStyle(soft)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(night.ignoresSafeArea())
        .sheet(item: $manual, onDismiss: {
            // Elle kayıt eklendiyse sayaç ekranını da kapat.
            if store.lastNursing?.id != lastBefore { dismiss() }
        }) { target in
            EntryEditor(entry: target.entry, isNew: target.isNew)
                .environmentObject(store)
        }
        .confirmationDialog("Bu emzirme kaydedilmeden bütün telefonlardan silinsin mi?", isPresented: $confirmDiscard, titleVisibility: .visible) {
            Button("Sil ve kapat", role: .destructive) {
                store.discardNursing()
                dismiss()
            }
            Button("Devam et", role: .cancel) {}
        }
    }

    /// Sayaç geç başlatıldıysa seçili memeye dakika ekleme satırı.
    private func missedRow(_ n: ActiveNursing) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Geç mi başlattınız?")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white)
                Text(n.addedHere >= 60 ? "+\(Int(n.addedHere / 60)) dk eklendi · \(Fmt.time(n.startedAt))" : "Başlangıç \(Fmt.time(n.startedAt))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(soft)
            }
            Spacer(minLength: 4)
            missedButton("−1", minutes: -1, enabled: n.addedHere >= 60)
            missedButton("+1", minutes: 1)
            missedButton("+5", minutes: 5)
        }
        .disabled(n.side == nil)
    }

    private func missedButton(_ title: String, minutes: Int, enabled: Bool = true) -> some View {
        Button {
            store.nursingAddMissed(minutes: minutes)
        } label: {
            Text(title)
                .font(.body.weight(.bold).monospacedDigit())
                .foregroundStyle(lilac)
                .frame(width: 50, height: 44)
                .background(panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.4)
        .accessibilityLabel(minutes > 0 ? "\(minutes) dakika ekle" : "Eklenen 1 dakikayı geri al")
    }

    /// Kaç dakika önce bitmiş olabilir; son dilimden uzun seçenekler gösterilmez.
    private func earlierOptions(_ n: ActiveNursing, at now: Date) -> [Int] {
        let room = now.timeIntervalSince(n.earliestEnd(at: now))
        return [5, 10, 15, 20, 30].filter { Double($0) * 60 < room }
    }

    private func statusText(_ n: ActiveNursing?) -> String {
        guard let n, let side = n.side else { return "HAZIR" }
        return "\(side.title.uppercased(with: Locale(identifier: "tr_TR"))) MEME · \(n.isRunning ? "DEVAM EDİYOR" : "DURAKLATILDI")"
    }

    private func currentSeconds(_ n: ActiveNursing?, now: Date) -> Double {
        guard let n, let side = n.side else { return 0 }
        return n.elapsed(side, at: now)
    }

    private func sideButton(_ side: Side, n: ActiveNursing?, now: Date) -> some View {
        let active = n?.side == side && n?.isRunning == true
        let seconds = n?.elapsed(side, at: now) ?? 0
        return Button {
            store.nursingTap(side)
        } label: {
            VStack(spacing: 6) {
                Text(side.title)
                    .font(.title.bold())
                Text(clockText(seconds))
                    .font(.body.monospacedDigit())
                Text(active ? "Çalışıyor" : " ")
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(active ? night : .white)
            .frame(maxWidth: .infinity, minHeight: 104, maxHeight: 150)
            .background(active ? lilac : panel, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(side.title) meme, \(Fmt.duration(seconds))\(active ? ", çalışıyor" : "")")
        .accessibilityHint(active ? "Duraklatmak için dokunun" : "Bu tarafa geçmek için dokunun")
    }
}
