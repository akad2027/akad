// Talk & Translate · v0.18
// İki telefon / çok dilli toplantı: yakındaki iPhone'lar internetsiz, sunucusuz bağlanır (Wi-Fi/Bluetooth).
// Herkes kendi dilinde konuşur; konuşanın telefonu yazıya döker ve metni gönderir,
// her telefon metni kendi diline çevirir. En fazla 8 kişi.
import Foundation
import MultipeerConnectivity
import UIKit

struct MeetingMessage: Codable {
    enum Kind: String, Codable { case hello, utterance, bye }
    var kind: Kind
    var senderID: String
    var name: String
    var langID: String
    var text: String = ""
    var id: String = UUID().uuidString
}

struct Participant: Identifiable, Equatable {
    let id: String
    var name: String
    var langID: String
    var language: AppLanguage { AppLanguage.find(langID) }
}

@MainActor
final class MeetingSession: NSObject, ObservableObject {
    enum Role { case host, guest }
    enum State: Equatable { case idle, hosting, searching, connecting, connected, failed(String) }

    static let serviceType = "talktr-meet"

    struct NearbyRoom: Identifiable, Equatable {
        let id: MCPeerID
        let code: String
        let hostName: String
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var code = ""
    @Published private(set) var participants: [Participant] = []
    @Published private(set) var nearby: [NearbyRoom] = []

    /// Başka bir telefondan cümle geldiğinde çağrılır.
    var onUtterance: ((MeetingMessage) -> Void)?

    let myID = UUID().uuidString
    private(set) var myName = ""
    private(set) var myLang = "tr"
    private var role: Role = .guest
    private var peerID: MCPeerID?
    private var session: MCSession?
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var wantedCode: String?
    /// peer → katılımcı kimliği
    private var peerToParticipant: [MCPeerID: String] = [:]

    var isActive: Bool { state != .idle }
    var joinURL: URL { URL(string: "talktranslate://join?code=\(code)")! }

    // MARK: - Oda aç / katıl / çık

    func host(name: String, langID: String) {
        leave()
        prepare(name: name, langID: langID)
        role = .host
        code = String(format: "%04d", Int.random(in: 1000...9999))
        let advertiser = MCNearbyServiceAdvertiser(peer: peerID!, discoveryInfo: ["code": code, "name": String(name.prefix(40))],
                                                   serviceType: Self.serviceType)
        advertiser.delegate = self
        advertiser.startAdvertisingPeer()
        self.advertiser = advertiser
        participants = [Participant(id: myID, name: name, langID: langID)]
        state = .hosting
    }

    /// code nil ise yakındaki bütün odalar listelenir.
    func search(name: String, langID: String, code: String?) {
        leave()
        prepare(name: name, langID: langID)
        role = .guest
        wantedCode = code
        let browser = MCNearbyServiceBrowser(peer: peerID!, serviceType: Self.serviceType)
        browser.delegate = self
        browser.startBrowsingForPeers()
        self.browser = browser
        participants = [Participant(id: myID, name: name, langID: langID)]
        state = .searching
    }

    func join(_ room: NearbyRoom) {
        guard let browser, let session else { return }
        self.code = room.code
        let context = try? JSONEncoder().encode(hello())
        browser.invitePeer(room.id, to: session, withContext: context, timeout: 20)
        state = .connecting
    }

    func leave() {
        if session != nil { broadcast(MeetingMessage(kind: .bye, senderID: myID, name: myName, langID: myLang)) }
        advertiser?.stopAdvertisingPeer()
        browser?.stopBrowsingForPeers()
        session?.disconnect()
        advertiser = nil
        browser = nil
        session = nil
        peerID = nil
        participants = []
        nearby = []
        peerToParticipant = [:]
        code = ""
        wantedCode = nil
        state = .idle
    }

    /// Kendi söylediğiniz cümleyi herkese gönderir.
    func send(text: String) {
        broadcast(MeetingMessage(kind: .utterance, senderID: myID, name: myName, langID: myLang, text: text))
    }

    func participant(for id: String) -> Participant? {
        participants.first { $0.id == id }
    }

    // MARK: - İç işler

    private func prepare(name: String, langID: String) {
        myName = name
        myLang = langID
        let peer = MCPeerID(displayName: String((name.isEmpty ? "Talk Translate" : name).prefix(60)))
        peerID = peer
        let session = MCSession(peer: peer, securityIdentity: nil, encryptionPreference: .required)
        session.delegate = self
        self.session = session
    }

    private func hello() -> MeetingMessage {
        MeetingMessage(kind: .hello, senderID: myID, name: myName, langID: myLang)
    }

    private func broadcast(_ message: MeetingMessage, except: MCPeerID? = nil) {
        guard let session, let data = try? JSONEncoder().encode(message) else { return }
        let peers = session.connectedPeers.filter { $0 != except }
        guard !peers.isEmpty else { return }
        try? session.send(data, toPeers: peers, with: .reliable)
    }

    private func receive(_ data: Data, from peer: MCPeerID) {
        guard let message = try? JSONDecoder().decode(MeetingMessage.self, from: data),
              message.senderID != myID else { return }
        switch message.kind {
        case .hello:
            upsert(message)
            if peerToParticipant[peer] == nil { peerToParticipant[peer] = message.senderID }
            if role == .host {
                // yeni gelene mevcut herkesi tanıt, herkese yeni geleni duyur
                broadcast(message, except: peer)
                for p in participants where p.id != message.senderID {
                    let intro = MeetingMessage(kind: .hello, senderID: p.id, name: p.name, langID: p.langID)
                    if let data = try? JSONEncoder().encode(intro) {
                        try? session?.send(data, toPeers: [peer], with: .reliable)
                    }
                }
            }
        case .utterance:
            upsert(message)
            if role == .host { broadcast(message, except: peer) }
            onUtterance?(message)
        case .bye:
            participants.removeAll { $0.id == message.senderID }
            if role == .host { broadcast(message, except: peer) }
        }
    }

    private func upsert(_ message: MeetingMessage) {
        if let i = participants.firstIndex(where: { $0.id == message.senderID }) {
            participants[i].name = message.name
            participants[i].langID = message.langID
        } else {
            participants.append(Participant(id: message.senderID, name: message.name, langID: message.langID))
        }
    }

    private func peerChanged(_ peer: MCPeerID, to newState: MCSessionState) {
        switch newState {
        case .connected:
            if role == .guest {
                state = .connected
                browser?.stopBrowsingForPeers()
            }
            if let data = try? JSONEncoder().encode(hello()) {
                try? session?.send(data, toPeers: [peer], with: .reliable)
            }
        case .notConnected:
            if let id = peerToParticipant.removeValue(forKey: peer) {
                participants.removeAll { $0.id == id }
                if role == .host {
                    broadcast(MeetingMessage(kind: .bye, senderID: id, name: "", langID: ""))
                }
            }
            if role == .guest, state == .connected || state == .connecting {
                state = .failed("Bağlantı koptu. Odaya yeniden katılın.")
            }
        case .connecting:
            break
        @unknown default:
            break
        }
    }
}

// MARK: - MultipeerConnectivity temsilcileri

extension MeetingSession: MCSessionDelegate {
    nonisolated func session(_ session: MCSession, peer peerID: MCPeerID, didChange state: MCSessionState) {
        Task { @MainActor in self.peerChanged(peerID, to: state) }
    }

    nonisolated func session(_ session: MCSession, didReceive data: Data, fromPeer peerID: MCPeerID) {
        Task { @MainActor in self.receive(data, from: peerID) }
    }

    nonisolated func session(_ session: MCSession, didReceive stream: InputStream, withName streamName: String, fromPeer peerID: MCPeerID) {}
    nonisolated func session(_ session: MCSession, didStartReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, with progress: Progress) {}
    nonisolated func session(_ session: MCSession, didFinishReceivingResourceWithName resourceName: String, fromPeer peerID: MCPeerID, at localURL: URL?, withError error: Error?) {}
}

extension MeetingSession: MCNearbyServiceAdvertiserDelegate {
    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID,
                                withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        let handler = UncheckedBox(invitationHandler)
        Task { @MainActor in
            // Oda en fazla 8 kişi; yalnızca bu uygulamanın selamlaşma mesajıyla gelenler kabul edilir.
            let valid = context.flatMap { try? JSONDecoder().decode(MeetingMessage.self, from: $0) }?.kind == .hello
            let full = self.participants.count >= 8
            handler.value(valid && !full && self.state == .hosting, self.session)
        }
    }

    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didNotStartAdvertisingPeer error: Error) {
        Task { @MainActor in
            self.state = .failed("Oda açılamadı. Yerel ağ iznini Ayarlar'dan açın.")
        }
    }
}

extension MeetingSession: MCNearbyServiceBrowserDelegate {
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        let code = info?["code"] ?? ""
        let name = info?["name"] ?? peerID.displayName
        Task { @MainActor in
            guard self.state == .searching else { return }
            let room = NearbyRoom(id: peerID, code: code, hostName: name)
            self.nearby.removeAll { $0.id == peerID }
            self.nearby.append(room)
            if let wanted = self.wantedCode, wanted == code {
                self.join(room)
            }
        }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        Task { @MainActor in self.nearby.removeAll { $0.id == peerID } }
    }

    nonisolated func browser(_ browser: MCNearbyServiceBrowser, didNotStartBrowsingForPeers error: Error) {
        Task { @MainActor in
            self.state = .failed("Yakındaki odalar aranamadı. Yerel ağ iznini Ayarlar'dan açın.")
        }
    }
}

/// Sendable olmayan bir değeri ana iş parçacığına taşımak için.
private final class UncheckedBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}
