// Talk & Translate · v0.10
import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appTheme") private var appTheme = AppTheme.system.rawValue
    @AppStorage("accentChoice") private var savedAccent = AccentChoice.blue.rawValue
    @AppStorage("onboarded") private var onboarded = true
    @AppStorage("myName") private var myName = ""
    @AppStorage("historyEnabled") private var historyEnabled = true
    @AppStorage("historyLock") private var historyLock = false
    @State private var accent = AccentChoice.blue

    private var version: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    section("Tema") { ThemePicker(selection: $appTheme) }
                    section("Renk") { AccentPicker(selection: $accent) }
                    section("Toplantıdaki adınız") {
                        TextField("Örn. Turan", text: $myName)
                            .textInputAutocapitalization(.words)
                            .font(.system(size: 17, weight: .semibold))
                            .padding(14)
                            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.line))
                    }
                    section("Konuşma kaydı") {
                        VStack(spacing: 0) {
                            Toggle("Konuşmaları yazılı kaydet", isOn: $historyEnabled)
                                .padding(14)
                            Divider().padding(.leading, 14)
                            Toggle("Geçmişi Face ID ile kilitle", isOn: $historyLock)
                                .padding(14)
                                .disabled(!historyEnabled)
                        }
                        .font(.system(size: 15, weight: .semibold))
                        .tint(Theme.accent)
                        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.line))
                    }
                    section("Gizlilik") {
                        Text("Konuşmalar desteklenen dillerde iPhone'unuzda işlenir, hiçbir sunucuya gönderilmez. Kayıtlar yalnızca bu telefonda, telefon kilitliyken okunamayacak şekilde saklanır. Toplantılar yakındaki telefonlar arasında şifreli bağlantıyla yapılır.")
                            .font(.system(size: 14))
                            .foregroundStyle(Theme.body)
                    }
                    Button {
                        apply()
                        onboarded = false
                    } label: {
                        Label("Tanıtımı yeniden göster", systemImage: "sparkles")
                            .font(.system(size: 16, weight: .semibold))
                    }
                    Text("Talk & Translate · Sürüm \(version)")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                }
                .padding(20)
            }
            .background(Theme.ground.ignoresSafeArea())
            .navigationTitle("Ayarlar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tamam") { dismiss() }
                        .font(.system(size: 16, weight: .bold))
                }
            }
        }
        .onAppear { accent = AccentChoice(rawValue: savedAccent) ?? .blue }
        // Renk, sayfa kapanınca uygulanır (uygulama baştan çizildiği için açıkken değiştirmiyoruz).
        .onDisappear { apply() }
    }

    private func apply() {
        if savedAccent != accent.rawValue { savedAccent = accent.rawValue }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
            content()
        }
    }
}

#Preview {
    SettingsView()
}
