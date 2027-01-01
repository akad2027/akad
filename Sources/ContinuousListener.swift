// Talk & Translate · v0.7
// Düğmesiz, sürekli dinleme. Konuşmanın bitişini kendisi anlar; iki dil verilirse hangisinin
// konuşulduğunu da kendisi seçer. Gürültü ve yankı azaltma iPhone'un yerleşik ses işlemesiyle yapılır.
import Foundation
import AVFoundation
import Speech
import NaturalLanguage

/// Mikrofon seslerini o anki tanıma isteklerine dağıtır (ses iş parçacığında çalışır).
private final class BufferFanout: @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [SFSpeechAudioBufferRecognitionRequest] = []
    private var muted = false

    func set(_ new: [SFSpeechAudioBufferRecognitionRequest]) {
        lock.lock(); requests = new; lock.unlock()
    }

    func setMuted(_ value: Bool) {
        lock.lock(); muted = value; lock.unlock()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        let targets = muted ? [] : requests
        lock.unlock()
        targets.forEach { $0.append(buffer) }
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

    /// Bir cümle bittiğinde çağrılır.
    var onSegment: ((Segment) -> Void)?

    /// Bu kadar saniye yeni kelime gelmezse cümle bitmiş sayılır.
    var pauseToFinish: TimeInterval = 1.1

    private let engine = AVAudioEngine()
    private let fanout = BufferFanout()
    private var languages: [AppLanguage] = []
    private var recognizers: [String: SFSpeechRecognizer] = [:]
    private var requests: [String: SFSpeechAudioBufferRecognitionRequest] = [:]
    private var tasks: [String: SFSpeechRecognitionTask] = [:]
    private var partials: [String: String] = [:]
    private var finals: [String: (text: String, confidence: Float)] = [:]
    private var segmentID = 0
    private var lastChange = Date()
    private var segmentStart = Date()
    private var ending = false
    private var muted = false
    private var preferred: String?
    private var watchdog: Task<Void, Never>?

    // MARK: - Başlat / durdur

    func start(languages: [AppLanguage]) {
        stop()
        errorMessage = nil
        self.languages = languages
        recognizers = [:]
        for lang in languages {
            if let r = SFSpeechRecognizer(locale: Locale(identifier: lang.locale)), r.isAvailable {
                recognizers[lang.id] = r
            }
        }
        guard !recognizers.isEmpty else {
            errorMessage = "Bu dil için konuşma tanıma şu an kullanılamıyor."
            return
        }
        preferred = languages.first?.id

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default,
                                    options: [.defaultToSpeaker, .allowBluetoothA2DP])
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let input = engine.inputNode
            // Hoparlörden çalarken yankı ve gürültü azaltma; kulaklıkta gerek yok.
            try? input.setVoiceProcessingEnabled(!Self.headphonesConnected)
            let format = input.outputFormat(forBus: 0)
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
        fanout.set([])
        tasks.values.forEach { $0.cancel() }
        requests.values.forEach { $0.endAudio() }
        tasks = [:]
        requests = [:]
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        isRunning = false
        partial = ""
        partialLanguage = nil
        ending = false
    }

    /// Telefon konuşurken kendi sesini yeniden çevirmesin diye dinlemeyi susturur.
    func setMuted(_ value: Bool) {
        guard value != muted else { return }
        muted = value
        fanout.setMuted(value)
        guard isRunning else { return }
        if value {
            // yarım kalan cümleyi at
            discardSegment()
        } else {
            beginSegment()
        }
    }

    static var headphonesConnected: Bool {
        let ports: [AVAudioSession.Port] = [.headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .usbAudio]
        return AVAudioSession.sharedInstance().currentRoute.outputs.contains { ports.contains($0.portType) }
    }

    // MARK: - Cümle döngüsü

    private func beginSegment() {
        tasks.values.forEach { $0.cancel() }
        tasks = [:]
        requests = [:]
        partials = [:]
        finals = [:]
        ending = false
        segmentID += 1
        let id = segmentID
        lastChange = Date()
        segmentStart = Date()
        partial = ""

        var newRequests: [SFSpeechAudioBufferRecognitionRequest] = []
        for lang in languages {
            guard let recognizer = recognizers[lang.id] else { continue }
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.addsPunctuation = true
            if recognizer.supportsOnDeviceRecognition {
                request.requiresOnDeviceRecognition = true
            }
            requests[lang.id] = request
            newRequests.append(request)
            let langID = lang.id
            tasks[lang.id] = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
                let text = result?.bestTranscription.formattedString
                let isFinal = result?.isFinal ?? false
                let confidence: Float = {
                    guard let segments = result?.bestTranscription.segments, !segments.isEmpty else { return 0 }
                    return segments.map(\.confidence).reduce(0, +) / Float(segments.count)
                }()
                let failed = error != nil && result == nil
                Task { @MainActor in
                    self?.handle(langID: langID, segment: id, text: text, isFinal: isFinal,
                                 confidence: confidence, failed: failed)
                }
            }
        }
        fanout.set(muted ? [] : newRequests)
    }

    private func handle(langID: String, segment: Int, text: String?, isFinal: Bool, confidence: Float, failed: Bool) {
        guard segment == segmentID, isRunning else { return }
        if let text, !text.isEmpty {
            if partials[langID] != text {
                partials[langID] = text
                lastChange = Date()
            }
            if langID == (preferred ?? langID) || partials.count == 1 {
                partial = text
                partialLanguage = languages.first { $0.id == langID }
            }
        }
        if isFinal || failed {
            finals[langID] = (partials[langID] ?? "", isFinal ? confidence : 0)
            if ending && finals.count >= requests.count { complete() }
        }
    }

    private func tick() {
        guard isRunning, !muted, !ending else { return }
        let hasText = partials.values.contains { !$0.isEmpty }
        let now = Date()
        if hasText && now.timeIntervalSince(lastChange) >= pauseToFinish {
            finishSegment()
        } else if now.timeIntervalSince(segmentStart) > 45 {
            // tanıma isteklerinin süre sınırına takılmamak için yenile
            if hasText { finishSegment() } else { beginSegment() }
        }
    }

    private func finishSegment() {
        ending = true
        fanout.set([])
        requests.values.forEach { $0.endAudio() }
        let id = segmentID
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, self.segmentID == id, self.ending else { return }
            self.complete()
        }
    }

    private func discardSegment() {
        fanout.set([])
        tasks.values.forEach { $0.cancel() }
        tasks = [:]
        requests = [:]
        partials = [:]
        partial = ""
        segmentID += 1
        ending = false
    }

    private func complete() {
        guard ending else { return }
        ending = false
        let best = pickBest()
        tasks.values.forEach { $0.cancel() }
        if let best {
            preferred = best.language.id
            onSegment?(best)
        }
        partial = ""
        if isRunning && !muted { beginSegment() }
    }

    /// İki dil dinleniyorsa en güvenilir sonucu seçer: tanıma güveni + metnin dil analizi.
    private func pickBest() -> Segment? {
        var best: (score: Double, segment: Segment)?
        for lang in languages {
            let text = (finals[lang.id]?.text).flatMap { $0.isEmpty ? nil : $0 } ?? partials[lang.id] ?? ""
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let confidence = Double(finals[lang.id]?.confidence ?? 0)
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(trimmed)
            let hypotheses = recognizer.languageHypotheses(withMaximum: 10)
            let languageScore = hypotheses[NLLanguage(rawValue: lang.id)] ?? 0
            let score = confidence * 0.6 + languageScore * 0.4 + (lang.id == preferred ? 0.02 : 0)
            if best == nil || score > best!.score {
                best = (score, Segment(language: lang, text: trimmed))
            }
        }
        return best?.segment
    }
}
