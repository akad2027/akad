// Talk & Translate · v0.15
// Toplantı: iki telefon ya da 8 kişiye kadar çok dilli sohbet. QR kodla katılım, internetsiz.
import SwiftUI
import CoreImage.CIFilterBuiltins
import AVFoundation

struct MeetingEntry: Identifiable, Equatable {
    let id: String
    let name: String
    let from: AppLanguage
    let original: String
    var translated: String?
    let mine: Bool
}

struct MeetingView: View {
    let mine: AppLanguage
    let joinCode: String?

    @StateObject private var meeting = MeetingSession()
    @StateObject private var listener = ContinuousListener()
    @StateObject private var speaker = Speaker()
    @StateObject private var translator = Translator()

    @AppStorage("myName") private var myName = ""
    @State private var entries: [MeetingEntry] = []
    @State private var micOn = false
    @State private var showQR = false
    @State private var permissionDenied = false
    @StateObject private var recorder = TranscriptRecorder()
    @State private var showEnd = false

    var body: some View {
        Group {
            switch meeting.state {
            case .idle, .failed:
                setup
            case .searching, .connecting:
                searching
            case .hosting, .connected:
                room
            }
        }
        .background(Theme.skyGround.ignoresSafeArea())
        .navigationTitle("Toplantı")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .translationTask(translator.config) { session in
            await translator.run(session)
        }
        .task {
            permissionDenied = !(await SpeechRecognizer.requestPermissions())
            recorder.begin(mode: .meeting, languages: [mine])
            meeting.onUtterance = { message in received(message) }
            listener.onSegment = { segment in spoke(segment) }
            speaker.onFinish = { listener.setMuted(false) }
            if let joinCode {
                meeting.search(name: displayName, langID: mine.id, code: joinCode)
            }
        }
        .onDisappear {
            listener.stop()
            speaker.stop()
            translator.cancelAll()
            meeting.leave()
        }
        .sheet(isPresented: $showQR) { qrSheet }
        .sheet(isPresented: $showEnd) {
            ConversationEndSheet(transcript: recorder.transcript,
                                 onDelete: { recorder.discard(); entries = []; showEnd = false },
                                 onClose: { showEnd = false })
        }
        .toolbar {
            if recorder.hasLines {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showEnd = true } label: { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("Kaydı paylaş")
                }
            }
        }
        .alert("İzin gerekiyor", isPresented: $permissionDenied) {
            Button("Ayarları aç") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("Kapat", role: .cancel) { }
        } message: {
            Text("Toplantıda konuşabilmek için Ayarlar'dan mikrofon ve konuşma tanıma iznini açın.")
        }
    }

    private var displayName: String {
        let trimmed = myName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Katılımcı" : trimmed
    }

    // MARK: - Başlangıç

    private var setup: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                (Text("Çok dilli ").foregroundColor(Theme.ink) + Text("toplantı").foregroundColor(Theme.sky))
                    .font(.system(size: 30, weight: .heavy))
                Text("Herkes kendi dilinde konuşur, diğerlerini kendi dilinde okur ve dinler. İki telefonla yüz yüze sohbet ya da 8 kişiye kadar toplantı. İnternet gerekmez; telefonlar yakında olmalı.")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.body)

                if case .failed(let message) = meeting.state {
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
                    Text("Konuşacağınız dil: \(mine.flag) \(mine.name) · ana ekrandan değiştirilebilir")
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.muted)
                }
                .padding(16)
                .background(RoundedRectangle(cornerRadius: 20).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.line))

                Button {
                    meeting.host(name: displayName, langID: mine.id)
                    showQR = true
                } label: {
                    Label("Toplantı aç", systemImage: "qrcode")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(Capsule().fill(Theme.accent))
                }

                Button {
                    meeting.search(name: displayName, langID: mine.id, code: nil)
                } label: {
                    Label("Yakındaki toplantıya katıl", systemImage: "person.badge.plus")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(Theme.accent)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .background(Capsule().stroke(Theme.accent, lineWidth: 2))
                }

                Text("Karşı tarafın telefonunda da Talk Translate yüklü olmalı. QR kodu iPhone kamerasıyla okutunca uygulama açılır ve toplantıya kendiliğinden katılır.")
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.muted)
            }
            .padding(20)
        }
    }

    // MARK: - Arama

    private var searching: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                ProgressView()
                Text(meeting.state == .connecting ? "Bağlanılıyor…" : "Yakındaki toplantılar aranıyor…")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.body)
            }
            if meeting.nearby.isEmpty {
                Text("Toplantıyı açan telefon yakında ve uygulama açık olmalı.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.muted)
            }
            ForEach(meeting.nearby) { room in
                Button { meeting.join(room) } label: {
                    HStack {
                        Image(systemName: "person.3.fill")
                            .foregroundStyle(.white)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(Theme.accent))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(room.hostName).font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.ink)
                            Text("Kod \(room.code)").font(.system(size: 13)).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        Text("Katıl").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.accent)
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.line))
                }
                .buttonStyle(.plain)
                .disabled(meeting.state == .connecting)
            }
            Spacer()
            Button("Vazgeç") { meeting.leave() }
                .font(.system(size: 16, weight: .semibold))
                .frame(maxWidth: .infinity)
        }
        .padding(20)
    }

    // MARK: - Oda

    private var room: some View {
        VStack(spacing: 0) {
            participantsBar
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if entries.isEmpty {
                            Text(meeting.participants.count < 2
                                 ? "Diğer katılımcılar bekleniyor. QR kodu gösterin."
                                 : "Mikrofonu açın ve kendi dilinizde konuşun.")
                                .font(.system(size: 15))
                                .foregroundStyle(Theme.muted)
                                .padding(.top, 20)
                        }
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
            roomControls
        }
    }

    private var participantsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if !meeting.code.isEmpty {
                    Button { showQR = true } label: {
                        Label("Kod \(meeting.code)", systemImage: "qrcode")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(Capsule().fill(Theme.accent))
                    }
                }
                ForEach(meeting.participants) { p in
                    Text("\(p.language.flag) \(p.id == meeting.myID ? "\(p.name) (siz)" : p.name)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Capsule().fill(Theme.card))
                        .overlay(Capsule().stroke(Theme.line))
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
        }
    }

    private func entryRow(_ entry: MeetingEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(entry.from.flag) \(entry.name)\(entry.mine ? " (siz)" : "")")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(entry.mine ? Theme.accent : Theme.muted)
            if entry.mine {
                Text(entry.original)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Theme.ink)
            } else {
                Text(entry.original)
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.muted)
                if let translated = entry.translated {
                    CheckWarnings(original: entry.original, translated: translated, from: entry.from, to: mine)
                    Text(translated)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Theme.ink)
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

    private var roomControls: some View {
        HStack(spacing: 14) {
            Button {
                micOn = false
                listener.stop()
                meeting.leave()
                entries = []
                if recorder.hasLines && recorder.isRecording { showEnd = true }
            } label: {
                Image(systemName: "phone.down.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(Circle().fill(Theme.danger))
            }
            .accessibilityLabel("Toplantıdan çık")

            Button { toggleMic() } label: {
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

    private var qrSheet: some View {
        VStack(spacing: 20) {
            Text("Toplantıya katılın")
                .font(.system(size: 22, weight: .heavy))
                .foregroundStyle(Theme.ink)
            Text("iPhone kamerasıyla okutun. Talk Translate açılır ve toplantıya katılır.")
                .font(.system(size: 14))
                .foregroundStyle(Theme.body)
                .multilineTextAlignment(.center)
            if let image = Self.qrImage(meeting.joinURL.absoluteString) {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 240, height: 240)
                    .padding(16)
                    .background(RoundedRectangle(cornerRadius: 20).fill(.white))
            }
            Text("Kod: \(meeting.code)")
                .font(.system(size: 28, weight: .heavy).monospacedDigit())
                .foregroundStyle(Theme.accent)
            Text("Ya da diğer telefonda: Toplantı → Yakındaki toplantıya katıl")
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
            Button("Tamam") { showQR = false }
                .font(.system(size: 17, weight: .bold))
                .padding(.top, 8)
        }
        .padding(24)
        .presentationDetents([.large])
    }

    static func qrImage(_ text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    // MARK: - Akış

    private func toggleMic() {
        if micOn {
            listener.stop()
            micOn = false
        } else {
            listener.start(languages: [mine])
            micOn = listener.isRunning
        }
    }

    private func spoke(_ segment: ContinuousListener.Segment) {
        entries.append(MeetingEntry(id: UUID().uuidString, name: displayName, from: segment.language,
                                    original: segment.text, translated: nil, mine: true))
        meeting.send(text: segment.text)
        recorder.add(speaker: displayName, from: segment.language, original: segment.text, translated: nil, to: nil)
    }

    private func received(_ message: MeetingMessage) {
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
        MeetingView(mine: AppLanguage.find("tr"), joinCode: nil)
    }
}
