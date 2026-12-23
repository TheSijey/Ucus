import SwiftUI
import PDFKit
import PhotosUI
import UniformTypeIdentifiers

extension BriefingStore {
    /// OFP metnindeki MEL maddelerini o günün uçuşuna ekler. Eklenen yeni madde sayısını döndürür.
    @discardableResult
    func addMEL(fromOFP text: String, key: String, lenient: Bool = false) -> Int {
        let r = OFPMelParser.parse(text, lenient: lenient)
        guard !r.items.isEmpty else { return 0 }
        var added = 0
        update(key) { n in
            var list = n.melItems ?? []
            for item in r.items where !list.contains(where: { $0.code == item.code }) {
                list.append(item); added += 1
            }
            n.melItems = list
            if let reg = r.reg { n.melReg = reg }
        }
        return added
    }
}

// MARK: - Brifing kartı

struct MELCard: View {
    let key: String
    let state: FlightAttributes.ContentState
    @ObservedObject var briefing = BriefingStore.shared
    @ObservedObject var mel = MELStore.shared
    @State private var importingFile = false
    @State private var photo: PhotosPickerItem?
    @State private var pickingPhoto = false
    @State private var addingCode = false
    @State private var code = ""
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        let notes = briefing.notes(key)
        let items = notes.melItems ?? []
        let reg = notes.melReg ?? state.registration
        let book = mel.book(forType: state.aircraftType, reg: reg, preferred: notes.melBook)
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("MEL").font(.headline)
                    if !reg.isEmpty { Text(reg).font(.subheadline.monospaced()).foregroundStyle(Palette.secondary) }
                    Spacer()
                    if mel.books.count > 1, let book {
                        Menu {
                            ForEach(mel.books) { b in
                                Button { briefing.update(key) { $0.melBook = b.id } } label: {
                                    if b.id == book.id { Label(b.label, systemImage: "checkmark") } else { Text(b.label) }
                                }
                            }
                        } label: {
                            Label(book.label, systemImage: "book.closed").font(.caption.bold())
                        }
                    } else {
                        NavigationLink { MELManualView() } label: {
                            Text(book?.label ?? L("MEL yükle", "Load MEL")).font(.caption.bold())
                        }
                    }
                }
                if let ofpReg = notes.melReg, !state.registration.isEmpty, ofpReg != state.registration {
                    Label(L("OFP'deki tescil (\(ofpReg)) uçuşun tescilinden (\(state.registration)) farklı.", "OFP registration (\(ofpReg)) differs from the flight's (\(state.registration))."), systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(Palette.warn)
                }
                if mel.books.isEmpty {
                    Text(L("Ayarlar'dan MEL PDF'ini bir kez yükle; OFP'deki MEL maddeleri tescile göre burada açılır.", "Load your MEL PDF once; the MEL items from the OFP open here for this registration."))
                        .font(.subheadline).foregroundStyle(Palette.secondary)
                } else if items.isEmpty {
                    Text(L("OFP'nin MEL sayfasını ekle ya da madde numarasını yaz.", "Add the OFP's MEL page or type the item number."))
                        .font(.subheadline).foregroundStyle(Palette.secondary)
                }
                ForEach(items) { item in
                    MELMatchView(item: item, match: mel.match(item.code, reg: reg, bookID: book?.id))
                        .contextMenu {
                            Button(role: .destructive) { remove(item) } label: { Label(L("Kaldır", "Remove"), systemImage: "trash") }
                        }
                }
                if let message { Text(message).font(.caption).foregroundStyle(Palette.secondary) }
                HStack(spacing: 8) {
                    Menu {
                        Button { importingFile = true } label: { Label(L("PDF / dosyadan", "From PDF / file"), systemImage: "doc") }
                        Button { pickingPhoto = true } label: { Label(L("Ekran görüntüsünden", "From screenshot"), systemImage: "photo") }
                    } label: {
                        Label(busy ? L("Okunuyor…", "Reading…") : L("OFP MEL sayfası", "OFP MEL page"), systemImage: "doc.text.viewfinder")
                            .font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.bordered)
                    Button { code = ""; addingCode = true } label: {
                        Label(L("Madde", "Item"), systemImage: "plus").font(.subheadline.bold()).frame(minHeight: 40)
                    }
                    .buttonStyle(.bordered)
                }
                Text(L("Referans amaçlıdır; geçerli olan EFB'deki / uçaktaki MEL'dir.", "For reference only; the MEL on the EFB / aircraft governs."))
                    .font(.caption2).foregroundStyle(Palette.secondary)
            }
        }
        .fileImporter(isPresented: $importingFile, allowedContentTypes: [.pdf, .plainText, .text, .image]) { result in
            guard case .success(let url) = result else { return }
            Task { await importFile(url) }
        }
        // Menü içindeki PhotosPicker açılmıyordu; seçici menünün dışından açılır
        .photosPicker(isPresented: $pickingPhoto, selection: $photo, matching: .images)
        .onChange(of: photo) { _, item in
            guard let item else { return }
            Task {
                busy = true
                defer { busy = false; photo = nil }
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) {
                    apply(await OFPMelParser.recognize(img), fromImage: true)
                } else {
                    message = L("Görsel açılamadı.", "Couldn't open the image.")
                }
            }
        }
        .alert(L("MEL maddesi", "MEL item"), isPresented: $addingCode) {
            TextField("33-40-01B", text: $code).textInputAutocapitalization(.characters)
            Button(L("Ekle", "Add")) { addCode() }
            Button(L("Vazgeç", "Cancel"), role: .cancel) {}
        } message: {
            Text(L("Madde numarasını yaz (ör. 33-40-01B, 35-21-02-01, 22-01A).", "Type the item number (e.g. 33-40-01B, 35-21-02-01, 22-01A)."))
        }
    }

    private func importFile(_ url: URL) async {
        busy = true
        defer { busy = false }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        if let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image) {
            if let img = UIImage(contentsOfFile: url.path) { apply(await OFPMelParser.recognize(img), fromImage: true) }
        } else if let text = NotamParser.pdfText(url) {
            briefing.addOFPInfo(from: text, key: key)
            apply(text)
        }
    }

    private func apply(_ text: String, fromImage: Bool = false) {
        let before = (briefing.notes(key).melItems ?? []).count
        let added = briefing.addMEL(fromOFP: text, key: key, lenient: fromImage)
        message = added > 0 ? L("\(added) MEL maddesi eklendi.", "\(added) MEL item(s) added.")
            : (before > 0 && !OFPMelParser.parse(text, lenient: fromImage).items.isEmpty ? L("Maddeler zaten ekli.", "Items already added.")
               : L("Sayfada MEL maddesi bulunamadı.", "No MEL items found on the page."))
    }

    private func addCode() {
        let c = code.uppercased().replacingOccurrences(of: " ", with: "")
        guard c.range(of: #"^\d{2}(-\d{2}){1,3}[A-Z]?$"#, options: .regularExpression) != nil else {
            message = L("Numara 33-40-01B biçiminde olmalı.", "The number should look like 33-40-01B."); return
        }
        briefing.update(key) { n in
            var list = n.melItems ?? []
            if !list.contains(where: { $0.code == c }) { list.append(MELDefect(code: c)) }
            n.melItems = list
        }
        message = nil
    }

    private func remove(_ item: MELDefect) {
        briefing.update(key) { n in
            var list = n.melItems ?? []
            list.removeAll { $0.id == item.id }
            n.melItems = list.isEmpty ? nil : list
            if list.isEmpty { n.melReg = nil }
        }
    }
}

// MARK: - Tek madde

struct MELMatchView: View {
    let item: MELDefect
    let match: MELMatch
    @State private var showProc = true
    @State private var showPages = false
    @State private var needsReload = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(item.code).font(.headline.monospaced()).foregroundStyle(Palette.warn)
                Text(match.title.isEmpty ? item.ofpText : match.title).font(.subheadline.bold()).lineLimit(2)
                Spacer(minLength: 0)
            }
            if !match.found {
                Text(MELStore.shared.books.isEmpty ? item.ofpText : L("MEL kitabında bulunamadı. OFP: ", "Not found in the MEL book. OFP: ") + item.ofpText)
                    .font(.caption).foregroundStyle(Palette.secondary)
            }
            if match.found && !match.regVerified {
                Label(L("Bu tescil \"Applicable to\" listelerinde yok; tüm varyantlar gösteriliyor, kontrol et.", "This registration isn't in the \"Applicable to\" lists; all variants shown — check."), systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(Palette.warn)
            }
            ForEach(match.subs, id: \.self) { sub in
                VStack(alignment: .leading, spacing: 6) {
                    if match.subs.count > 1 || item.code.count == 8 {
                        Text("\(sub.code)  \(sub.title)").font(.subheadline.bold())
                    } else {
                        Text(sub.title).font(.subheadline)
                    }
                    HStack(spacing: 6) {
                        if !sub.interval.isEmpty { tag("Repair interval \(sub.interval)") }
                        if !sub.installed.isEmpty { tag("Inst \(sub.installed)") }
                        if !sub.required.isEmpty { tag("Req \(sub.required)") }
                        if sub.placard == "Yes" { tag("Placard") }
                        if sub.hasOps { tag("(o)", color: Palette.stand) }
                        if sub.hasMaint { tag("(m)", color: Palette.secondary) }
                    }
                    if !sub.text.isEmpty { Text(sub.text).font(.callout).fixedSize(horizontal: false, vertical: true) }
                    ForEach(sub.refs, id: \.self) { Text($0).font(.caption.italic()).foregroundStyle(Palette.secondary) }
                }
            }
            if !match.procedures.isEmpty {
                DisclosureGroup(isExpanded: $showProc) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(match.procedures) { p in
                            VStack(alignment: .leading, spacing: 4) {
                                Text(p.ident == "B-ALT" ? "ALTERNATE PROCEDURES" : "OpsProc \(p.number)  \(p.title)").font(.caption.bold()).foregroundStyle(Palette.stand)
                                Text(p.text).font(.callout).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(.top, 4)
                } label: {
                    Label(match.procedures.allSatisfy { $0.ident == "B-ALT" } ? "Alternate procedures" : "(o) Operational procedure", systemImage: "list.bullet.clipboard").font(.subheadline.bold())
                }
                .tint(Palette.stand)
            }
            HStack {
                if !match.revision.isEmpty || match.bookLabel != nil {
                    Text([match.bookLabel, match.revision.isEmpty ? nil : "Rev. \(match.revision)"].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption2).foregroundStyle(Palette.secondary)
                }
                Spacer()
                if match.found {
                    Label(L("Sayfayı aç", "Open page"), systemImage: "doc.richtext").font(.caption2.bold()).foregroundStyle(Palette.stand)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.card2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture {
            guard match.found else { return }
            if MELStore.shared.hasPages(match.bookID), !pages.isEmpty { showPages = true } else { needsReload = true }
        }
        .sheet(isPresented: $showPages) { MELPagesSheet(code: item.code, url: MELStore.pdfURL(match.bookID ?? ""), pages: pages) }
        .alert(L("MEL'i yeniden yükle", "Reload the MEL"), isPresented: $needsReload) {
            Button(L("Tamam", "OK"), role: .cancel) {}
        } message: {
            Text(L("Sayfaları açabilmek için bu MEL PDF'ini bir kez yeniden yükle (Ayarlar → MEL). Önceki sürüm PDF'in kopyasını saklamıyordu.",
                   "To open pages, load this MEL PDF once more (Settings → MEL). The previous version didn't keep a copy."))
        }
    }

    /// Açılacak sayfalar: madde sayfası ve varsa OpsProc sayfaları.
    private var pages: [MELPage] {
        var out: [MELPage] = []
        if let p = match.itemPage { out.append(MELPage(label: "MEL item", page: p)) }
        for proc in match.procedures {
            if let p = proc.page, !out.contains(where: { $0.page == p }) { out.append(MELPage(label: proc.ident == "B-ALT" ? "Alternate proc." : "OpsProc \(proc.number)", page: p)) }
        }
        return out
    }

    private func tag(_ s: String, color: Color = .white) -> some View {
        Text(s).font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 3)
            .background(color.opacity(0.15), in: Capsule()).foregroundStyle(color)
    }
}

// MARK: - MEL kitapları (Ayarlar)

struct MELManualView: View {
    @ObservedObject var mel = MELStore.shared
    @State private var importing = false
    @State private var error: String?
    @State private var info: String?

    var body: some View {
        List {
            Section {
                ForEach(mel.books) { b in
                    NavigationLink { MELBookView(bookID: b.id) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(b.label).font(.headline)
                            Text("\(b.itemCount) " + L("madde", "items") + (mel.latestRevision(b).map { " · Rev. \($0)" } ?? "") + " · " + b.fileName)
                                .font(.caption).foregroundStyle(Palette.secondary).lineLimit(1)
                        }
                    }
                }
                Button {
                    importing = true
                } label: {
                    if mel.importing {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(L("Okunuyor… büyük dosyada birkaç dakika sürebilir", "Reading… may take a few minutes for a large file"))
                            ProgressView(value: mel.progress)
                        }
                    } else {
                        Label(L("MEL PDF'i ekle", "Add MEL PDF"), systemImage: "square.and.arrow.down")
                    }
                }
                .disabled(mel.importing)
            } header: {
                Text(L("Kitaplar", "Books"))
            } footer: {
                Text(L("Her filo için bir kitap: Airbus ve Boeing (737 MAX, 737-800/-900ER) düzenleri okunur. Aynı uçağın yeni revizyonu eskisinin yerine geçer. Uçuşta uçak tipine göre doğru kitap seçilir; brifing kartından değiştirebilirsin. MEL'ler sadece bu telefonda saklanır; metin çevrilmez. Referans amaçlıdır; geçerli olan EFB'deki / uçaktaki MEL'dir.",
                       "One book per fleet: Airbus and Boeing (737 MAX, 737-800/-900ER) layouts are read. A new revision of the same aircraft replaces the old one. The right book is chosen by aircraft type; you can change it on the briefing card. MELs are stored only on this phone; text isn't translated. For reference only; the MEL on the EFB / aircraft governs."))
            }
            if let info { Section { Text(info) } }
            if let error { Section { Text(error).foregroundStyle(Palette.warn) } }
        }
        .navigationTitle("MEL")
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf]) { result in
            guard case .success(let url) = result else { return }
            Task { await load(url) }
        }
    }

    private func load(_ url: URL) async {
        error = nil; info = nil
        do {
            let b = try await mel.importPDF(url)
            info = L("\(b.label) yüklendi: \(b.itemCount) madde.", "\(b.label) loaded: \(b.itemCount) items.")
        } catch { self.error = error.localizedDescription }
    }
}

/// Tek kitap: bilgiler, arama (okunan maddeleri kontrol etmek için), silme.
struct MELBookView: View {
    let bookID: String
    @ObservedObject var mel = MELStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var confirmDelete = false

    var body: some View {
        List {
            if let b = mel.book(bookID) {
                Section {
                    LabeledContent(L("Uçak", "Aircraft"), value: b.label)
                    LabeledContent(L("Dosya", "File"), value: b.fileName)
                    LabeledContent(L("Madde", "Items"), value: "\(b.itemCount)")
                    LabeledContent(L("Prosedür", "Procedures"), value: "\(b.opsCount)")
                    if let r = mel.latestRevision(b) { LabeledContent(L("En yeni revizyon", "Latest revision"), value: r) }
                    LabeledContent(L("Yüklendi", "Loaded"), value: b.importedAt.formatted(.dateTime.day().month().year()))
                    Button(role: .destructive) { confirmDelete = true } label: { Label(L("Bu MEL'i sil", "Delete this MEL"), systemImage: "trash") }
                }
                Section(L("Kontrol et", "Check")) {
                    ForEach(mel.search(query, bookID: bookID)) { e in
                        let code = e.subItems.count == 1 ? e.subItems[0].code : e.number
                        NavigationLink {
                            ScrollView {
                                MELMatchView(item: MELDefect(code: code), match: mel.match(code, reg: e.applicable.first, bookID: bookID)).padding()
                                if !e.appliesToAll {
                                    Text("Applicable to: " + e.applicable.joined(separator: ", ")).font(.caption).foregroundStyle(Palette.secondary).padding(.horizontal)
                                }
                            }
                            .background(Palette.bg)
                            .navigationTitle(code)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(code)  \(e.subItems.count == 1 && !e.subItems[0].title.isEmpty ? e.subItems[0].title : e.title)").font(.subheadline)
                                Text(e.appliesToAll ? "ALL" : e.applicable.joined(separator: ", ")).font(.caption2).foregroundStyle(Palette.secondary).lineLimit(1)
                            }
                        }
                    }
                }
            }
        }
        .searchable(text: $query, prompt: L("Numara ya da başlık", "Number or title"))
        .navigationTitle(mel.book(bookID)?.label ?? "MEL")
        .alert(L("MEL silinsin mi?", "Delete the MEL?"), isPresented: $confirmDelete) {
            Button(L("Sil", "Delete"), role: .destructive) { mel.delete(bookID); dismiss() }
            Button(L("Vazgeç", "Cancel"), role: .cancel) {}
        }
    }
}

// MARK: - PDF sayfaları

struct MELPage: Hashable { var label: String; var page: Int }

struct MELPagesSheet: View {
    @Environment(\.dismiss) private var dismiss
    let code: String
    let url: URL
    let pages: [MELPage]
    @State private var selected = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if pages.count > 1 {
                    Picker("", selection: $selected) {
                        ForEach(pages.indices, id: \.self) { Text(pages[$0].label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .padding(12)
                }
                PDFPageView(url: url, page: pages.isEmpty ? 0 : pages[selected].page)
            }
            .navigationTitle(code)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L("Kapat", "Close")) { dismiss() } } }
        }
    }
}

/// PDF'i verilen sayfadan açar; kaydırarak sonraki sayfalara geçilebilir.
struct PDFPageView: UIViewRepresentable {
    let url: URL
    let page: Int

    func makeUIView(context: Context) -> PDFView {
        let v = PDFView()
        v.autoScales = true
        v.displayMode = .singlePageContinuous
        v.displayDirection = .vertical
        v.backgroundColor = .black
        v.document = PDFDocument(url: url)
        return v
    }

    func updateUIView(_ v: PDFView, context: Context) {
        guard let doc = v.document, let p = doc.page(at: min(page, doc.pageCount - 1)) else { return }
        if context.coordinator.page != page {
            context.coordinator.page = page
            DispatchQueue.main.async { v.go(to: p) }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var page: Int? }
}
