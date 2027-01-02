// Talk & Translate · v0.17
// Sesli mesaj dosyaları: WhatsApp .opus çözme, yazıya dökme, çeviriyi ses dosyası yapma, oynatma.
import Foundation
import AVFoundation
import Speech
import SwiftOGG

enum AudioToolError: LocalizedError {
    case unreadable
    case recognizerUnavailable
    case nothingHeard
    case voiceFailed

    var errorDescription: String? {
        switch self {
        case .unreadable: return "Bu ses dosyası açılamadı."
        case .recognizerUnavailable: return "Bu dil için konuşma tanıma şu an kullanılamıyor."
        case .nothingHeard: return "Mesajda anlaşılır bir konuşma bulunamadı. Mesajın dilini doğru seçtiğinizden emin olun."
        case .voiceFailed: return "Sesli cevap dosyası oluşturulamadı."
        }
    }
}

// MARK: - Gelen dosyayı oynatılabilir hale getirme

enum AudioImporter {
    /// Gelen dosyayı uygulamanın geçici klasörüne alır. .opus / .ogg ise .m4a'ya çevirir.
    static func prepare(_ source: URL) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            let scoped = source.startAccessingSecurityScopedResource()
            defer { if scoped { source.stopAccessingSecurityScopedResource() } }

            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("messages", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let name = UUID().uuidString
            let ext = source.pathExtension.lowercased()

            if ext == "opus" || ext == "ogg" || ext == "oga" {
                let dest = folder.appendingPathComponent(name + ".m4a")
                do {
                    try OGGConverter.convertOpusOGGToM4aFile(src: source, dest: dest)
                } catch {
                    throw AudioToolError.unreadable
                }
                return dest
            }

            let dest = folder.appendingPathComponent(name + "." + (ext.isEmpty ? "m4a" : ext))
            try FileManager.default.copyItem(at: source, to: dest)
            guard (try? AVAudioFile(forReading: dest)) != nil else { throw AudioToolError.unreadable }
            return dest
        }.value
    }
}

// MARK: - Dosyayı yazıya dökme

/// Tek seferlik devam (continuation) güvenliği için küçük kutu.
private final class OnceBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false
    private let finish: (Result<T, Error>) -> Void
    init(_ finish: @escaping (Result<T, Error>) -> Void) { self.finish = finish }
    func resolve(_ result: Result<T, Error>) {
        lock.lock()
        let first = !done
        done = true
        lock.unlock()
        if first { finish(result) }
    }
}

@MainActor
final class FileTranscriber {
    struct Transcript {
        let text: String
        let confidence: Float
    }

    private var recognizer: SFSpeechRecognizer?
    private var task: SFSpeechRecognitionTask?

    func transcribe(_ url: URL, localeID: String) async throws -> String {
        try await transcribeScored(url, localeID: localeID).text
    }

    /// Önce telefonda tanımayı dener; olmazsa bir kez de Apple'ın tanıma hizmetiyle dener (ücretsiz).
    func transcribeScored(_ url: URL, localeID: String) async throws -> Transcript {
        do {
            return try await run(url, localeID: localeID, onDevice: true)
        } catch AudioToolError.recognizerUnavailable {
            throw AudioToolError.recognizerUnavailable
        } catch {
            return try await run(url, localeID: localeID, onDevice: false)
        }
    }

    private func run(_ url: URL, localeID: String, onDevice: Bool) async throws -> Transcript {
        cancel()
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeID)),
              recognizer.isAvailable else {
            throw AudioToolError.recognizerUnavailable
        }
        self.recognizer = recognizer

        let request = SFSpeechURLRecognitionRequest(url: url)
        request.shouldReportPartialResults = false
        request.addsPunctuation = true
        if onDevice && recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }

        return try await withCheckedThrowingContinuation { continuation in
            let box = OnceBox<Transcript> { continuation.resume(with: $0) }
            task = recognizer.recognitionTask(with: request) { result, error in
                if let result, result.isFinal {
                    let text = result.bestTranscription.formattedString
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    let segments = result.bestTranscription.segments
                    let confidence = segments.isEmpty ? 0 : segments.map(\.confidence).reduce(0, +) / Float(segments.count)
                    box.resolve(text.isEmpty ? .failure(AudioToolError.nothingHeard)
                                             : .success(Transcript(text: text, confidence: confidence)))
                } else if error != nil {
                    box.resolve(.failure(AudioToolError.nothingHeard))
                }
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }
}

// MARK: - Çeviriyi sesli mesaj dosyası yapma

private final class VoiceFileWriter: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var file: AVAudioFile?
    private var failed = false
    let url: URL
    var onFinish: ((Result<URL, Error>) -> Void)?

    init(url: URL) { self.url = url }

    func append(_ buffer: AVAudioBuffer) {
        guard let pcm = buffer as? AVAudioPCMBuffer else { return }
        if pcm.frameLength == 0 {
            finish()
            return
        }
        lock.lock()
        defer { lock.unlock() }
        guard !failed else { return }
        do {
            if file == nil {
                let settings: [String: Any] = [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: pcm.format.sampleRate,
                    AVNumberOfChannelsKey: pcm.format.channelCount
                ]
                file = try AVAudioFile(forWriting: url, settings: settings,
                                       commonFormat: pcm.format.commonFormat,
                                       interleaved: pcm.format.isInterleaved)
            }
            try file?.write(from: pcm)
        } catch {
            failed = true
        }
    }

    func finish() {
        lock.lock()
        let hadFile = file != nil
        let ok = hadFile && !failed
        file = nil            // dosyayı kapatır
        let callback = onFinish
        onFinish = nil
        lock.unlock()
        callback?(ok ? .success(url) : .failure(AudioToolError.voiceFailed))
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        // Son ses parçaları yazılabilsin diye kısa bekleme; boş parça daha önce geldiyse zaten bitmiştir.
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.6) { [self] in finish() }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        finish()
    }
}

@MainActor
final class VoiceFileMaker {
    private let synthesizer = AVSpeechSynthesizer()
    private var writer: VoiceFileWriter?

    /// Metni verilen dilde seslendirip .m4a dosyası olarak kaydeder.
    func make(text: String, localeID: String, fileName: String) async throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("replies", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(fileName + ".m4a")
        try? FileManager.default.removeItem(at: url)

        let writer = VoiceFileWriter(url: url)
        self.writer = writer
        synthesizer.delegate = writer

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: localeID)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate

        let result: URL = try await withCheckedThrowingContinuation { continuation in
            let box = OnceBox<URL> { continuation.resume(with: $0) }
            writer.onFinish = { box.resolve($0) }
            synthesizer.write(utterance) { buffer in
                writer.append(buffer)
            }
            // Güvenlik: motor hiç bitiş bildirmezse 90 sn sonra bırak.
            DispatchQueue.main.asyncAfter(deadline: .now() + 90) {
                box.resolve(.failure(AudioToolError.voiceFailed))
            }
        }
        self.writer = nil
        return result
    }
}

// MARK: - Oynatıcı

@MainActor
final class AudioPlayerModel: NSObject, ObservableObject, AVAudioPlayerDelegate {
    @Published private(set) var isPlaying = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var duration: TimeInterval = 0

    private var player: AVAudioPlayer?
    private var ticker: Task<Void, Never>?

    func load(_ url: URL) {
        stop()
        player = try? AVAudioPlayer(contentsOf: url)
        player?.delegate = self
        player?.prepareToPlay()
        duration = player?.duration ?? 0
        progress = 0
    }

    func toggle() {
        guard let player else { return }
        if player.isPlaying {
            player.pause()
            isPlaying = false
            ticker?.cancel()
        } else {
            try? AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try? AVAudioSession.sharedInstance().setActive(true)
            player.play()
            isPlaying = true
            startTicker()
        }
    }

    func stop() {
        player?.stop()
        player?.currentTime = 0
        isPlaying = false
        progress = 0
        ticker?.cancel()
    }

    private func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let player = self.player else { return }
                self.progress = player.duration > 0 ? player.currentTime / player.duration : 0
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.isPlaying = false
            self.progress = 0
            self.ticker?.cancel()
        }
    }
}

extension TimeInterval {
    /// 42 → "0:42"
    var clock: String {
        let total = Int(self.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
