// Talk & Translate · v0.17
// Uzaktan sesli tercüme: iki iPhone farklı şehirlerde/ülkelerde. Ses değil yalnızca yazı taşınır;
// Apple'ın geliştiricilere ücretsiz verdiği iCloud (CloudKit) altyapısı kullanılır, sunucu kiralanmaz.
// Metinler görüşme kodundan türetilen anahtarla şifrelenir; kodu bilmeyen okuyamaz.
import Foundation
import CloudKit
import CryptoKit

@MainActor
final class RemoteSession: ObservableObject {
    enum State: Equatable { case idle, starting, waiting, connected, failed(String) }

    struct Peer: Equatable {
        var id: String
        var name: String
        var langID: String
        var lastSeen: Date
        var language: AppLanguage { AppLanguage.find(langID) }
    }

    struct Incoming {
        let id: String
        let name: String
        let langID: String
        let text: String
        let time: Date
    }

    static let containerID = "iCloud.com.akadotomasyon.ceviri"
    private static let recordType = "RemoteMsg"

    @Published private(set) var state: State = .idle
    @Published private(set) var code = ""
    @Published private(set) var peer: Peer?

    var onMessage: ((Incoming) -> Void)?

    let myID = UUID().uuidString
    private var myName = ""
    private var myLang = "tr"
    private var room = ""
    private var key: SymmetricKey?
    private var seen: Set<CKRecord.ID> = []
    private var mine: [CKRecord.ID] = []
    private var since = Date()
    private var joinedAt = Date()
    private var poller: Task<Void, Never>?
    private lazy var database = CKContainer(identifier: Self.containerID).publicCloudDatabase

    var isActive: Bool { state != .idle }

    // MARK: - Başlat / katıl / bitir

    func start(name: String, langID: String) {
        let digits = String(format: "%06d", Int.random(in: 0...999_999))
        let letters = String((0..<4).map { _ in "ABCDEFGHJKLMNPRSTUVWXYZ23456789".randomElement()! })
        begin(code: "\(digits)-\(letters)", name: name, langID: langID)
    }

    /// Kod "483921-K7QX" biçiminde (boşluk ve tire olmadan yazılsa da olur).
    func join(code raw: String, name: String, langID: String) {
        let cleaned = raw.uppercased().filter { $0.isLetter || $0.isNumber }
        guard cleaned.count == 10, cleaned.prefix(6).allSatisfy(\.isNumber) else {
            state = .failed("Kod 6 rakam ve 4 harften oluşur, örneğin 483921-K7QX.")
            return
        }
        begin(code: "\(cleaned.prefix(6))-\(cleaned.suffix(4))", name: name, langID: langID)
    }

    func leave() {
        poller?.cancel()
        poller = nil
        let toDelete = mine
        let wasLive = state == .connected || state == .waiting
        let oldKey = key, oldRoom = room
        if wasLive || !toDelete.isEmpty {
            Task { [weak self] in
                guard let self else { return }
                if wasLive, let oldKey {
                    try? await self.postThrowing(kind: "bye", text: "", key: oldKey, room: oldRoom, track: false)
                }
                // Görüşme bitince kendi mesajlarımızı iCloud'dan sil
                try? await Task.sleep(for: .seconds(3))
                _ = try? await self.database.modifyRecords(saving: [], deleting: toDelete)
            }
        }
        mine = []
        seen = []
        peer = nil
        code = ""
        room = ""
        key = nil
        state = .idle
    }

    func send(text: String) {
        Task { await post(kind: "say", text: text) }
    }

    // MARK: - İç işler

    private func begin(code: String, name: String, langID: String) {
        leave()
        self.code = code
        myName = name
        myLang = langID
        room = String(code.prefix(6))
        let digest = SHA256.hash(data: Data("talktr:\(code)".utf8))
        key = SymmetricKey(data: Data(digest))
        since = Date().addingTimeInterval(-6 * 3600)
        joinedAt = Date()
        state = .starting

        Task {
            do {
                let status = try await CKContainer(identifier: Self.containerID).accountStatus()
                guard status == .available else {
                    state = .failed("Bu özellik için iPhone'da iCloud'a giriş yapılmış olmalı (Ayarlar → adınız → iCloud).")
                    return
                }
                try await postThrowing(kind: "hello", text: "")
                state = .waiting
                poller = Task { [weak self] in
                    while !Task.isCancelled {
                        await self?.poll()
                        try? await Task.sleep(for: .milliseconds(1500))
                    }
                }
            } catch {
                state = .failed(Self.describe(error))
            }
        }
    }

    private struct Payload: Codable {
        var kind: String
        var name: String
        var lang: String
        var text: String
    }

    private func post(kind: String, text: String) async {
        do {
            try await postThrowing(kind: kind, text: text)
        } catch {
            if state != .idle { state = .failed(Self.describe(error)) }
        }
    }

    private func postThrowing(kind: String, text: String) async throws {
        guard let key, !room.isEmpty else { return }
        try await postThrowing(kind: kind, text: text, key: key, room: room, track: true)
    }

    private func postThrowing(kind: String, text: String, key: SymmetricKey, room: String, track: Bool) async throws {
        let payload = Payload(kind: kind, name: myName, lang: myLang, text: text)
        let sealed = try AES.GCM.seal(JSONEncoder().encode(payload), using: key)
        guard let combined = sealed.combined else { return }
        let record = CKRecord(recordType: Self.recordType)
        record["room"] = room as CKRecordValue
        record["sender"] = myID as CKRecordValue
        record["payload"] = combined.base64EncodedString() as CKRecordValue
        record["sentAt"] = Date() as CKRecordValue
        let saved = try await database.save(record)
        if track {
            mine.append(saved.recordID)
            seen.insert(saved.recordID)
        }
    }

    private func poll() async {
        guard let key, !room.isEmpty else { return }
        // Saat farklarına karşı 30 sn geriden sorgula; aynı kaydı iki kez işlememek için "seen" kullanılır.
        let predicate = NSPredicate(format: "room == %@ AND sentAt > %@", room, since.addingTimeInterval(-30) as NSDate)
        let query = CKQuery(recordType: Self.recordType, predicate: predicate)
        query.sortDescriptors = [NSSortDescriptor(key: "sentAt", ascending: true)]
        do {
            let (results, _) = try await database.records(matching: query, resultsLimit: 100)
            for (id, result) in results {
                guard !seen.contains(id), case .success(let record) = result else { continue }
                seen.insert(id)
                let sentAt = record["sentAt"] as? Date ?? Date()
                if sentAt > since { since = sentAt }
                guard let sender = record["sender"] as? String, sender != myID,
                      let text = record["payload"] as? String,
                      let data = Data(base64Encoded: text),
                      let box = try? AES.GCM.SealedBox(combined: data),
                      let plain = try? AES.GCM.open(box, using: key),
                      let payload = try? JSONDecoder().decode(Payload.self, from: plain) else { continue }
                handle(payload, sender: sender, time: sentAt, recordID: id)
            }
        } catch {
            if case .failed = state { return }
            // Geçici ağ hatalarında sessizce tekrar dener
        }
    }

    private func handle(_ payload: Payload, sender: String, time: Date, recordID: CKRecord.ID) {
        switch payload.kind {
        case "hello":
            let isNew = peer?.id != sender
            peer = Peer(id: sender, name: payload.name, langID: payload.lang, lastSeen: time)
            state = .connected
            // Yeni gelen karşı tarafa kendimizi tanıtalım (o bizim ilk selamımızı görmemiş olabilir)
            if isNew { Task { await post(kind: "hello", text: "") } }
        case "say":
            guard time > joinedAt.addingTimeInterval(-60) else { return }   // katılmadan önceki eski cümleler
            peer = Peer(id: sender, name: payload.name, langID: payload.lang, lastSeen: time)
            state = .connected
            onMessage?(Incoming(id: recordID.recordName, name: payload.name, langID: payload.lang,
                                text: payload.text, time: time))
        case "bye":
            if peer?.id == sender {
                peer = nil
                state = .waiting
            }
        default:
            break
        }
    }

    static func describe(_ error: Error) -> String {
        if let ck = error as? CKError {
            switch ck.code {
            case .notAuthenticated:
                return "iPhone'da iCloud'a giriş yapın (Ayarlar → adınız → iCloud)."
            case .networkUnavailable, .networkFailure:
                return "İnternet bağlantısı yok. Uzaktan görüşme için internet gerekir."
            case .quotaExceeded, .requestRateLimited:
                return "iCloud kısa süreli yoğun. Birkaç saniye sonra tekrar deneyin."
            case .unknownItem, .invalidArguments, .badContainer, .permissionFailure:
                return "iCloud ayarı tamamlanmamış (geliştirici ayarı). Lütfen uygulama geliştiricisine bildirin."
            default:
                return "iCloud'a bağlanılamadı (\(ck.code.rawValue)). Tekrar deneyin."
            }
        }
        return "Bağlanılamadı. Tekrar deneyin."
    }
}
