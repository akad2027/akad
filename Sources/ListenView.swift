// Talk & Translate · v0.18
// Dinle: karşı taraf konuşurken çeviriyi sürekli kulaklığınıza verir ve canlı altyazı olarak akıtır.
// Düğmeye basmak gerekmez; telefon cepte, ekran kapalıyken de dinlemeye devam eder.
import SwiftUI
import AVFoundation
import Combine

struct Caption: Identifiable, Equatable {
    let id = UUID()
    let from: AppLanguage
    let original: String
    var translated: String?
    let time = Date()
}

struct ListenView: View {
    let mine: AppLanguage
    let other: AppLanguage

    @StateObject private var listener = ContinuousListener()
    @StateObject private var speaker = Speaker()
    @StateObject private var translator = Translator()

    @AppStorage("listenBigText") private var bigText = false
    @AppStorage("listenTVMode") private var tvMode = false
    @State private var captions: [Caption] = []
    @State private var headphones = ContinuousListener.headphonesConnected
    @State private var permissionDenied = false
    @StateObject private var recorder = TranscriptRecorder()
    @State private var showEnd = false

    var body: some View {
        VStack(spacing: 0) {
            statusBar
            captionList
            bottomBar
        }
        .background(Theme.skyGround.ignoresSafeArea())
        .navigationTitle("Dinle")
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
        .sheet(isPresented: $showEnd) {
            ConversationEndSheet(transcript: recorder.transcript,
                                 onDelete: { recorder.discard(); captions = []; showEnd = false },
                                 onClose: { showEnd = false })
        }
        .translationTask(translator.config) { session in
            await translator.run(session)
        }
        .task {
            permissionDenied = !(await SpeechRecognizer.requestPermissions())
            recorder.begin(mode: .listen, languages: [other, mine])
            listener.onSegment = { segment in handle(segment) }
            speaker.onFinish = { listener.setMuted(false) }
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification).receive(on: RunLoop.main)) { _ in
            headphones = ContinuousListener.headphonesConnected
        }
        .onDisappear {
            listener.stop()
            speaker.stop()
            translator.cancelAll()
        }
        .alert("İzin gerekiyor", isPresented: $permissionDenied) {
            Button("Ayarları aç") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            Button("Kapat", role: .cancel) { }
        } message: {
            Text("Dinleyip çevirebilmek için Ayarlar'dan mikrofon ve konuşma tanıma iznini açın.")
        }
    }

    // MARK: - Görünüm

    private var statusBar: some View {
        HStack(spacing: 10) {
            Text("\(other.flag) \(other.name)")
            Image(systemName: "arrow.right").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.muted)
            Text("\(mine.flag) \(mine.name)")
            Spacer()
            Button {
                tvMode.toggle()
                applyMode(restart: true)
            } label: {
                Label("TV", systemImage: tvMode ? "tv.fill" : "tv")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(tvMode ? .white : Theme.body)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Capsule().fill(tvMode ? Theme.accent : Theme.card.opacity(0.9)))
            }
            .accessibilityLabel(tvMode ? "TV / video modunu kapat" : "TV / video modunu aç: durmadan konuşmayı akıcı çevirir")
            if recorder.hasLines && recorder.isRecording {
                Circle().fill(Theme.live).frame(width: 7, height: 7)
                    .accessibilityLabel("Kaydediliyor")
            }
            Label(headphones ? "Kulaklık" : "Hoparlör",
                  systemImage: headphones ? "airpodspro" : "speaker.wave.2.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(headphones ? Theme.green : Theme.body)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Capsule().fill(Theme.card.opacity(0.9)))
        }
        .font(.system(size: 14, weight: .bold))
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private var captionList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if captions.isEmpty && !listener.isRunning {
                        intro
                    }
                    ForEach(captions) { caption in
                        captionRow(caption)
                    }
                    if listener.isRunning {
                        liveRow
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
            }
            .onChange(of: captions) { _, _ in
                withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: listener.partial) { _, _ in
                proxy.scrollTo("end", anchor: .bottom)
            }
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 12) {
            (Text("Kesintisiz ").foregroundColor(Theme.ink) + Text("Dinleyin").foregroundColor(Theme.sky))
                .font(.system(size: 28, weight: .heavy))
            Text("Karşınızdaki \(other.name) konuşur, siz çeviriyi kulaklığınızdan \(mine.name) dinlersiniz. Düğmeye basmanız gerekmez.")
                .font(.system(size: 15))
                .foregroundStyle(Theme.body)
            VStack(alignment: .leading, spacing: 8) {
                tip("airpodspro", "AirPods ya da Bluetooth kulaklık takın.")
                tip("iphone.gen3", "Telefonu cebinize koyabilir, ekranı kapatabilirsiniz.")
                tip("text.bubble", "Konuşulanlar burada altyazı olarak birikir.")
                tip("tv", "Televizyon, video ya da durmadan konuşan biri için üstteki TV düğmesini açın.")
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 22).fill(Theme.card.opacity(0.92)))
        .padding(.top, 8)
    }

    private func tip(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).frame(width: 24).foregroundStyle(Theme.sky)
            Text(text).font(.system(size: 14)).foregroundStyle(Theme.body)
        }
    }

    private func captionRow(_ caption: Caption) -> some View {
        CaptionBubble(name: "Karşı taraf · \(caption.from.name)", from: caption.from, to: mine,
                      original: caption.original, translated: caption.translated, big: bigText, time: caption.time) { slow in
            guard let translated = caption.translated else { return }
            if !ContinuousListener.headphonesConnected && listener.isRunning { listener.setMuted(true) }
            speaker.enabled = true
            speaker.speak(translated, languageCode: mine.locale, slow: slow)
        }
    }

    private var liveRow: some View {
        HStack(alignment: .top, spacing: 10) {
            LevelMeter(level: listener.level, color: Theme.live).padding(.top, 2)
            Text(listener.partial.isEmpty ? other.listening : listener.partial)
                .font(.system(size: bigText ? 20 : 16, weight: .medium))
                .foregroundStyle(listener.partial.isEmpty ? Theme.muted : Theme.body)
        }
        .padding(.horizontal, 6)
        .accessibilityLabel("Dinleniyor")
    }

    private var bottomBar: some View {
        HStack(spacing: 18) {
            Button { bigText.toggle() } label: {
                Image(systemName: "textformat.size")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(bigText ? .white : Theme.ink)
                    .frame(width: 50, height: 50)
                    .background(Circle().fill(bigText ? Theme.accent : Theme.ground))
            }
            .accessibilityLabel(bigText ? "Normal yazı" : "Büyük yazı")

            Button { toggleListening() } label: {
                HStack(spacing: 10) {
                    Image(systemName: listener.isRunning ? "stop.fill" : "ear.fill")
                    Text(listener.isRunning ? "Durdur" : "Dinlemeye başla")
                }
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(Capsule().fill(listener.isRunning ? Theme.live : Theme.accent))
            }

            Button {
                speaker.enabled.toggle()
                if !speaker.enabled { speaker.stop(); listener.setMuted(false) }
            } label: {
                Image(systemName: speaker.enabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(speaker.enabled ? .white : Theme.ink)
                    .frame(width: 50, height: 50)
                    .background(Circle().fill(speaker.enabled ? Theme.accent : Theme.ground))
            }
            .accessibilityLabel(speaker.enabled ? "Sesli çeviriyi kapat" : "Sesli çeviriyi aç")
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .background(Theme.card)
        .overlay(alignment: .top) {
            if let message = listener.errorMessage {
                Text(message)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.danger)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Capsule().fill(Theme.card))
                    .offset(y: -34)
            }
        }
    }

    // MARK: - Akış

    private func toggleListening() {
        if listener.isRunning {
            listener.stop()
            speaker.stop()
        } else {
            headphones = ContinuousListener.headphonesConnected
            applyMode(restart: false)
            listener.start(languages: [other])
        }
    }

    /// TV / video modu: akıcı parçalar, büyük yazı, sesli okuma kapalı (TV sesiyle karışmasın)
    private func applyMode(restart: Bool) {
        listener.streaming = tvMode
        if tvMode {
            bigText = true
            if !ContinuousListener.headphonesConnected { speaker.enabled = false; speaker.stop() }
        }
        if restart && listener.isRunning {
            listener.stop()
            listener.start(languages: [other])
        }
    }

    private func handle(_ segment: ContinuousListener.Segment) {
        let caption = Caption(from: segment.language, original: segment.text)
        captions.append(caption)
        Task {
            let result = await translator.translate(segment.text, from: segment.language, to: mine)
            guard let index = captions.firstIndex(where: { $0.id == caption.id }) else { return }
            captions[index].translated = result ?? "Çeviri yapılamadı. Dil paketinin indirilmesine izin verin."
            recorder.add(speaker: "Konuşan", from: segment.language, original: segment.text,
                         translated: result, to: result == nil ? nil : mine)
            if let result, speaker.enabled {
                // Hoparlörden çalarken kendi sesini yeniden duymasın; kulaklıkta dinlemeye devam eder.
                if !ContinuousListener.headphonesConnected { listener.setMuted(true) }
                speaker.speak(result, languageCode: mine.locale)
            }
        }
    }
}

#Preview {
    NavigationStack {
        ListenView(mine: AppLanguage.find("tr"), other: AppLanguage.find("it"))
    }
}
