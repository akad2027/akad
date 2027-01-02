// Talk & Translate · v0.19
// Düğmesiz, sürekli dinleme. Konuşmanın bitişini kendisi anlar.
// İki dil verilirse: tek tanıma motoruyla en son konuşulan dilde dinler; cümle bitince sonuç
// diğer dile benziyorsa AYNI KAYDI diğer dilde de tanır ve en güvenilir olanı seçer.
// (Aynı anda iki motor çalıştırılmaz; yankı önleme kapalıdır, telefon konuşurken dinleme susturulur.)
import Foundation
import AVFoundation
import Speech
import NaturalLanguage

/// Mikrofon seslerini o anki tanıma isteğine verir ve cümlenin kaydını tutar (ses iş parçacığında çalışır).
private final class BufferFanout: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var muted = false
    private var recording = false
    private var buffers: [AVAudioPCMBuffer] = []
    private var frames: AVAudioFrameCount = 0
    private var level: Float = 0
    private var voiceSeconds: Double = 0
    private var lastVoice = Date.distantPast
    var maxFrames: AVAudioFrameCount = 48_000 * 45

    /// Son ses seviyesi (0…1), bu istekten beri konuşma sesi duyulan süre ve son sesten beri geçen süre
    func meter() -> (level: Float, voiceSeconds: Double, sinceVoice: TimeInterval) {
        lock.lock(); defer { lock.unlock() }
        return (level, voiceSeconds, Date().timeIntervalSince(lastVoice))
    }

    func setRequest(_ new: SFSpeechAudioBufferRecognitionRequest?, record: Bool) {
        lock.lock()
        request = new
        recording = record
        buffers = []
        frames = 0
        voiceSeconds = 0
        lock.unlock()
    }

    /// Kaydı alır ve kayıt tutmayı bırakır.
    func takeRecording() -> [AVAudioPCMBuffer] {
        lock.lock()
        let taken = buffers
        buffers = []
        frames = 0
        recording = false
        lock.unlock()
        return taken
    }

    func setMuted(_ value: Bool) {
        lock.lock(); muted = value; lock.unlock()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        let rms = Self.rms(buffer)
        let seconds = buffer.format.sampleRate > 0 ? Double(buffer.frameLength) / buffer.format.sampleRate : 0
        lock.lock()
        level = min(1, rms * 12)
        if rms > 0.02 && !muted {
            voiceSeconds += seconds
            lastVoice = Date()
        }
        let target = muted ? nil : request
        if recording && !muted && frames < maxFrames, let copy = Self.copy(buffer) {
            buffers.append(copy)
            frames += copy.frameLength
        }
        lock.unlock()
        target?.append(buffer)
    }

    private static func rms(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let data = buffer.floatChannelData, buffer.frameLength > 0 else { return 0 }
        let samples = data[0]
        let count = Int(buffer.frameLength)
        var sum: Float = 0
        var i = 0
        while i < count {
            sum += samples[i] * samples[i]
            i += 4
        }
        return (sum / Float(max(1, count / 4))).squareRoot()
    }

    private static func copy(_ source: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(pcmFormat: source.format, frameCapacity: source.frameLength) else { return nil }
        copy.frameLength = source.frameLength
        let dst = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        let src = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: source.audioBufferList))
        for i in 0..<min(dst.count, src.count) {
            if let d = dst[i].mData, let s = src[i].mData {
                memcpy(d, s, Int(min(dst[i].mDataByteSize, src[i].mDataByteSize)))
            }
        }
        return copy
    }
}

/// Tek seferlik sonuç kutusu (tanıma geri çağrısı birden çok kez gelebilir).
private final class OnceResult: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    private let finish: ((text: String, confidence: Float)?) -> Void
    init(_ finish: @escaping ((text: String, confidence: Float)?) -> Void) { self.finish = finish }
    func resolve(_ value: (text: String, confidence: Float)?) {
        lock.lock()
        let first = !done
        done = true
        lock.unlock()
        if first { finish(value) }
    }
}

@MainActor
final class ContinuousListener: ObservableObject {
    struct Segment {
        let language: AppLanguage
        let text: String
    }

    @Published private(set) var isRunning = false
    /// Konuşulurken anlık yazı
    @Published private(set) var partial = ""
    @Published private(set) var partialLanguage: AppLanguage?
    @Published var errorMessage: String?
    /// Mikrofon ses seviyesi (0…1), ekrandaki gösterge için
    @Published private(set) var level: Float = 0

    /// Bir cümle bittiğinde çağrılır.
    var onSegment: ((Segment) -> Void)?

    /// Bu kadar saniye yeni kelime gelmezse cümle bitmiş sayılır.
    var pauseToFinish: TimeInterval = 1.1

    /// TV / video modu: sessizlik beklemeden birkaç saniyede bir parça gönderir (durmadan konuşan spiker, video).
    /// Yalnızca tek dil dinlenirken kullanılır; parçalar arasında boşluk bırakmadan yeni parçaya geçer.
    var streaming = false

    private let engine = AVAudioEngine()
    private let fanout = BufferFanout()
    private var languages: [AppLanguage] = []
    private var recognizers: [String: SFSpeechRecognizer] = [:]
    private var current: AppLanguage?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var checkTask: SFSpeechRecognitionTask?
    private var segmentID = 0
    private var lastText = ""
    private var liveFinal: (text: String, confidence: Float)?
    private var lastChange = Date()
    private var segmentStart = Date()
    private var ending = false
    private var muted = false
    private var watchdog: Task<Void, Never>?
    /// Telefon içi tanıma sonuç vermeyen diller: Apple'ın tanıma hizmetine geçilir
    private var serverFor: Set<String> = []
    private var currentOnDevice = false
    private var failures = 0
    private var mutedAt = Date()
    /// TV modu: bu parçada çeviriye gönderilmiş kelime sayısı
    private var emittedWords = 0

    /// "Yalnızca telefon içinde tanı" şartı bazı iPhone'larda hiç sonuç vermiyor; bu yüzden şart koymuyoruz,
    /// yolu iPhone kendisi seçer (elle basılan mikrofonla aynı, ücretsiz).
    private func useOnDevice(_ lang: AppLanguage, _ recognizer: SFSpeechRecognizer) -> Bool {
        false
    }

    // MARK: - Başlat / durdur

    func start(languages: [AppLanguage]) {
        stop()
        errorMessage = nil
        recognizers = [:]
        for lang in languages {
            if let r = SFSpeechRecognizer(locale: Locale(identifier: lang.locale)), r.isAvailable {
                recognizers[lang.id] = r
            }
        }
        self.languages = languages.filter { recognizers[$0.id] != nil }
        guard let first = self.languages.first else {
            errorMessage = "Bu dil için konuşma tanıma şu an kullanılamıyor."
            return
        }
        current = first

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default,
                                    options: [.defaultToSpeaker, .allowBluetoothA2DP])
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let input = engine.inputNode
            if input.isVoiceProcessingEnabled { try? input.setVoiceProcessingEnabled(false) }
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                errorMessage = "Mikrofon bulunamadı."
                return
            }
            fanout.maxFrames = AVAudioFrameCount(format.sampleRate * 45)
            input.removeTap(onBus: 0)
            let fanout = self.fanout
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { @Sendable buffer, _ in
                fanout.append(buffer)
            }
            engine.prepare()
            try engine.start()
        } catch {
            errorMessage = "Mikrofon başlatılamadı."
            stop()
            return
        }

        isRunning = true
        beginSegment()
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(150))
                self?.tick()
            }
        }
    }

    func stop() {
        watchdog?.cancel()
        watchdog = nil
        fanout.setRequest(nil, record: false)
        task?.cancel()
        checkTask?.cancel()
        request?.endAudio()
        task = nil
        checkTask = nil
        request = nil
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        isRunning = false
        level = 0
        partial = ""
        partialLanguage = nil
        ending = false
        segmentID += 1
    }

    /// Telefon konuşurken kendi sesini yeniden çevirmesin diye dinlemeyi susturur.
    func setMuted(_ value: Bool) {
        guard value != muted else { return }
        muted = value
        if value { mutedAt = Date() }
        fanout.setMuted(value)
        guard isRunning else { return }
        if value {
            discardSegment()
        } else if !ending {
            beginSegment()
        }
    }

    static var headphonesConnected: Bool {
        let ports: [AVAudioSession.Port] = [.headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .usbAudio]
        return AVAudioSession.sharedInstance().currentRoute.outputs.contains { ports.contains($0.portType) }
    }

    // MARK: - Cümle döngüsü

    private func beginSegment() {
        task?.cancel()
        request?.endAudio()
        segmentID += 1
        let id = segmentID
        lastText = ""
        liveFinal = nil
        lastChange = Date()
        segmentStart = Date()
        ending = false
        partial = ""
        emittedWords = 0

        guard let lang = current, let recognizer = recognizers[lang.id] else { return }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        currentOnDevice = useOnDevice(lang, recognizer)
        request.requiresOnDeviceRecognition = currentOnDevice
        self.request = request
        task = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let confidence = Self.averageConfidence(result)
            let errorText = error?.localizedDescription
            Task { @MainActor in
                self?.handleLive(segment: id, text: text, isFinal: isFinal, confidence: confidence, errorText: errorText)
            }
        }
        fanout.setRequest(muted ? nil : request, record: languages.count > 1)
    }

    private nonisolated static func averageConfidence(_ result: SFSpeechRecognitionResult?) -> Float {
        guard let segments = result?.bestTranscription.segments, !segments.isEmpty else { return 0 }
        return segments.map(\.confidence).reduce(0, +) / Float(segments.count)
    }

    private func handleLive(segment: Int, text: String?, isFinal: Bool, confidence: Float, errorText: String?) {
        guard segment == segmentID, isRunning else { return }
        let failed = errorText != nil
        if let text, !text.isEmpty, text != lastText {
            lastText = text
            lastChange = Date()
            partial = text
            partialLanguage = current
            failures = 0
            errorMessage = nil
        }
        if (isFinal || failed) && liveFinal == nil {
            liveFinal = (lastText, isFinal ? confidence : 0)
        }
        // TV modu: tanıma kendiliğinden bittiyse (süre sınırı, ağ) kalanı gönder ve hemen yeniden başla
        if streaming && (isFinal || failed) && !lastText.isEmpty && !muted, let lang = current {
            let words = lastText.split(separator: " ").map(String.init)
            if words.count > emittedWords {
                onSegment?(Segment(language: lang, text: words[emittedWords...].joined(separator: " ")))
            }
            beginSegment()
            return
        }
        // Cümle ortasında değil, daha hiçbir şey anlaşılmadan hata: tanıma yolunu değiştirip yeniden başla
        if failed && !ending && lastText.isEmpty {
            failures += 1
            if currentOnDevice, let lang = current {
                serverFor.insert(lang.id)
            } else if failures >= 3, let errorText {
                errorMessage = "Konuşma tanınamıyor: \(errorText)"
            }
            let id = segmentID
            let delay = failures >= 3 ? 1500 : 300
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(delay))
                guard let self, self.segmentID == id, self.isRunning, !self.muted, !self.ending else { return }
                self.beginSegment()
            }
        }
    }

    private func tick() {
        let meter = fanout.meter()
        level = isRunning ? meter.level : 0
        // Güvence: sesli okuma bitiş sinyali gelmese bile mikrofon en fazla 15 sn susturulmuş kalır
        if isRunning && muted && Date().timeIntervalSince(mutedAt) > 15 {
            setMuted(false)
            return
        }
        guard isRunning, !muted, !ending else { return }
        let now = Date()
        if streaming {
            streamTick(now)
            return
        }
        if !lastText.isEmpty && now.timeIntervalSince(lastChange) >= pauseToFinish {
            finishSegment()
        } else if lastText.isEmpty && meter.voiceSeconds >= 0.6 && meter.sinceVoice >= pauseToFinish {
            // Ses geldi ve durdu ama bu dilde hiçbir kelime çıkmadı: büyük ihtimalle diğer dil konuşuldu.
            // Cümleyi bitir; kayıt diğer dilde tanınacak.
            finishSegment()
        } else if now.timeIntervalSince(segmentStart) > 45 {
            if lastText.isEmpty { beginSegment() } else { finishSegment() }
        }
    }

    /// TV modu: tanıma hiç kesilmez. Kesinleşmiş kelimeler (son birkaç kelime hariç, iPhone onları hâlâ
    /// düzeltebilir) birkaç kelimelik gruplar hâlinde çeviriye gönderilir; böylece hiçbir kelime kaybolmaz.
    private func streamTick(_ now: Date) {
        guard let lang = current else { return }
        let words = lastText.split(separator: " ").map(String.init)
        let quiet = now.timeIntervalSince(lastChange) >= 0.9
        let age = now.timeIntervalSince(segmentStart)
        // Sessizlikte bütün kelimeler kesindir; konuşma sürerken son 3 kelime beklemede kalır
        let stable = quiet ? words.count : max(0, words.count - 3)
        let fresh = stable - emittedWords
        if fresh >= 7 || (quiet && fresh > 0) {
            let chunk = words[emittedWords..<stable].joined(separator: " ")
            emittedWords = stable
            onSegment?(Segment(language: lang, text: chunk))
        }
        // Apple'ın tanıma süresi sınırına gelmeden akışı yenile: tercihen sessiz bir anda, en geç 55 sn'de
        if (age > 40 && quiet) || age > 55 {
            if words.count > emittedWords {
                let rest = words[emittedWords...].joined(separator: " ")
                emittedWords = words.count
                onSegment?(Segment(language: lang, text: rest))
            }
            beginSegment()
        }
    }

    private func discardSegment() {
        fanout.setRequest(nil, record: false)
        task?.cancel()
        checkTask?.cancel()
        request?.endAudio()
        segmentID += 1
        partial = ""
        ending = false
    }

    private func finishSegment() {
        guard let lang = current else { return }
        ending = true
        let recording = fanout.takeRecording()
        fanout.setRequest(nil, record: false)
        request?.endAudio()
        let id = segmentID

        Task { [weak self] in
            guard let self else { return }
            // Canlı tanımanın son sonucunu bekle (en çok 2 sn)
            var live = self.liveFinal
            var waited = 0
            while live == nil && waited < 40 && self.segmentID == id {
                try? await Task.sleep(for: .milliseconds(50))
                waited += 1
                live = self.liveFinal
            }
            guard self.segmentID == id, self.isRunning else { return }
            let liveText = (live?.text ?? self.lastText).trimmingCharacters(in: .whitespacesAndNewlines)
            var best = (lang: lang, text: liveText, score: Self.score(liveText, lang: lang, confidence: live?.confidence ?? 0))

            // Diğer dil olabilir mi? Olabilirse aynı kaydı diğer dilde de tanı.
            if let other = self.languages.first(where: { $0.id != lang.id }), !recording.isEmpty,
               Self.mightBe(other, text: liveText, current: lang, score: best.score) {
                if let alt = await self.recognize(recording, in: other), self.segmentID == id {
                    let altText = alt.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    let altScore = Self.score(altText, lang: other, confidence: alt.confidence)
                    if !altText.isEmpty && altScore > best.score {
                        best = (other, altText, altScore)
                    }
                }
            }

            // Ek güvence: metin açıkça diğer dildeyse (ör. "Hello how are you") o dil sayılır
            if best.lang.id == lang.id, let other = self.languages.first(where: { $0.id != lang.id }),
               Self.clearly(other, text: best.text, over: lang) {
                best = (other, best.text, best.score)
            }

            guard self.segmentID == id, self.isRunning else { return }
            // Hiçbir dilde sonuç çıkmadıysa ve telefon içi tanıma kullanılıyorsa, sonraki cümlede Apple'ın hizmetine geç
            if best.text.isEmpty && self.currentOnDevice {
                self.serverFor.insert(lang.id)
            }
            self.task?.cancel()
            self.partial = ""
            if !best.text.isEmpty {
                self.current = best.lang
                self.onSegment?(Segment(language: best.lang, text: best.text))
            }
            if self.isRunning && !self.muted && self.segmentID == id {
                self.beginSegment()
            } else {
                self.ending = false
            }
        }
    }

    /// Kaydedilmiş sesi verilen dilde tanır (en çok 5 sn bekler).
    private func recognize(_ buffers: [AVAudioPCMBuffer], in lang: AppLanguage) async -> (text: String, confidence: Float)? {
        guard let recognizer = recognizers[lang.id] else { return nil }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = false
        request.addsPunctuation = true
        request.requiresOnDeviceRecognition = useOnDevice(lang, recognizer)

        return await withCheckedContinuation { continuation in
            let once = OnceResult { continuation.resume(returning: $0) }
            checkTask = recognizer.recognitionTask(with: request) { @Sendable result, error in
                if let result, result.isFinal {
                    once.resolve((result.bestTranscription.formattedString, Self.averageConfidence(result)))
                } else if error != nil {
                    once.resolve(nil)
                }
            }
            buffers.forEach { request.append($0) }
            request.endAudio()
            Task {
                try? await Task.sleep(for: .seconds(5))
                once.resolve(nil)
            }
        }
    }

    /// Tanıma güveni + metnin dil analizi (0…1)
    private nonisolated static func score(_ text: String, lang: AppLanguage, confidence: Float) -> Double {
        guard !text.isEmpty else { return 0 }
        let nl = NLLanguageRecognizer()
        nl.processString(text)
        let languageScore = nl.languageHypotheses(withMaximum: 10)[NLLanguage(rawValue: lang.id)] ?? 0
        return confidence > 0 ? Double(confidence) * 0.6 + languageScore * 0.4 : languageScore
    }

    /// Metin belirgin biçimde diğer dildeyse true (kısa metinlerde temkinli).
    private nonisolated static func clearly(_ other: AppLanguage, text: String, over current: AppLanguage) -> Bool {
        guard text.split(separator: " ").count >= 2 else { return false }
        let nl = NLLanguageRecognizer()
        nl.processString(text)
        let hyps = nl.languageHypotheses(withMaximum: 10)
        let o = hyps[NLLanguage(rawValue: other.id)] ?? 0
        let c = hyps[NLLanguage(rawValue: current.id)] ?? 0
        return o >= 0.7 && o > c * 2
    }

    /// Canlı sonuç zayıfsa ya da metin diğer dile benziyorsa diğer dilde de denenmeli.
    private nonisolated static func mightBe(_ other: AppLanguage, text: String, current: AppLanguage, score: Double) -> Bool {
        guard !text.isEmpty else { return true }
        if score < 0.6 { return true }
        let nl = NLLanguageRecognizer()
        nl.processString(text)
        let hyps = nl.languageHypotheses(withMaximum: 10)
        return (hyps[NLLanguage(rawValue: other.id)] ?? 0) > (hyps[NLLanguage(rawValue: current.id)] ?? 0)
    }
}
