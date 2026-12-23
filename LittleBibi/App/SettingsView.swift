import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @State private var babyName = ""
    @State private var myName = ""
    @State private var born = false
    @State private var birthDate = Date()
    @State private var sex: BabySex?
    @State private var loaded = false
    @State private var exportURL: URL?
    @ObservedObject private var cloud = CloudSync.shared
    @State private var inviteLink = ""
    @State private var confirmStop = false
    @State private var confirmLeave = false
    @State private var confirmClear = false
    @State private var clearText = ""
    @State private var restored: Int?
    @State private var cleared = false
    @AppStorage(Reminders.scheduleKey) private var remindSchedule = false
    @AppStorage(Reminders.vitaminKey) private var remindVitamin = false
    @AppStorage(Reminders.vitaminMinutesKey) private var vitaminMinutes = 9 * 60
    @AppStorage(Reminders.feedKey) private var remindFeed = false
    @AppStorage(Reminders.feedIntervalKey) private var feedInterval = Reminders.defaultFeedInterval
    @AppStorage(Reminders.feedFromEndKey) private var feedFromEnd = true
    @AppStorage(Meals.gapKey) private var mealGap = Meals.defaultGap
    @AppStorage(Reminders.appointmentKey) private var remindAppointments = true
    @AppStorage(Reminders.medKey) private var remindMeds = false
    @AppStorage(Reminders.medRepeatKey) private var medRepeat = Reminders.defaultMedRepeat

    var body: some View {
        NavigationStack {
            Form {
                Section("Bebek") {
                    TextField("Bebeğin adı", text: $babyName)
                    Toggle("Bebek doğdu", isOn: $born)
                    if born {
                        DateRow("Doğum tarihi", selection: $birthDate, in: ...Date(), displayedComponents: .date)
                    }
                    Picker("Cinsiyet", selection: $sex) {
                        Text("Seçilmedi").tag(BabySex?.none)
                        ForEach(BabySex.allCases) { Text($0.title).tag(BabySex?.some($0)) }
                    }
                }
                Section {
                    NavigationLink {
                        GiftsView()
                    } label: {
                        HStack {
                            Label("Takı defteri", systemImage: "gift.fill")
                            Spacer()
                            if !store.gifts.isEmpty {
                                Text("\(store.gifts.count)")
                                    .foregroundStyle(Theme.muted)
                            }
                        }
                    }
                }
                Section {
                    TextField("Adınız (ör. Anne, Baba)", text: $myName)
                } header: {
                    Text("Siz")
                } footer: {
                    Text("Bu ad, girdiğiniz kayıtların yanında görünür.")
                }
                familySection
                Section {
                    Picker("Beslenme aralığı", selection: $feedInterval) {
                        ForEach([120, 150, 180, 210, 240], id: \.self) { m in
                            Text(Fmt.duration(Double(m) * 60)).tag(m)
                        }
                    }
                    Picker("Aralığı say", selection: $feedFromEnd) {
                        Text("Bitişten").tag(true)
                        Text("Başlangıçtan").tag(false)
                    }
                    Picker("Aynı öğün sayılsın", selection: $mealGap) {
                        Text("Kapalı").tag(0)
                        ForEach([15, 30, 45, 60], id: \.self) { m in
                            Text("\(m) dk içinde").tag(m)
                        }
                    }
                    Toggle("Beslenme hatırlatması", isOn: $remindFeed)
                    Toggle("Randevu hatırlatmaları", isOn: $remindAppointments)
                    Toggle("Annenin ilaç hatırlatmaları", isOn: $remindMeds)
                    if remindMeds {
                        Picker("İşaretlenmezse tekrar", selection: $medRepeat) {
                            Text("Tekrar yok").tag(0)
                            ForEach([10, 15, 30, 60], id: \.self) { m in
                                Text("\(m) dk sonra").tag(m)
                            }
                        }
                    }
                    Toggle("Kontrol ve aşı hatırlatmaları", isOn: $remindSchedule)
                    Toggle("D vitamini hatırlatması", isOn: $remindVitamin)
                    if remindVitamin {
                        DateRow("Saat", selection: Binding(
                            get: { Calendar.current.date(bySettingHour: vitaminMinutes / 60, minute: vitaminMinutes % 60, second: 0, of: Date()) ?? Date() },
                            set: { d in
                                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                                vitaminMinutes = (c.hour ?? 9) * 60 + (c.minute ?? 0)
                            }), displayedComponents: .hourAndMinute)
                    }
                } header: {
                    Text("Hatırlatmalar")
                } footer: {
                    Text("Sıradaki beslenme, son beslenmenin bittiği (ya da başladığı) saate bu aralık eklenerek yaklaşık olarak hesaplanır. Doktorlar aralığı genellikle başlangıçtan başlangıca sayar. Bir beslenme öncekinin bitişinden seçilen süre içinde başladıysa (ör. ikinci meme ya da ardından biberon) aynı öğün sayılır. Randevular bir gün önce ve iki saat önce hatırlatılır. Annenin ilaç hatırlatmalarını yalnızca annenin telefonunda açın. Bebek acıktığını daha erken belli edebilir. Aralığı doktorunuzun ya da ebenizin önerisine göre seçin. Kontrol ve aşılar bir gün önce hatırlatılır. D vitamini, o gün \"verildi\" işaretlenmediyse seçtiğiniz saatte hatırlatılır. Kontrol, aşı ve D vitamini hatırlatmaları doğum tarihi girildikten sonra başlar. Hatırlatmalar her telefonda ayrı açılır.")
                }
                .onChange(of: remindSchedule) { _, on in remindersChanged(on) }
                .onChange(of: remindVitamin) { _, on in remindersChanged(on) }
                .onChange(of: remindFeed) { _, on in remindersChanged(on) }
                .onChange(of: feedInterval) { _, _ in Reminders.refresh(store) }
                .onChange(of: feedFromEnd) { _, _ in Reminders.refresh(store) }
                .onChange(of: mealGap) { _, _ in Reminders.refresh(store) }
                .onChange(of: remindAppointments) { _, on in remindersChanged(on) }
                .onChange(of: remindMeds) { _, on in remindersChanged(on) }
                .onChange(of: medRepeat) { _, _ in Reminders.refresh(store) }
                .onChange(of: vitaminMinutes) { _, _ in Reminders.refresh(store) }
                Section {
                    if let exportURL {
                        ShareLink(item: exportURL) {
                            Label("Dosyayı paylaş veya kaydet", systemImage: "square.and.arrow.up")
                        }
                    } else {
                        Button {
                            exportURL = store.exportCSV()
                        } label: {
                            Label("Kayıtları dışa aktar (Excel/CSV)", systemImage: "tablecells")
                        }
                        .disabled(store.entries.isEmpty)
                    }
                } header: {
                    Text("Veriler")
                } footer: {
                    Text("Dışa aktarılan dosya Excel ve Numbers ile açılır.")
                }
                restoreSection
                Section {
                    Button("Tüm kayıtları temizle", role: .destructive) {
                        clearText = ""
                        confirmClear = true
                    }
                        .disabled(!store.hasAnyRecords)
                    if cleared {
                        Text("Kayıtlar temizlendi. 30 gün içinde hemen yukarıdaki \"Silinen kayıtlar\" bölümünden geri yükleyebilirsiniz.")
                            .font(.footnote)
                            .foregroundStyle(Theme.muted)
                    }
                } header: {
                    Text("Temizle")
                } footer: {
                    Text("Bakım kayıtları, takı defteri, sorular, ölçümler, takvim ve D vitamini işaretleri silinir; eşinizin telefonundan da kalkar. Bebek adı, doğum tarihi, ayarlar ve aile paylaşımı olduğu gibi kalır.")
                }
                .alert("Bütün kayıtlar silinsin mi?", isPresented: $confirmClear) {
                    TextField("sil", text: $clearText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Hepsini sil", role: .destructive) {
                        let typed = clearText.trimmingCharacters(in: .whitespaces).lowercased(with: Locale(identifier: "tr_TR"))
                        guard typed == "sil" || typed == "sıl" else { return }
                        store.clearAllRecords()
                        cleared = true
                        restored = nil
                    }
                    Button("Vazgeç", role: .cancel) {}
                } message: {
                    Text("Ailedeki bütün telefonlardan silinir. Onaylamak için \"sil\" yazın.")
                }
                Section("Hakkında") {
                    LabeledContent("Sürüm", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                    Text("LittleBabbi bir kayıt aracıdır; tıbbi tavsiye vermez ve teşhis koymaz. Bebeğinizin beslenmesi, uykusu ya da sağlığıyla ilgili her soruda çocuk doktorunuza danışın.")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                }
            }
            .keyboardDismissable()
            .navigationTitle("Diğer")
            .confirmationDialog("Paylaşım durdurulsun mu? Eşiniz yeni kayıtları göremez.", isPresented: $confirmStop, titleVisibility: .visible) {
                Button("Paylaşımı durdur", role: .destructive) {
                    Task { await cloud.stopSharing() }
                }
                Button("Vazgeç", role: .cancel) {}
            }
            .confirmationDialog("Aileden ayrılmak istiyor musunuz? Bu telefondaki kayıtlar silinmez.", isPresented: $confirmLeave, titleVisibility: .visible) {
                Button("Ayrıl", role: .destructive) {
                    Task { await cloud.leave() }
                }
                Button("Vazgeç", role: .cancel) {}
            }
            .onAppear(perform: load)
            .onChange(of: babyName) { _, _ in commit() }
            .onChange(of: myName) { _, _ in commit() }
            .onChange(of: born) { _, _ in commit() }
            .onChange(of: birthDate) { _, _ in commit() }
            .onChange(of: sex) { _, _ in commit() }
        }
    }

    /// Son 30 günde "Tüm kayıtları temizle" kullanıldıysa "Veriler"in altında görünür.
    @ViewBuilder
    private var restoreSection: some View {
        let batches = store.clearedBatches
        if !batches.isEmpty || restored != nil {
            Section {
                if let restored {
                    Label("\(restored) kayıt geri yüklendi.", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Theme.burpInk)
                }
                ForEach(batches) { batch in
                    Button {
                        store.restore(batch)
                        restored = batch.count
                        cleared = false
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Label("\(batch.count) kaydı geri yükle", systemImage: "arrow.uturn.backward.circle.fill")
                                .font(.body.weight(.semibold))
                            Text("\(Fmt.dateTime(batch.date)) tarihinde temizlenmiş")
                                .font(.footnote)
                                .foregroundStyle(Theme.muted)
                        }
                    }
                }
            } header: {
                Text("Silinen kayıtlar")
            } footer: {
                Text("Geri yüklenen kayıtlar ailedeki diğer telefonlara da geri gelir. Sonradan girdikleriniz etkilenmez.")
            }
        }
    }

    @ViewBuilder
    private var familySection: some View {
        Section {
            switch cloud.state.role {
            case .none:
                Button {
                    Task { await cloud.startSharing() }
                } label: {
                    Label("Eşimle paylaş", systemImage: "person.2.fill")
                }
                .disabled(cloud.busy)
                TextField("Davet linkini buraya yapıştırın", text: $inviteLink)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                Button {
                    let link = inviteLink
                    Task {
                        await cloud.join(link: link)
                        if cloud.state.role == .participant { inviteLink = "" }
                    }
                } label: {
                    Label("Davet linkiyle katıl", systemImage: "link")
                }
                .disabled(cloud.busy || inviteLink.trimmingCharacters(in: .whitespaces).isEmpty)
            case .owner:
                LabeledContent("Durum", value: cloud.state.shareURL == nil ? "iCloud'a yedekleniyor" : "Paylaşım açık")
                if let link = cloud.state.shareURL, let url = URL(string: link) {
                    ShareLink(item: url, message: Text("LittleBabbi'de bebeğimizin kayıtlarını birlikte tutalım. Önce uygulamayı kur, sonra bu linke dokun.")) {
                        Label("Davet linkini gönder", systemImage: "square.and.arrow.up")
                    }
                    Button("Paylaşımı durdur", role: .destructive) { confirmStop = true }
                        .disabled(cloud.busy)
                } else {
                    Button {
                        Task { await cloud.startSharing() }
                    } label: {
                        Label("Davet linki oluştur", systemImage: "person.2.fill")
                    }
                    .disabled(cloud.busy)
                }
                syncRows
            case .participant:
                LabeledContent("Durum", value: "Aileye bağlı")
                syncRows
                Button("Aileden ayrıl", role: .destructive) { confirmLeave = true }
                    .disabled(cloud.busy)
            }
            if cloud.busy {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("iCloud ile konuşuluyor…")
                        .foregroundStyle(Theme.muted)
                }
            }
            if let message = cloud.message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(Theme.noteInk)
            }
        } header: {
            Text("Aile paylaşımı")
        } footer: {
            switch cloud.state.role {
            case .none:
                Text("Biriniz \"Eşimle paylaş\"a basıp linki gönderir; diğeri linke dokunur ya da buraya yapıştırır. İkinizin kayıtları birleşir.")
            case .owner:
                Text("Linki alan herkes kayıtları görebilir ve değiştirebilir; yalnızca ailenizle paylaşın. Devam eden emzirme sayacı paylaşılmaz, biten emzirme paylaşılır.")
            case .participant:
                Text("Kayıtlar eşinizin iCloud'undaki aile alanında tutulur ve iki telefonda da görünür.")
            }
        }
    }

    @ViewBuilder
    private var syncRows: some View {
        LabeledContent("Son eşitleme", value: cloud.state.lastSync.map { Fmt.day($0) + " " + Fmt.time($0) } ?? "Henüz yok")
        if !cloud.state.dirty.isEmpty {
            LabeledContent("Gönderilmeyi bekleyen", value: "\(cloud.state.dirty.count) kayıt")
        }
        Button {
            Task { await cloud.sync() }
        } label: {
            Label("Şimdi eşitle", systemImage: "arrow.triangle.2.circlepath")
        }
    }

    private func remindersChanged(_ on: Bool) {
        Task {
            if on { _ = await Reminders.requestPermission() }
            Reminders.refresh(store)
        }
    }

    private func load() {
        let p = store.profile
        babyName = p.babyName
        myName = p.myName
        born = p.birthDate != nil
        birthDate = p.birthDate ?? Date()
        sex = p.babySex
        exportURL = nil
        loaded = true
    }

    private func commit() {
        guard loaded else { return }
        var p = store.profile
        p.babyName = babyName.trimmingCharacters(in: .whitespaces)
        let name = myName.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { p.myName = name }
        p.birthDate = born ? birthDate : nil
        p.babySex = sex
        if p != store.profile { store.updateProfile(p) }
    }
}
