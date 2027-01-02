// Talk & Translate · v0.19
// Sesli mesaj: WhatsApp'tan paylaşılan (ya da dosyadan seçilen) sesli mesajı yazıya döker, çevirir;
// cevabınızı karşı tarafın diline çevirip sesli mesaj dosyası olarak gönderilmeye hazırlar.
import SwiftUI
import Translation
import UniformTypeIdentifiers
import NaturalLanguage

struct VoiceMessageView: View {
    let mine: AppLanguage
    let initialURL: URL?

    enum Stage: Equatable { case empty, preparing, transcribing, translating, done, failed(String) }
    enum Tab { case translation, original }

    @StateObject private var player = AudioPlayerModel()
    @StateObject private var recognizer = SpeechRecognizer()
    @StateObject private var speaker = Speaker()
    @State private var transcriber = FileTranscriber()
    @State private var voiceMaker = VoiceFileMaker()

    @AppStorage("otherLang") private var otherID = "en"
    @State private var sourceID = "en"
    /// true: mesajın dili otomatik algılanır
    @State private var autoDetect = true
    @State private var detected = false
    @State private var sendingTranslation = false
    @State private var translationFile: URL?
    @State private var historyID = UUID()
    @State private var audioURL: URL?
    @State private var receivedAt = Date()
    @State private var stage: Stage = .empty
    @State private var tab: Tab = .translation
    @State private var original = ""
    @State private var translated = ""
    @State private var copied = false
    @State private var showImporter = false
    @State private var permissionDenied = false

    // Cevap
    @State private var replying = false
    @State private var replyOriginal = ""
    @State private var replyTranslated = ""
    @State private var replyFile: URL?
    @State private var replyBusy = false
    @State private var replyNotice: String?

    @State private var configIn: TranslationSession.Configuration?
    @State private var configOut: TranslationSession.Configuration?

    private var source: AppLanguage { AppLanguage.find(sourceID) }
    private var otherLang: AppLanguage {
        let o = AppLanguage.find(otherID)
        return o.id == mine.id ? AppLanguage.find(mine.id == "en" ? "tr" : "en") : o
    }
    /// Mesaj sizin dilinizdeyse karşı tarafın diline, değilse sizin dilinize çevrilir.
    private var target: AppLanguage { source.id == mine.id ? otherLang : mine }
    private var isOwnMessage: Bool { source.id == mine.id }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if audioURL == nil && stage != .preparing {
                    emptyState
                } else {
                    messageCard
                    resultCard
                    if stage == .done { isOwnMessage ? AnyView(sendTranslationCard) : AnyView(replyCard) }
                }
            }
            .padding(20)
        }
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle("Sesli mesaj")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            if audioURL != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showImporter = true } label: { Image(systemName: "folder") }
                        .accessibilityLabel("Başka dosya seç")
                }
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: Self.audioTypes) { result in
            if case .success(let url) = result { Task { await open(url) } }
        }
        .translationTask(configIn) { session in
            await translateIncoming(using: session)
        }
        .translationTask(configOut) { session in
            await translateReply(using: session)
        }
        .task {
            sourceID = otherLang.id
            permissionDenied = !(await SpeechRecognizer.requestPermissions())
            if let initialURL { await open(initialURL) }
        }
        .onDisappear {
            player.stop()
            speaker.stop()
            recognizer.stop()
            transcriber.cancel()
        }
        .alert("İzin gerekiyor", isPresented: $permissionDenied) {
            Button("Ayarları aç") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("Kapat", role: .cancel) { }
        } message: {
            Text("Sesli mesajları yazıya dökebilmek için Ayarlar'dan mikrofon ve konuşma tanıma iznini açın.")
        }
    }

    static let audioTypes: [UTType] = {
        var types: [UTType] = [.audio, .mpeg4Audio, .mp3, .wav]
        if let opus = UTType(filenameExtension: "opus") { types.append(opus) }
        if let ogg = UTType(filenameExtension: "ogg") { types.append(ogg) }
        return types
    }()

    // MARK: - Boş durum

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 18) {
            RoundedRectangle(cornerRadius: 16)
                .fill(Theme.greenSoft)
                .frame(width: 56, height: 56)
                .overlay(Image(systemName: "waveform").font(.system(size: 24, weight: .semibold)).foregroundStyle(Theme.green))
            Text("Sesli mesajı çevirin")
                .font(.system(size: 22, weight: .heavy))
                .foregroundStyle(Theme.ink)
            VStack(alignment: .leading, spacing: 12) {
                step(1, "WhatsApp'ta sesli mesaja basılı tutun, **İlet**'e dokunun.")
                step(2, "Sağ alttaki **paylaş** simgesine dokunun.")
                step(3, "Listeden **Talk Translate**'i seçin. Mesaj burada açılır, yazıya dökülür ve çevrilir.")
            }
            if let message = failureMessage {
                Text(message)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.danger)
            }
            Button {
                showImporter = true
            } label: {
                Label("Dosyalardan seç", systemImage: "folder")
                    .font(.system(size: 16, weight: .bold))
                    .frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(.borderedProminent)
            .tint(Theme.accent)
            Text("WhatsApp'ta mesajı **Dosyalara Kaydet** ile kaydedip buradan da açabilirsiniz.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 22).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(Theme.line))
    }

    private func step(_ n: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Theme.accent)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Theme.accentSoft))
            Text(text)
                .font(.system(size: 15))
                .foregroundStyle(Theme.body)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var failureMessage: String? {
        if case .failed(let m) = stage { return m }
        return nil
    }

    // MARK: - Mesaj kartı

    private var messageCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(Circle().fill(Theme.green))
                }
                .accessibilityLabel(player.isPlaying ? "Duraklat" : "Oynat")
                .disabled(audioURL == nil)

                VStack(alignment: .leading, spacing: 6) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color(hex: 0xCBD5E1))
                            Capsule().fill(Theme.green)
                                .frame(width: max(6, geo.size.width * player.progress))
                        }
                    }
                    .frame(height: 6)
                    Text("Paylaşıldı · \(receivedAt.formatted(date: .omitted, time: .shortened))")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.muted)
                }
                Text(player.duration.clock)
                    .font(.system(size: 14, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Theme.body)
            }

            HStack(spacing: 8) {
                Menu {
                    Button {
                        changeSource(nil)
                    } label: {
                        Label("Otomatik algıla", systemImage: autoDetect ? "checkmark" : "sparkles")
                    }
                    Divider()
                    ForEach(AppLanguage.all) { lang in
                        Button("\(lang.flag)  \(lang.name)") { changeSource(lang.id) }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("Mesajın dili: \(source.flag) \(source.name)\(detected ? " (algılandı)" : "")")
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
                    }
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.accent)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Capsule().fill(Theme.accentSoft))
                }
                .disabled(isBusy)
                Image(systemName: "arrow.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Theme.muted)
                Text("\(target.flag) \(target.name)")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Capsule().fill(Theme.ground))
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.line))
    }

    private var isBusy: Bool {
        stage == .preparing || stage == .transcribing || stage == .translating
    }

    // MARK: - Sonuç

    @ViewBuilder
    private var resultCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch stage {
            case .preparing, .transcribing, .translating, .empty:
                HStack(spacing: 10) {
                    ProgressView()
                    Text(stage == .translating ? "Çevriliyor…" : (stage == .transcribing ? "Yazıya dökülüyor…" : "Mesaj hazırlanıyor…"))
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.body)
                }
                .frame(maxWidth: .infinity, minHeight: 80)
            case .failed(let message):
                VStack(alignment: .leading, spacing: 10) {
                    Text(message)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.danger)
                    Button("Tekrar dene") { Task { await process() } }
                        .font(.system(size: 14, weight: .bold))
                }
            case .done:
                Picker("Görünüm", selection: $tab) {
                    Text("Çeviri").tag(Tab.translation)
                    Text("Orijinal").tag(Tab.original)
                }
                .pickerStyle(.segmented)

                Text(tab == .translation ? translated : original)
                    .font(.system(size: 17))
                    .foregroundStyle(Theme.ink)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    Button {
                        UIPasteboard.general.string = tab == .translation ? translated : original
                        copied = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.5))
                            copied = false
                        }
                    } label: {
                        Label(copied ? "Kopyalandı" : "Kopyala", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        speaker.enabled = true
                        speaker.speak(translated, languageCode: target.locale)
                    } label: {
                        Label("\(target.name) dinle", systemImage: "speaker.wave.2.fill")
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.bordered)
                }
                .font(.system(size: 14, weight: .semibold))
                .tint(Theme.accent)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.line))
    }

    // MARK: - Kendi mesajınızı çevirip gönderme

    private var sendTranslationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(target.name) sesli mesaj olarak gönderin")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Theme.ink)
            Text("Mesajınızın \(target.name) çevirisi ses dosyası olarak hazırlanır; WhatsApp'ta karşı tarafa gönderebilirsiniz.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
            if let replyNotice {
                Text(replyNotice)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.danger)
            }
            HStack(spacing: 12) {
                if let translationFile {
                    ShareLink(item: translationFile) {
                        Label("Sesli gönder", systemImage: "paperplane.fill")
                            .font(.system(size: 15, weight: .bold))
                            .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                } else {
                    Button {
                        Task { await makeTranslationVoice() }
                    } label: {
                        HStack(spacing: 8) {
                            if sendingTranslation { ProgressView().tint(.white) }
                            Text(sendingTranslation ? "Hazırlanıyor…" : "Çeviriyi sesli hazırla")
                        }
                        .font(.system(size: 15, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 48)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    .disabled(sendingTranslation)
                }
                ShareLink(item: translated) {
                    Image(systemName: "text.bubble")
                        .font(.system(size: 16, weight: .semibold))
                        .frame(width: 48, height: 48)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Yazılı gönder")
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.line))
    }

    private func makeTranslationVoice() async {
        replyNotice = nil
        sendingTranslation = true
        do {
            translationFile = try await voiceMaker.make(text: translated, localeID: target.locale,
                                                        fileName: "Mesaj-\(target.id)-\(Int(Date().timeIntervalSince1970))")
        } catch {
            replyNotice = (error as? LocalizedError)?.errorDescription ?? "Ses dosyası oluşturulamadı."
        }
        sendingTranslation = false
    }

    // MARK: - Cevap

    private var replyCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("\(mine.name) cevap verin, \(source.name) gönderin")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(Theme.ink)
            Text("Cevabınız \(source.name) diline çevrilir ve sesli mesaj olarak gönderilmeye hazırlanır.")
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)

            if replying {
                Text(recognizer.transcript.isEmpty ? mine.listening : recognizer.transcript)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.ink)
            } else if !replyTranslated.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(replyOriginal).font(.system(size: 14)).foregroundStyle(Theme.muted)
                    Text(replyTranslated).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                        .textSelection(.enabled)
                }
            }

            if let replyNotice {
                Text(replyNotice)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.danger)
            }

            HStack(spacing: 12) {
                Button { tapReplyMic() } label: {
                    Image(systemName: replying ? "stop.fill" : "mic.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 60, height: 60)
                        .background(Circle().fill(replying ? Theme.live : Theme.accent))
                }
                .disabled(replyBusy)
                .accessibilityLabel(replying ? "Kaydı bitir" : "Cevabı söyle")

                if replyBusy {
                    ProgressView()
                    Text("Hazırlanıyor…").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.body)
                } else if let replyFile {
                    ShareLink(item: replyFile) {
                        Label("Sesli gönder", systemImage: "paperplane.fill")
                            .font(.system(size: 14, weight: .bold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.accent)
                    ShareLink(item: replyTranslated) {
                        Image(systemName: "text.bubble")
                            .font(.system(size: 16, weight: .semibold))
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Yazılı gönder")
                } else if !replying {
                    Text("Mikrofona dokunun, \(mine.name) konuşun, bitince tekrar dokunun.")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.muted)
                }
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.line))
    }

    // MARK: - Akış

    private func open(_ url: URL) async {
        player.stop()
        speaker.stop()
        resetReply()
        original = ""
        translated = ""
        tab = .translation
        autoDetect = true
        detected = false
        translationFile = nil
        historyID = UUID()
        sourceID = otherLang.id
        stage = .preparing
        do {
            let prepared = try await AudioImporter.prepare(url)
            audioURL = prepared
            receivedAt = Date()
            player.load(prepared)
            await process()
        } catch {
            audioURL = nil
            stage = .failed((error as? LocalizedError)?.errorDescription ?? "Bu ses dosyası açılamadı.")
        }
    }

    private func process() async {
        guard let audioURL else { return }
        stage = .transcribing
        translationFile = nil
        do {
            if autoDetect {
                let (lang, text) = try await detectAndTranscribe(audioURL)
                sourceID = lang.id
                original = text
                detected = true
            } else {
                original = try await transcriber.transcribe(audioURL, localeID: source.locale)
                detected = false
            }
            stage = .translating
            let config = TranslationSession.Configuration(source: source.language, target: target.language)
            if configIn == nil || configIn?.source != config.source || configIn?.target != config.target {
                configIn = config
            } else {
                configIn?.invalidate()
            }
        } catch AudioToolError.recognizerUnavailable {
            stage = .failed(AudioToolError.recognizerUnavailable.errorDescription ?? "")
        } catch {
            if player.duration > 0 && player.duration < 2 {
                stage = .failed("Mesaj çok kısa (\(player.duration.clock)). En az 2–3 saniyelik, net bir konuşmayla deneyin.")
            } else {
                stage = .failed(autoDetect
                    ? "Mesajda anlaşılır bir konuşma bulunamadı. Yukarıdan mesajın dilini elle seçip tekrar deneyin."
                    : "Mesajda anlaşılır bir konuşma bulunamadı. Mesajın dilini doğru seçtiğinizden emin olun.")
            }
        }
    }

    /// Mesajı karşı tarafın dilinde ve sizin dilinizde dener; en güvenilir sonucu seçer.
    private func detectAndTranscribe(_ url: URL) async throws -> (AppLanguage, String) {
        var best: (score: Double, lang: AppLanguage, text: String)?
        var lastError: Error = AudioToolError.nothingHeard
        for lang in [otherLang, mine] {
            do {
                let result = try await transcriber.transcribeScored(url, localeID: lang.locale)
                let recognizer = NLLanguageRecognizer()
                recognizer.processString(result.text)
                let languageScore = recognizer.languageHypotheses(withMaximum: 10)[NLLanguage(rawValue: lang.id)] ?? 0
                let score = Double(result.confidence) * 0.6 + languageScore * 0.4
                if best == nil || score > best!.score {
                    best = (score, lang, result.text)
                }
            } catch {
                lastError = error
            }
        }
        guard let best else { throw lastError }
        return (best.lang, best.text)
    }

    private func changeSource(_ id: String?) {
        if let id {
            guard id != sourceID || autoDetect else { return }
            autoDetect = false
            sourceID = id
        } else {
            guard !autoDetect else { return }
            autoDetect = true
        }
        resetReply()
        configOut = nil
        Task { await process() }
    }

    private func translateIncoming(using session: TranslationSession) async {
        guard stage == .translating, !original.isEmpty else { return }
        do {
            let response = try await session.translate(GlossaryStore.shared.apply(original, from: source.id, to: target.id))
            translated = response.targetText
            stage = .done
            if HistoryStore.enabled {
                var record = Transcript(id: historyID, mode: .message, languageIDs: [source.id, target.id])
                record.lines = [TranscriptLine(speaker: "Sesli mesaj", langID: source.id, original: original,
                                               translated: translated, translatedLangID: target.id)]
                HistoryStore.shared.save(record)
            }
        } catch {
            stage = .failed("Çeviri yapılamadı. Dil paketinin indirilmesine izin verin ve tekrar deneyin.")
        }
    }

    private func resetReply() {
        if replying { recognizer.stop() }
        replying = false
        replyOriginal = ""
        replyTranslated = ""
        replyFile = nil
        replyBusy = false
        replyNotice = nil
    }

    private func tapReplyMic() {
        replyNotice = nil
        if replying {
            let text = recognizer.stop()
            replying = false
            guard !text.isEmpty else {
                replyNotice = "Ses anlaşılamadı, tekrar deneyin."
                return
            }
            replyOriginal = text
            replyTranslated = ""
            replyFile = nil
            replyBusy = true
            let config = TranslationSession.Configuration(source: mine.language, target: source.language)
            if configOut == nil || configOut?.source != config.source || configOut?.target != config.target {
                configOut = config
            } else {
                configOut?.invalidate()
            }
        } else {
            player.stop()
            speaker.stop()
            recognizer.start(localeID: mine.locale)
            replying = recognizer.isRecording
            if !replying { replyNotice = recognizer.errorMessage ?? "Mikrofon başlatılamadı." }
        }
    }

    private func translateReply(using session: TranslationSession) async {
        guard replyBusy, !replyOriginal.isEmpty else { return }
        do {
            let response = try await session.translate(GlossaryStore.shared.apply(replyOriginal, from: mine.id, to: source.id))
            replyTranslated = response.targetText
            replyFile = try await voiceMaker.make(text: response.targetText, localeID: source.locale,
                                                  fileName: "Cevap-\(source.id)-\(Int(Date().timeIntervalSince1970))")
        } catch let error as AudioToolError {
            replyNotice = error.errorDescription
        } catch {
            replyNotice = "Çeviri yapılamadı. Dil paketinin indirilmesine izin verin ve tekrar deneyin."
        }
        replyBusy = false
    }
}

#Preview {
    NavigationStack {
        VoiceMessageView(mine: AppLanguage.find("tr"), initialURL: nil)
    }
}
