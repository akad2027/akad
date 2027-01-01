// Talk & Translate · v0.14
// Canlı karşılıklı konuşma: ekran ikiye bölünür, üst yarı karşı taraf için ters döner.
import SwiftUI
import Translation

struct Utterance: Equatable {
    var original = ""
    var translated = ""
}

struct LiveConversationView: View {
    enum Side { case me, other }

    let mine: AppLanguage
    let other: AppLanguage

    @Environment(\.dismiss) private var dismiss
    @StateObject private var recognizer = SpeechRecognizer()
    @StateObject private var speaker = Speaker()
    @StateObject private var listener = ContinuousListener()
    @StateObject private var translator = Translator()
    @State private var auto = false
    @StateObject private var recorder = TranscriptRecorder()
    @State private var showEnd = false
    @State private var leaveAfterEnd = false

    @State private var active: Side?
    @State private var forOther = Utterance()   // üst yarıda, karşı tarafın dilinde
    @State private var forMe = Utterance()      // alt yarıda, benim dilimde
    @State private var configToOther: TranslationSession.Configuration?
    @State private var configToMine: TranslationSession.Configuration?
    @State private var pendingToOther = ""
    @State private var pendingToMine = ""
    @State private var translating = false
    @State private var permissionDenied = false
    @State private var notice: String?

    var body: some View {
        VStack(spacing: 0) {
            half(.other)
                .rotationEffect(.degrees(180))
            controls
            half(.me)
        }
        .background(Theme.ground.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationBarBackButtonHidden(true)
        .translationTask(configToOther) { session in
            await translate(using: session, toOther: true)
        }
        .translationTask(configToMine) { session in
            await translate(using: session, toOther: false)
        }
        .translationTask(translator.config) { session in
            await translator.run(session)
        }
        .task {
            permissionDenied = !(await SpeechRecognizer.requestPermissions())
            recorder.begin(mode: .talk, languages: [mine, other])
            listener.onSegment = { segment in handleAuto(segment) }
            speaker.onFinish = { listener.setMuted(false) }
        }
        .onChange(of: listener.errorMessage) { _, message in
            if let message { notice = message }
        }
        .onChange(of: recognizer.errorMessage) { _, message in
            if let message { notice = message }
        }
        .onDisappear {
            recognizer.stop()
            listener.stop()
            speaker.stop()
            translator.cancelAll()
        }
        .sheet(isPresented: $showEnd, onDismiss: { if leaveAfterEnd { dismiss() } }) {
            ConversationEndSheet(transcript: recorder.transcript,
                                 onDelete: { recorder.discard(); leaveAfterEnd = true; showEnd = false },
                                 onClose: { leaveAfterEnd = true; showEnd = false })
        }
        .alert("İzin gerekiyor", isPresented: $permissionDenied) {
            Button("Ayarları aç") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            Button("Kapat", role: .cancel) { }
        } message: {
            Text("Konuşmaları çevirebilmek için Ayarlar'dan mikrofon ve konuşma tanıma iznini açın.")
        }
    }

    // MARK: - Görünüm

    @ViewBuilder
    private func half(_ side: Side) -> some View {
        let lang = side == .me ? mine : other
        let shown = side == .me ? forMe : forOther
        let dark = side == .other
        let autoHere = auto && listener.isRunning && listener.partialLanguage?.id == lang.id && !listener.partial.isEmpty
        let listening = active == side || autoHere
        // Sırayla konuşma: diğer taraf konuşurken ya da çeviri okunurken bu taraf bekler
        let mustWait = auto && listener.isRunning && !listening
            && (speaker.isSpeaking || (!listener.partial.isEmpty && listener.partialLanguage?.id != lang.id))
        let primary: Color = dark ? .white : Theme.ink
        let secondary: Color = dark ? Theme.nightMuted : Theme.muted

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(lang.native)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(dark ? Theme.nightText : Theme.accent)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Capsule().fill(dark ? Theme.nightChip : Theme.accentSoft))
                Spacer()
                if auto && listener.isRunning && !listening && !mustWait {
                    LevelMeter(level: listener.level, color: dark ? Theme.nightText : Theme.green)
                }
                if mustWait {
                    Text("\(speaker.isSpeaking ? "🔊 " : "✋ ")\(lang.pleaseWait)")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Theme.live)
                } else {
                    Text(listening ? lang.listening : (auto ? "\(lang.flag) Otomatik" : lang.tapToSpeak))
                        .font(.system(size: 12))
                        .foregroundStyle(secondary)
                }
            }

            Spacer(minLength: 0)

            Group {
                if listening {
                    Text(autoHere ? listener.partial : (recognizer.transcript.isEmpty ? "…" : recognizer.transcript))
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(primary)
                } else if !shown.translated.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(shown.original)
                            .font(.system(size: 14))
                            .foregroundStyle(secondary)
                        Text(shown.translated)
                            .font(.system(size: 26, weight: .bold))
                            .foregroundStyle(primary)
                            .minimumScaleFactor(0.6)
                        CheckWarnings(original: shown.original, translated: shown.translated,
                                      from: side == .me ? other : mine, to: lang, dark: dark)
                    }
                } else {
                    Text(auto && listener.isRunning ? lang.listening : lang.tapToSpeak)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .multilineTextAlignment(.leading)

            Spacer(minLength: 0)

            HStack {
                Group {
                    if !shown.translated.isEmpty && !listening {
                        RepeatButton(language: lang, dark: dark) { slow in
                            repeatLast(shown.translated, in: lang, slow: slow)
                        }
                    } else {
                        Color.clear.frame(height: 44)
                    }
                }
                .frame(width: 118, alignment: .leading)
                Spacer()
                micButton(side, dark: dark, listening: listening)
                Spacer()
                Color.clear.frame(width: 118, height: 44)
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(dark ? Theme.night : Theme.ground)
    }

    private func micButton(_ side: Side, dark: Bool, listening: Bool) -> some View {
        Button {
            tap(side)
        } label: {
            ZStack {
                Circle()
                    .fill(listening ? Theme.live : (dark ? Color.white : Theme.accent))
                    .frame(width: 76, height: 76)
                    .shadow(color: .black.opacity(0.25), radius: 10, y: 6)
                Image(systemName: listening ? "stop.fill" : "mic.fill")
                    .font(.system(size: listening ? 24 : 28, weight: .semibold))
                    .foregroundStyle(listening ? .white : (dark ? Theme.night : .white))
            }
        }
        .disabled(translating || auto)
        .opacity(auto ? 0.35 : 1)
        .accessibilityLabel(listening ? "Dinlemeyi bitir" : "\((side == .me ? mine : other).name) konuş")
    }

    private var controls: some View {
        HStack {
            Button {
                finish()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.ink)
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.ground))
            }
            .accessibilityLabel("Kapat")

            Spacer()

            if translating {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("Çevriliyor…").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.body)
                }
            } else if let notice {
                Text(notice)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.danger)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            } else {
                HStack(spacing: 5) {
                    if recorder.hasLines && recorder.isRecording {
                        Circle().fill(Theme.live).frame(width: 7, height: 7)
                            .accessibilityLabel("Kaydediliyor")
                    }
                    Text("\(mine.name) ↔ \(other.name)")
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.body)
            }

            Spacer()

            Button { toggleAuto() } label: {
                HStack(spacing: 5) {
                    Image(systemName: auto ? "waveform" : "hand.tap")
                    Text("Otomatik")
                }
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(auto ? .white : Theme.ink)
                .padding(.horizontal, 12)
                .frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 12).fill(auto ? Theme.green : Theme.ground))
            }
            .accessibilityLabel(auto ? "Otomatik modu kapat" : "Otomatik modu aç: düğmesiz konuşma")

            Button {
                speaker.enabled.toggle()
                if !speaker.enabled { speaker.stop(); listener.setMuted(false) }
            } label: {
                Image(systemName: speaker.enabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(speaker.enabled ? Theme.ink : Theme.nightMuted)
                    .frame(width: 44, height: 44)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Theme.ground))
            }
            .accessibilityLabel(speaker.enabled ? "Sesli okumayı kapat" : "Sesli okumayı aç")
        }
        .padding(.horizontal, 14)
        .frame(height: 64)
        .background(Theme.card)
        .overlay(alignment: .top) { Rectangle().fill(Theme.line).frame(height: 1) }
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
    }

    // MARK: - Akış

    private func tap(_ side: Side) {
        notice = nil
        if active == side {
            let text = recognizer.stop()
            active = nil
            guard !text.isEmpty else {
                notice = "Ses anlaşılamadı, tekrar deneyin."
                return
            }
            translating = true
            if side == .me {
                pendingToOther = text
                if configToOther == nil {
                    configToOther = TranslationSession.Configuration(source: mine.language, target: other.language)
                } else {
                    configToOther?.invalidate()
                }
            } else {
                pendingToMine = text
                if configToMine == nil {
                    configToMine = TranslationSession.Configuration(source: other.language, target: mine.language)
                } else {
                    configToMine?.invalidate()
                }
            }
        } else {
            if active != nil { recognizer.stop() }
            speaker.stop()
            recognizer.start(localeID: side == .me ? mine.locale : other.locale)
            active = recognizer.isRecording ? side : nil
        }
    }

    // MARK: - Bitiş

    private func finish() {
        recognizer.stop()
        listener.stop()
        speaker.stop()
        if recorder.hasLines && recorder.isRecording {
            showEnd = true
        } else {
            dismiss()
        }
    }

    // MARK: - Repeat

    /// Son çeviriyi yeniden okur; otomatik modda telefon kendi sesini yeniden çevirmesin diye dinlemeyi susturur.
    private func repeatLast(_ text: String, in lang: AppLanguage, slow: Bool) {
        guard !text.isEmpty else { return }
        if active != nil { return }
        speaker.enabled = true
        if auto && listener.isRunning { listener.setMuted(true) }
        speaker.speak(text, languageCode: lang.locale, slow: slow)
    }

    // MARK: - Otomatik (düğmesiz) mod

    private func toggleAuto() {
        notice = nil
        if auto {
            listener.stop()
            auto = false
        } else {
            if active != nil { recognizer.stop(); active = nil }
            speaker.stop()
            listener.start(languages: [mine, other])
            auto = listener.isRunning
        }
    }

    private func handleAuto(_ segment: ContinuousListener.Segment) {
        let toOther = segment.language.id == mine.id
        let target = toOther ? other : mine
        translating = true
        Task {
            let result = await translator.translate(segment.text, from: segment.language, to: target)
            translating = false
            guard let result else {
                notice = "Çeviri yapılamadı. Dil paketinin indirilmesine izin verin ve tekrar deneyin."
                return
            }
            if toOther {
                forOther = Utterance(original: segment.text, translated: result)
            } else {
                forMe = Utterance(original: segment.text, translated: result)
            }
            recorder.add(speaker: toOther ? "Siz" : "Karşı taraf", from: segment.language,
                         original: segment.text, translated: result, to: target)
            if speaker.enabled {
                listener.setMuted(true)   // kendi sesini yeniden çevirmesin
                speaker.speak(result, languageCode: target.locale)
            }
        }
    }

    private func translate(using session: TranslationSession, toOther: Bool) async {
        let text = toOther ? pendingToOther : pendingToMine
        guard !text.isEmpty else { return }
        let prepared = GlossaryStore.shared.apply(text, from: toOther ? mine.id : other.id, to: toOther ? other.id : mine.id)
        do {
            let response = try await session.translate(prepared)
            await MainActor.run {
                if toOther {
                    forOther = Utterance(original: text, translated: response.targetText)
                    speaker.speak(response.targetText, languageCode: other.locale)
                    recorder.add(speaker: "Siz", from: mine, original: text, translated: response.targetText, to: other)
                } else {
                    forMe = Utterance(original: text, translated: response.targetText)
                    speaker.speak(response.targetText, languageCode: mine.locale)
                    recorder.add(speaker: "Karşı taraf", from: other, original: text, translated: response.targetText, to: mine)
                }
                translating = false
            }
        } catch {
            await MainActor.run {
                notice = "Çeviri yapılamadı. Dil paketinin indirilmesine izin verin ve tekrar deneyin."
                translating = false
            }
        }
    }
}

#Preview {
    LiveConversationView(mine: AppLanguage.find("tr"), other: AppLanguage.find("en"))
}
