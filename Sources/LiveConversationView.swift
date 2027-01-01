// Talk & Translate · v0.2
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
        .task {
            permissionDenied = !(await SpeechRecognizer.requestPermissions())
        }
        .onChange(of: recognizer.errorMessage) { _, message in
            if let message { notice = message }
        }
        .onDisappear {
            recognizer.stop()
            speaker.stop()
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
        let listening = active == side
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
                Text(listening ? lang.listening : lang.tapToSpeak)
                    .font(.system(size: 12))
                    .foregroundStyle(secondary)
            }

            Spacer(minLength: 0)

            Group {
                if listening {
                    Text(recognizer.transcript.isEmpty ? "…" : recognizer.transcript)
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
                    }
                } else {
                    Text(lang.tapToSpeak)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .multilineTextAlignment(.leading)

            Spacer(minLength: 0)

            HStack {
                Spacer()
                micButton(side, dark: dark, listening: listening)
                Spacer()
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
        .disabled(translating)
        .accessibilityLabel(listening ? "Dinlemeyi bitir" : "\((side == .me ? mine : other).name) konuş")
    }

    private var controls: some View {
        HStack {
            Button {
                dismiss()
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
                    .foregroundStyle(Color(hex: 0xB42318))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            } else {
                Text("\(mine.name) ↔ \(other.name)")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.body)
            }

            Spacer()

            Button {
                speaker.enabled.toggle()
                if !speaker.enabled { speaker.stop() }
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

    private func translate(using session: TranslationSession, toOther: Bool) async {
        let text = toOther ? pendingToOther : pendingToMine
        guard !text.isEmpty else { return }
        do {
            let response = try await session.translate(text)
            await MainActor.run {
                if toOther {
                    forOther = Utterance(original: text, translated: response.targetText)
                    speaker.speak(response.targetText, languageCode: other.locale)
                } else {
                    forMe = Utterance(original: text, translated: response.targetText)
                    speaker.speak(response.targetText, languageCode: mine.locale)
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
