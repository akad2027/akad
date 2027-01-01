// Talk & Translate · v0.13
// iPhone'un yerleşik sesli okuma motoru (ücretsiz).
import Foundation
import AVFoundation

@MainActor
final class Speaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published var enabled = true
    @Published private(set) var isSpeaking = false
    /// Okuma bittiğinde (ya da durdurulduğunda) çağrılır.
    var onFinish: (() -> Void)?

    private let synthesizer = AVSpeechSynthesizer()
    /// Şu an okunan cümle; bitiş sinyali yalnızca bunun için sayılır
    private var currentUtterance: AVSpeechUtterance?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// slow: anlaşılmayan cümleyi yavaş okumak için (Repeat düğmesine basılı tutunca)
    func speak(_ text: String, languageCode: String, slow: Bool = false) {
        guard enabled, !text.isEmpty else { return }
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: languageCode)
        utterance.rate = slow ? AVSpeechUtteranceDefaultSpeechRate * 0.72 : AVSpeechUtteranceDefaultSpeechRate
        isSpeaking = true
        currentUtterance = utterance
        synthesizer.speak(utterance)
    }

    func stop() {
        let wasSpeaking = isSpeaking
        currentUtterance = nil
        synthesizer.stopSpeaking(at: .immediate)
        if wasSpeaking {
            isSpeaking = false
            onFinish?()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finished(id) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finished(id) }
    }

    /// Yalnızca şu an okunan cümle bittiğinde "bitti" der (önceki, yarıda kesilen cümleninki sayılmaz).
    private func finished(_ id: ObjectIdentifier) {
        guard let current = currentUtterance, ObjectIdentifier(current) == id else { return }
        currentUtterance = nil
        isSpeaking = false
        onFinish?()
    }
}
