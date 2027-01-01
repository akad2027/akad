// Talk & Translate · v0.15
// Sıralı çeviri kuyruğu: istenen her dil çiftini iPhone'un çeviri motoruyla tek tek çevirir.
// Kullanım: görünümde  .translationTask(translator.config) { await translator.run($0) }
import SwiftUI
import Translation

@MainActor
final class Translator: ObservableObject {
    @Published var config: TranslationSession.Configuration?
    /// Son başarısız çevirinin hata açıklaması (ekranda göstermek için)
    @Published private(set) var lastError: String?

    private struct Job {
        let text: String
        let source: Locale.Language?   // nil: kaynak dili iPhone kendisi algılar
        let target: Locale.Language
        let done: (String?) -> Void
    }

    private var queue: [Job] = []
    private var current: Job?

    /// Metni çevirir. Dil paketi yoksa iPhone indirme onayı ister. Başarısızsa nil döner.
    func translate(_ text: String, from source: AppLanguage, to target: AppLanguage) async -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if source.id == target.id { return trimmed }
        // Sektör sözlüğü: terimleri istenen karşılıklarıyla değiştir
        let prepared = GlossaryStore.shared.apply(trimmed, from: source.id, to: target.id)
        return await withCheckedContinuation { continuation in
            queue.append(Job(text: prepared, source: source.language, target: target.language) {
                continuation.resume(returning: $0)
            })
            pump()
        }
    }

    /// Kaynak dili bilinmeyen metni (fotoğraf, belge) çevirir; dili iPhone'un çeviri motoru algılar.
    func translateDetectingSource(_ text: String, to target: AppLanguage) async -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return await withCheckedContinuation { continuation in
            queue.append(Job(text: trimmed, source: nil, target: target.language) {
                continuation.resume(returning: $0)
            })
            pump()
        }
    }

    /// Bekleyen işleri iptal eder.
    func cancelAll() {
        let pending = (current.map { [$0] } ?? []) + queue
        current = nil
        queue.removeAll()
        pending.forEach { $0.done(nil) }
    }

    private func pump() {
        guard current == nil, !queue.isEmpty else { return }
        let job = queue.removeFirst()
        current = job
        if let config, config.source == job.source, config.target == job.target {
            self.config?.invalidate()
        } else {
            config = TranslationSession.Configuration(source: job.source, target: job.target)
        }
    }

    func run(_ session: TranslationSession) async {
        guard let job = current else { return }
        var text: String?
        do {
            text = try await session.translate(job.text).targetText
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        current = nil
        job.done(text)
        pump()
    }
}
