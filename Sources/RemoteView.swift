// Talk & Translate · v0.13
// Uzaktan: farklı yerlerdeki iki kişi kendi dilinde konuşur; karşı taraf kendi dilinde okur ve dinler.
import SwiftUI

struct RemoteView: View {
    let mine: AppLanguage

    @StateObject private var remote = RemoteSession()
    @StateObject private var listener = ContinuousListener()
    @StateObject private var speaker = Speaker()
    @StateObject private var translator = Translator()
    @StateObject private var recorder = TranscriptRecorder()

    @AppStorage("myName") private var myName = ""
    @State private var joinCode = ""
    @State private var entries: [MeetingEntry] = []
    @State private var micOn = false
    @State private var showEnd = false
    @State private var permissionDenied = false
    @FocusState private var codeFocused: Bool

    private var displayName: String {
        let t = myName.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? "Katılımcı" : t
    }

    var body: some View {
        Group {
            switch remote.state {
            case .idle, .failed: setup
            case .starting: starting
            case .waiting, .connected: call
            }
        }
        .background(Theme.skyGround.ignoresSafeArea())
        .navigationTitle("Uzaktan")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            if recorder.hasLines {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showEnd = true } label: { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("Kaydı paylaş")
                }
            }
        }
        .translationTask(translator.config) { session in
            await translator.run(session)
        }
        .task {
            permissionDenied = !(await SpeechRecognizer.requestPermissions())
            recorder.begin(mode: .remote, languages: [mine])
            remote.onMessage = { message in received(message) }
            listener.onSegment = { segment in spoke(segment) }
            speaker.onFinish = { listener.setMuted(false) }
        }
        .onDisappear {
            listener.stop()
            speaker.stop()
            translator.cancelAll()
            remote.leave()
        }
        .sheet(isPresented: $showEnd) {
            ConversationEndSheet(transcript: recorder.transcript,
                                 onDelete: { recorder.discard(); entries = []; showEnd = false },
                                 onClose: { showEnd = false })
        }
        .alert("İzin gerekiyor", isPresented: $permissionDenied) {
            Button("Ayarları aç") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("Kapat", role: .cancel) { }
        } message: {
            Text("Konuşabilmek için Ayarlar'dan mikrofon ve konuşma tanıma iznini açın.")
        }
    }

    // MARK: - Başlangıç

    private var setup: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                (Text("Uzaktan ").foregroundColor(Theme.ink) + Text("tercüme").foregroundColor(Theme.sky))
                    .font(.system(size: 30, weight: .heavy))
                Text("Karşınızdaki başka bir şehirde ya da ülkede olabilir. Siz \(mine.name) konuşursunuz; o sizi kendi dilinde okur ve dinler. Görüntü yoktur, konuşmalar 1–3 saniyede ulaşır.")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.body)

                if case .failed(let message) = remote.state {
                    Text(message)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.danger)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Adınız").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
                    TextField("Örn. Turan", text: $myName)
                        .textInputAutocapitalization(.words)
                        .font(.system(size: 17, weight: .semibold))
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.ground))
                    Text("Konuşacağınız dil: \(mine.flag) \(mine.name)")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.muted)
                }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 20).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.line))

                Button {
                    codeFocused = false
                    remote.start(name: displayName, langID: mine.id)
                } label: {
                    Label("Görüşme başlat", systemImage: "globe")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(Capsule().fill(Theme.accent))
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Size kod gönderildiyse").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
                    HStack(spacing: 10) {
                        TextField("483921-K7QX", text: $joinCode)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .focused($codeFocused)
                            .font(.system(size: 18, weight: .bold).monospaced())
                            .padding(14)
                            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.ground))
                        Button("Katıl") {
                            codeFocused = false
                            remote.join(code: joinCode, name: displayName, langID: mine.id)
                        }
                        .font(.system(size: 16, weight: .bold))
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.accent)
                        .disabled(joinCode.filter { $0.isLetter || $0.isNumber }.count < 10)
                    }
                }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 20).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.line))

                Text("İki tarafta da Talk Translate yüklü ve iPhone'da iCloud'a giriş yapılmış olmalı. Konuşmalar görüşme koduyla şifrelenir; görüşme bitince iCloud'dan silinir.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
            }
            .padding(20)
        }
    }

    private var starting: some View {
        VStack(spacing: 14) {
            ProgressView()
            Text("Bağlanılıyor…").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.body)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Görüşme

    private var inviteText: String {
        "Talk & Translate ile tercümeli konuşalım. Uygulamada Uzaktan → \"Size kod gönderildiyse\" kısmına bu kodu yazın: \(remote.code)"
    }

    private var call: some View {
        VStack(spacing: 0) {
            statusCard
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(entries) { entryRow($0) }
                        if micOn && !listener.partial.isEmpty {
                            HStack(alignment: .top, spacing: 8) {
                                Circle().fill(Theme.live).frame(width: 8, height: 8).padding(.top, 6)
                                Text(listener.partial).font(.system(size: 15)).foregroundStyle(Theme.body)
                            }
                        }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(20)
                }
                .onChange(of: entries) { _, _ in
                    withAnimation { proxy.scrollTo("end", anchor: .bottom) }
                }
            }
            controls
        }
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let peer = remote.peer, remote.state == .connected {
                HStack(spacing: 10) {
                    Circle().fill(Theme.green).frame(width: 10, height: 10)
                    Text("Bağlı: \(peer.language.flag) \(peer.name) · \(peer.language.name)")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Theme.ink)
                    Spacer()
                }
            } else {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Karşı taraf bekleniyor. Kodu gönderin:")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.body)
                }
            }
            HStack(spacing: 10) {
                Text(remote.code)
                    .font(.system(size: 22, weight: .heavy).monospaced())
                    .foregroundStyle(Theme.accent)
                    .textSelection(.enabled)
                Spacer()
                ShareLink(item: inviteText) {
                    Label("Kodu gönder", systemImage: "square.and.arrow.up")
                        .font(.system(size: 14, weight: .bold))
                }
                .buttonStyle(.bordered)
                .tint(Theme.accent)
            }
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line))
        .padding(.horizontal, 20)
        .padding(.top, 10)
    }

    private func entryRow(_ entry: MeetingEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(entry.from.flag) \(entry.name)\(entry.mine ? " (siz)" : "")")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(entry.mine ? Theme.accent : Theme.muted)
            if entry.mine {
                Text(entry.original).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
            } else {
                Text(entry.original).font(.system(size: 14)).foregroundStyle(Theme.muted)
                if let translated = entry.translated {
                    Text(translated).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink)
                    CheckWarnings(original: entry.original, translated: translated, from: entry.from, to: mine)
                    HStack {
                        Spacer()
                        RepeatButton(language: mine, compact: true) { slow in
                            if !ContinuousListener.headphonesConnected && listener.isRunning { listener.setMuted(true) }
                            speaker.enabled = true
                            speaker.speak(translated, languageCode: mine.locale, slow: slow)
                        }
                    }
                } else {
                    ProgressView().controlSize(.small)
                }
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(entry.mine ? Theme.accentSoft : Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.line))
    }

    private var controls: some View {
        HStack(spacing: 14) {
            Button {
                micOn = false
                listener.stop()
                speaker.stop()
                remote.leave()
                entries = []
                if recorder.hasLines && recorder.isRecording { showEnd = true }
            } label: {
                Image(systemName: "phone.down.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(Theme.danger))
            }
            .accessibilityLabel("Görüşmeyi bitir")

            Button {
                if micOn {
                    listener.stop()
                    micOn = false
                } else {
                    listener.start(languages: [mine])
                    micOn = listener.isRunning
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: micOn ? "mic.fill" : "mic.slash.fill")
                    Text(micOn ? "Mikrofon açık" : "Mikrofonu aç")
                }
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(Capsule().fill(micOn ? Theme.green : Theme.accent))
            }

            Button {
                speaker.enabled.toggle()
                if !speaker.enabled { speaker.stop(); listener.setMuted(false) }
            } label: {
                Image(systemName: speaker.enabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(speaker.enabled ? .white : Theme.ink)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(speaker.enabled ? Theme.accent : Theme.ground))
            }
            .accessibilityLabel(speaker.enabled ? "Sesli çeviriyi kapat" : "Sesli çeviriyi aç")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Theme.card)
    }

    // MARK: - Akış

    private func spoke(_ segment: ContinuousListener.Segment) {
        entries.append(MeetingEntry(id: UUID().uuidString, name: displayName, from: segment.language,
                                    original: segment.text, translated: nil, mine: true))
        remote.send(text: segment.text)
        recorder.add(speaker: displayName, from: segment.language, original: segment.text, translated: nil, to: nil)
    }

    private func received(_ message: RemoteSession.Incoming) {
        let from = AppLanguage.find(message.langID)
        let entry = MeetingEntry(id: message.id, name: message.name, from: from,
                                 original: message.text, translated: nil, mine: false)
        entries.append(entry)
        Task {
            let result = await translator.translate(message.text, from: from, to: mine)
            guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
            entries[index].translated = result ?? "Çeviri yapılamadı. Dil paketinin indirilmesine izin verin."
            recorder.add(speaker: message.name, from: from, original: message.text,
                         translated: result, to: result == nil ? nil : mine)
            if let result, speaker.enabled {
                if !ContinuousListener.headphonesConnected { listener.setMuted(true) }
                speaker.speak(result, languageCode: mine.locale)
            }
        }
    }
}

#Preview {
    NavigationStack {
        RemoteView(mine: AppLanguage.find("tr"))
    }
}
