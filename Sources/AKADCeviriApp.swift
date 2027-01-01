// Talk & Translate · v0.13
import SwiftUI

/// Uygulamaya dışarıdan gelenler: WhatsApp/Dosyalar'dan ses dosyası ya da QR koddan toplantı daveti.
@MainActor
final class IncomingAudio: ObservableObject {
    @Published var url: URL?
    @Published var meetingCode: String?
}

@main
struct AKADCeviriApp: App {
    @StateObject private var incoming = IncomingAudio()
    @AppStorage("appTheme") private var appTheme = AppTheme.system.rawValue
    @AppStorage("accentChoice") private var accentChoice = AccentChoice.blue.rawValue
    @AppStorage("onboarded") private var onboarded = false

    var body: some Scene {
        WindowGroup {
            Group {
                if onboarded {
                    HomeView()
                } else {
                    OnboardingView { onboarded = true }
                }
            }
            .environmentObject(incoming)
            .tint(Theme.accent)
            .preferredColorScheme(AppTheme(rawValue: appTheme)?.scheme)
            .id(accentChoice)   // vurgu rengi değişince her yer yeniden çizilir
            .onOpenURL { url in
                if url.isFileURL {
                    incoming.url = url
                } else if url.scheme == "talktranslate", url.host == "join",
                          let code = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                            .queryItems?.first(where: { $0.name == "code" })?.value {
                    onboarded = true
                    incoming.meetingCode = code
                }
            }
        }
    }
}
