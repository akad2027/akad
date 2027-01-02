// Talk & Translate · v0.17
// Kamera ve belge: yazı yazın, fotoğraf çekin/seçin (menü, tabela, ekran) ya da PDF açın; iPhone'un
// yerleşik yazı tanıması (Vision) ve çeviri motoruyla, ücretsiz ve internetsiz çevrilir.
import SwiftUI
import PhotosUI
import Vision
import PDFKit
import NaturalLanguage
import UniformTypeIdentifiers

struct TextBlock: Identifiable, Equatable {
    let id = UUID()
    let original: String
    var translated: String?
    /// Bu paragrafın algılanan dili
    var from: AppLanguage?
}

enum TextExtractor {
    /// Fotoğraftaki yazıyı paragraflar hâlinde çıkarır.
    static func recognize(_ image: UIImage) async -> [String] {
        guard let cg = image.cgImage else { return [] }
        let cgOrientation = TextExtractor.orientation(image.imageOrientation)
        return await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = true
            let handler = VNImageRequestHandler(cgImage: cg, orientation: cgOrientation)
            try? handler.perform([request])
            let observations = (request.results ?? []).sorted { $0.boundingBox.maxY > $1.boundingBox.maxY }
            // Dikey boşluğa göre paragraflara ayır
            var paragraphs: [String] = []
            var currentLines: [String] = []
            var lastBox: CGRect?
            for obs in observations {
                guard let text = obs.topCandidates(1).first?.string, !text.isEmpty else { continue }
                let box = obs.boundingBox
                if let last = lastBox, last.minY - box.maxY > box.height * 0.9 {
                    paragraphs.append(currentLines.joined(separator: " "))
                    currentLines = []
                }
                currentLines.append(text)
                lastBox = box
            }
            if !currentLines.isEmpty { paragraphs.append(currentLines.joined(separator: " ")) }
            return paragraphs
        }.value
    }

    /// PDF'teki yazıyı çıkarır; yazısı olmayan (taranmış) sayfalarda yazı tanıma kullanır.
    static func pdf(_ url: URL) async -> [String] {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let document = PDFDocument(url: url) else { return [] }
        var paragraphs: [String] = []
        let pages = min(document.pageCount, 30)
        for index in 0..<pages {
            guard let page = document.page(at: index) else { continue }
            let text = page.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !text.isEmpty {
                paragraphs += split(text)
            } else if index < 10 {
                let bounds = page.bounds(for: .mediaBox)
                let scale = 1800 / max(bounds.width, bounds.height)
                let image = page.thumbnail(of: CGSize(width: bounds.width * scale, height: bounds.height * scale), for: .mediaBox)
                paragraphs += await recognize(image)
            }
        }
        return paragraphs
    }

    static func plainText(_ url: URL) -> [String] {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return split(text)
    }

    /// Metni paragraflara böler; satır sonu cümle bitmiyorsa satırları birleştirir.
    static func split(_ text: String) -> [String] {
        var paragraphs: [String] = []
        var current = ""
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                if !current.isEmpty { paragraphs.append(current); current = "" }
                continue
            }
            if current.isEmpty {
                current = line
            } else if let last = current.last, ".!?:;".contains(last) {
                paragraphs.append(current)
                current = line
            } else {
                current += " " + line
            }
        }
        if !current.isEmpty { paragraphs.append(current) }
        // Çok uzun paragrafları cümlelere göre parçala
        return paragraphs.flatMap { p -> [String] in
            guard p.count > 1200 else { return [p] }
            var parts: [String] = []
            var chunk = ""
            p.enumerateSubstrings(in: p.startIndex..., options: .bySentences) { s, _, _, _ in
                guard let s else { return }
                if chunk.count + s.count > 1000 { parts.append(chunk); chunk = "" }
                chunk += s
            }
            if !chunk.isEmpty { parts.append(chunk) }
            return parts
        }
    }

    /// Uygulamadaki diller arasından metnin dilini bulur.
    static func detect(_ text: String) -> AppLanguage? {
        let recognizer = NLLanguageRecognizer()
        recognizer.languageConstraints = AppLanguage.all.map { NLLanguage(rawValue: $0.id) }
        recognizer.processString(String(text.prefix(2000)))
        guard let lang = recognizer.dominantLanguage else { return nil }
        return AppLanguage.all.first { $0.id == lang.rawValue }
    }

    private static func orientation(_ o: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch o {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }
}

/// iPhone kamerasıyla fotoğraf çekme
struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onImage(image) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

struct TextTranslateView: View {
    let mine: AppLanguage
    let other: AppLanguage

    enum Mode: String, CaseIterable, Identifiable {
        case text = "Yazı", photo = "Fotoğraf", document = "Belge"
        var id: String { rawValue }
    }

    @StateObject private var translator = Translator()
    @StateObject private var speaker = Speaker()

    @State private var mode: Mode = .photo
    @State private var typed = ""
    @State private var image: UIImage?
    @State private var photoItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var showImporter = false
    @State private var blocks: [TextBlock] = []
    /// nil: her paragrafın dili ayrı ayrı otomatik algılanır
    @State private var source: AppLanguage?
    @State private var targetID: String?
    @State private var working = false
    @State private var progress = ""
    @State private var notice: String?
    @State private var copied = false
    @FocusState private var editorFocused: Bool

    /// Çeviri hedefi: varsayılan olarak sizin diliniz (Türkçe); üstten değiştirilebilir
    private var target: AppLanguage { AppLanguage.find(targetID ?? mine.id) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Kaynak", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                if let notice {
                    Text(notice)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.danger)
                }

                if working {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(progress.isEmpty ? "Hazırlanıyor…" : progress)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(Theme.body)
                    }
                }

                // Sonuç, girişin (fotoğrafın) üstünde görünür
                if !blocks.isEmpty { results }

                switch mode {
                case .text: textInput
                case .photo: photoInput
                case .document: documentInput
                }

            }
            .padding(20)
        }
        .background(Theme.skyGround.ignoresSafeArea())
        .navigationTitle("Kamera ve belge")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .translationTask(translator.config) { session in
            await translator.run(session)
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let picked = UIImage(data: data) {
                    image = picked
                    await process(await TextExtractor.recognize(picked))
                }
                photoItem = nil
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { picked in
                image = picked
                Task {
                    try? await Task.sleep(for: .milliseconds(700))   // kamera ekranı kapansın
                    await process(await TextExtractor.recognize(picked))
                }
            }
            .ignoresSafeArea()
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.pdf, .plainText]) { result in
            guard case .success(let url) = result else { return }
            Task {
                working = true
                progress = "Belge okunuyor…"
                let paragraphs = url.pathExtension.lowercased() == "pdf"
                    ? await TextExtractor.pdf(url) : TextExtractor.plainText(url)
                await process(paragraphs)
            }
        }
        .onDisappear {
            speaker.stop()
            translator.cancelAll()
        }
    }

    // MARK: - Girişler

    private var textInput: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextEditor(text: $typed)
                .focused($editorFocused)
                .frame(minHeight: 140)
                .padding(8)
                .scrollContentBackground(.hidden)
                .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.line))
                .overlay(alignment: .topLeading) {
                    if typed.isEmpty {
                        Text("Çevrilecek metni yazın ya da yapıştırın")
                            .foregroundStyle(Theme.muted)
                            .padding(16)
                            .allowsHitTesting(false)
                    }
                }
            HStack {
                Button {
                    if let text = UIPasteboard.general.string { typed = text }
                } label: {
                    Label("Yapıştır", systemImage: "doc.on.clipboard")
                }
                .buttonStyle(.bordered)
                Spacer()
                Button {
                    editorFocused = false
                    Task { await process(TextExtractor.split(typed)) }
                } label: {
                    Label("Çevir", systemImage: "character.bubble")
                        .font(.system(size: 16, weight: .bold))
                        .padding(.horizontal, 8)
                }
                .buttonStyle(.borderedProminent)
                .disabled(typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || working)
            }
            .tint(Theme.accent)
        }
    }

    private var photoInput: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Menü, tabela, etiket, belge ya da ekran fotoğrafındaki yazılar çevrilir.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.body)
            HStack(spacing: 12) {
                Button {
                    showCamera = true
                } label: {
                    Label("Fotoğraf çek", systemImage: "camera.fill")
                        .font(.system(size: 15, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                PhotosPicker(selection: $photoItem, matching: .images) {
                    Label("Galeriden", systemImage: "photo.on.rectangle")
                        .font(.system(size: 15, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.bordered)
            }
            .tint(Theme.accent)
            .disabled(working)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var documentInput: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("PDF ya da metin (.txt) dosyası seçin. Taranmış PDF'lerde ilk 10 sayfadaki yazılar tanınır; en fazla 30 sayfa çevrilir.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.body)
            Button {
                showImporter = true
            } label: {
                Label("Dosya seç", systemImage: "doc.fill")
                    .font(.system(size: 15, weight: .bold))
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
            .disabled(working)
            Text("Word dosyalarını önce PDF olarak kaydedip açabilirsiniz.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.muted)
        }
    }

    // MARK: - Sonuç

    private var results: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Menu {
                    Button {
                        source = nil
                        Task { await translateAll() }
                    } label: {
                        Label("Otomatik algıla", systemImage: source == nil ? "checkmark" : "sparkles")
                    }
                    Divider()
                    ForEach(AppLanguage.all) { lang in
                        Button("\(lang.flag)  \(lang.name)") {
                            source = lang
                            Task { await translateAll() }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(source.map { "\($0.flag) \($0.name)" } ?? "🌐 Otomatik")
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
                    }
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Capsule().fill(Theme.accentSoft))
                }
                .disabled(working)
                Image(systemName: "arrow.right").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.muted)
                Menu {
                    ForEach(AppLanguage.all) { lang in
                        Button("\(lang.flag)  \(lang.name)") {
                            targetID = lang.id
                            Task { await translateAll() }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("\(target.flag) \(target.name)")
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
                    }
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Capsule().fill(Theme.card))
                    .overlay(Capsule().stroke(Theme.line))
                }
                .disabled(working)
                Spacer()
            }

            ForEach(blocks) { block in
                VStack(alignment: .leading, spacing: 6) {
                    Text(block.original)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.muted)
                    if let t = block.translated, !t.isEmpty {
                        Text(t)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                        if let from = block.from, from.id != target.id {
                            CheckWarnings(original: block.original, translated: t, from: from, to: target)
                        }
                    } else if working {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("Çeviri yapılamadı")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.danger)
                    }
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.line))
            }

            if !working {
                HStack(spacing: 10) {
                    Button {
                        UIPasteboard.general.string = allTranslated
                        copied = true
                        Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
                    } label: {
                        Label(copied ? "Kopyalandı" : "Kopyala", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    ShareLink(item: allTranslated) {
                        Label("Paylaş", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                    Button {
                        speaker.enabled = true
                        speaker.speak(allTranslated, languageCode: target.locale)
                    } label: {
                        Image(systemName: "speaker.wave.2.fill").frame(width: 44, height: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Sesli oku")
                }
                .font(.system(size: 14, weight: .semibold))
                .tint(Theme.accent)
            }
        }
    }

    private var allTranslated: String {
        blocks.compactMap(\.translated).joined(separator: "\n\n")
    }

    // MARK: - Akış

    private func process(_ paragraphs: [String]) async {
        notice = nil
        working = true
        var total = 0
        var kept: [String] = []
        for p in paragraphs.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }) where !p.isEmpty {
            guard total + p.count <= 20_000 else { break }
            kept.append(p)
            total += p.count
        }
        guard !kept.isEmpty else {
            working = false
            blocks = []
            notice = "Yazı bulunamadı. Daha net, yakından ve düz bir fotoğraf deneyin."
            return
        }
        if total >= 20_000 { notice = "Metin uzun olduğu için ilk bölümü çevrildi." }
        blocks = kept.map { TextBlock(original: $0, translated: nil) }
        source = nil   // her paragrafın dili ayrı algılanır
        await translateAll()
    }

    private func translateAll() async {
        translator.cancelAll()
        for i in blocks.indices { blocks[i].translated = nil }
        working = true
        let to = target
        var failed = false
        for i in blocks.indices {
            progress = blocks.count > 1 ? "Çevriliyor… \(i + 1)/\(blocks.count)" : "Çevriliyor…"
            let original = blocks[i].original
            let from = source ?? TextExtractor.detect(original) ?? (to.id == other.id ? mine : other)
            blocks[i].from = from
            if from.id == to.id {
                // Zaten hedef dilde (ör. ekrandaki Türkçe düğme yazıları): olduğu gibi bırak
                blocks[i].translated = original
                continue
            }
            var result = await translator.translate(original, from: from, to: to)
            if result == nil {
                // Dil tahmini yanlış olabilir: kaynak dili iPhone'un çeviri motoru algılasın
                result = await translator.translateDetectingSource(original, to: to)
            }
            guard i < blocks.count else { break }
            if let result {
                blocks[i].translated = result
            } else {
                failed = true
                break
            }
        }
        if failed {
            notice = "Çeviri yapılamadı. Üstten metnin dilini seçip tekrar deneyin."
                + (translator.lastError.map { "\n(\($0))" } ?? "")
        }
        working = false
        progress = ""
    }
}

#Preview {
    NavigationStack {
        TextTranslateView(mine: AppLanguage.find("tr"), other: AppLanguage.find("en"))
    }
}
