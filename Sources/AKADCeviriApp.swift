// Talk & Translate · v0.3
import SwiftUI

/// WhatsApp'tan ya da Dosyalar'dan "Talk Translate ile aç" denildiğinde gelen ses dosyası.
@MainActor
final class IncomingAudio: ObservableObject {
    @Published var url: URL?
}

@main
struct AKADCeviriApp: App {
    @StateObject private var incoming = IncomingAudio()

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(incoming)
                .tint(Theme.accent)
                .onOpenURL { url in
                    if url.isFileURL { incoming.url = url }
                }
        }
    }
}
