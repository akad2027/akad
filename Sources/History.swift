// Talk & Translate · v0.19
// Konuşma geçmişi: her konuşma yazılı olarak (orijinal + çeviri) yalnızca telefonda, şifreli dosya korumasıyla saklanır.
// Metin ya da PDF olarak WhatsApp, Mail, Dosyalar… ile paylaşılabilir.
import Foundation
import UIKit
import LocalAuthentication

struct TranscriptLine: Codable, Identifiable, Hashable {
    var id = UUID()
    var time = Date()
    var speaker: String
    var langID: String
    var original: String
    var translated: String?
    var translatedLangID: String?
}

struct Transcript: Codable, Identifiable, Hashable {
    enum Mode: String, Codable {
        case talk, listen, meeting, message, remote
        var title: String {
            switch self {
            case .talk: return "Konuşma"
            case .listen: return "Dinleme"
            case .meeting: return "Toplantı"
            case .message: return "Sesli mesaj"
            case .remote: return "Uzaktan görüşme"
            }
        }
        var icon: String {
            switch self {
            case .talk: return "person.2.wave.2.fill"
            case .listen: return "ear.fill"
            case .meeting: return "person.3.fill"
            case .message: return "waveform"
            case .remote: return "globe"
            }
        }
    }

    var id = UUID()
    var mode: Mode
    var startedAt = Date()
    var endedAt = Date()
    var languageIDs: [String]
    var lines: [TranscriptLine] = []

    var languagesText: String {
        languageIDs.map { AppLanguage.find($0).name }.joined(separator: " ↔ ")
    }

    var flagsText: String {
        languageIDs.map { AppLanguage.find($0).flag }.joined(separator: " ")
    }

    var dateText: String {
        startedAt.formatted(date: .long, time: .shortened)
    }

    var durationText: String {
        let minutes = max(1, Int(endedAt.timeIntervalSince(startedAt) / 60))
        return "\(minutes) dk"
    }

    /// WhatsApp'a yapıştırılabilir düz metin
    var plainText: String {
        var out = "Talk & Translate · \(mode.title)\n\(dateText) · \(languagesText)\n"
        for line in lines {
            let from = AppLanguage.find(line.langID)
            out += "\n[\(line.time.formatted(date: .omitted, time: .shortened))] \(from.flag) \(line.speaker): \(line.original)"
            if let translated = line.translated, let to = line.translatedLangID {
                out += "\n    \(AppLanguage.find(to).flag) \(translated)"
            }
        }
        return out + "\n"
    }

    var fileBaseName: String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd-HHmm"
        return "\(mode.title.replacingOccurrences(of: " ", with: "-"))-\(f.string(from: startedAt))"
    }
}

// MARK: - Depolama

@MainActor
final class HistoryStore: ObservableObject {
    static let shared = HistoryStore()

    @Published private(set) var items: [Transcript] = []

    static var enabled: Bool {
        UserDefaults.standard.object(forKey: "historyEnabled") as? Bool ?? true
    }

    private let folder: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("History", isDirectory: true)
    }()

    private init() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        load()
    }

    func load() {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONDecoder()
        items = files.filter { $0.pathExtension == "json" }
            .compactMap { try? decoder.decode(Transcript.self, from: Data(contentsOf: $0)) }
            .sorted { $0.startedAt > $1.startedAt }
    }

    func save(_ transcript: Transcript) {
        guard !transcript.lines.isEmpty else { return }
        let url = folder.appendingPathComponent(transcript.id.uuidString + ".json")
        if let data = try? JSONEncoder().encode(transcript) {
            // Telefon kilitliyken okunamaz
            try? data.write(to: url, options: [.atomic, .completeFileProtection])
        }
        if let i = items.firstIndex(where: { $0.id == transcript.id }) {
            items[i] = transcript
        } else {
            items.insert(transcript, at: 0)
        }
    }

    func delete(_ id: UUID) {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(id.uuidString + ".json"))
        items.removeAll { $0.id == id }
    }

    func deleteAll() {
        items.map(\.id).forEach(delete)
    }
}

// MARK: - Bir konuşmayı kaydeden yardımcı

@MainActor
final class TranscriptRecorder: ObservableObject {
    @Published private(set) var transcript = Transcript(mode: .talk, languageIDs: [])
    private var started = false

    var isRecording: Bool { HistoryStore.enabled }
    var hasLines: Bool { !transcript.lines.isEmpty }

    func begin(mode: Transcript.Mode, languages: [AppLanguage]) {
        guard !started else { return }
        started = true
        transcript = Transcript(mode: mode, languageIDs: languages.map(\.id))
    }

    func add(speaker: String, from: AppLanguage, original: String, translated: String?, to: AppLanguage?) {
        guard HistoryStore.enabled, !original.isEmpty else { return }
        transcript.lines.append(TranscriptLine(speaker: speaker, langID: from.id, original: original,
                                               translated: translated, translatedLangID: to?.id))
        if !transcript.languageIDs.contains(from.id) { transcript.languageIDs.append(from.id) }
        transcript.endedAt = Date()
        HistoryStore.shared.save(transcript)   // her cümlede kaydeder; uygulama kapansa da kaybolmaz
    }

    func discard() {
        HistoryStore.shared.delete(transcript.id)
        transcript.lines = []
    }
}

// MARK: - PDF

enum TranscriptPDF {
    static func make(_ transcript: Transcript) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(transcript.fileBaseName + ".pdf")
        let page = CGRect(x: 0, y: 0, width: 595, height: 842)   // A4
        let margin: CGFloat = 48
        let width = page.width - margin * 2
        let renderer = UIGraphicsPDFRenderer(bounds: page)

        let title: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 20, weight: .heavy),
                                                    .foregroundColor: UIColor(red: 0.06, green: 0.09, blue: 0.16, alpha: 1)]
        let meta: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 10.5),
                                                   .foregroundColor: UIColor(red: 0.39, green: 0.45, blue: 0.55, alpha: 1)]
        let speaker: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 9.5, weight: .bold),
                                                      .foregroundColor: UIColor(red: 0.11, green: 0.31, blue: 0.85, alpha: 1)]
        let original: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 11),
                                                       .foregroundColor: UIColor(red: 0.28, green: 0.33, blue: 0.41, alpha: 1)]
        let translated: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 12.5, weight: .semibold),
                                                         .foregroundColor: UIColor(red: 0.06, green: 0.09, blue: 0.16, alpha: 1)]

        try renderer.writePDF(to: url) { context in
            var y: CGFloat = 0
            var pageNumber = 0

            func newPage() {
                context.beginPage()
                pageNumber += 1
                y = margin
                let footer = NSAttributedString(string: "Talk & Translate · \(pageNumber)", attributes: meta)
                footer.draw(at: CGPoint(x: margin, y: page.height - margin + 16))
            }

            func draw(_ text: String, _ attrs: [NSAttributedString.Key: Any], after: CGFloat) {
                let string = NSAttributedString(string: text, attributes: attrs)
                let height = ceil(string.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                                                      options: [.usesLineFragmentOrigin, .usesFontLeading],
                                                      context: nil).height)
                if y + height > page.height - margin { newPage() }
                string.draw(with: CGRect(x: margin, y: y, width: width, height: height),
                            options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
                y += height + after
            }

            newPage()
            draw("\(transcript.mode.title) tutanağı", title, after: 4)
            draw("\(transcript.dateText) · \(transcript.languagesText) · \(transcript.durationText) · \(transcript.lines.count) cümle",
                 meta, after: 18)

            for line in transcript.lines {
                let from = AppLanguage.find(line.langID)
                draw("\(line.time.formatted(date: .omitted, time: .shortened))  ·  \(line.speaker) (\(from.name))", speaker, after: 2)
                draw(line.original, original, after: 2)
                if let t = line.translated, let to = line.translatedLangID {
                    draw("\(AppLanguage.find(to).name): \(t)", translated, after: 12)
                } else {
                    y += 10
                }
            }
        }
        return url
    }
}

// MARK: - Face ID kilidi

enum HistoryLock {
    static var enabled: Bool { UserDefaults.standard.bool(forKey: "historyLock") }

    /// Face ID / Touch ID / telefon şifresiyle doğrular.
    static func unlock() async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return true }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication,
                                                  localizedReason: "Konuşma geçmişini açmak için")) ?? false
    }
}
