// Talk & Translate · v0.15
import SwiftUI

struct HomeView: View {
    @AppStorage("mineLang") private var mineID = "tr"
    @AppStorage("otherLang") private var otherID = "en"
    @EnvironmentObject private var incoming: IncomingAudio
    @State private var messageURL: URL?
    @State private var showMessage = false
    @State private var meetingCode: String?
    @State private var showMeeting = false
    @State private var showSettings = false

    private var mine: AppLanguage { AppLanguage.find(mineID) }
    private var other: AppLanguage { AppLanguage.find(otherID) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    languagePicker
                    talkCard
                    HStack(spacing: 12) {
                        NavigationLink {
                            ListenView(mine: mine, other: other)
                        } label: {
                            featureCard(icon: "ear.fill", tint: Theme.accent, soft: Theme.accentSoft,
                                        title: "Dinle", text: "Kulaklıkla sürekli çeviri, canlı altyazı")
                        }
                        .buttonStyle(.plain)
                        NavigationLink {
                            VoiceMessageView(mine: mine, initialURL: nil)
                        } label: {
                            featureCard(icon: "waveform", tint: Theme.green, soft: Theme.greenSoft,
                                        title: "Sesli mesaj", text: "WhatsApp'tan paylaşın, çevirsin")
                        }
                        .buttonStyle(.plain)
                    }
                    moreModes
                    Text("Sürüm 0.15 · Çeviri iPhone'unuzun kendi motoruyla, ücretsiz ve internetsiz yapılır.")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                }
                .padding(20)
            }
            .background(Theme.skyGround.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showMessage) {
                VoiceMessageView(mine: mine, initialURL: messageURL)
                    .id(messageURL)
            }
            .navigationDestination(isPresented: $showMeeting) {
                MeetingView(mine: mine, joinCode: meetingCode)
                    .id(meetingCode)
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .onChange(of: incoming.meetingCode, initial: true) { _, code in
            guard let code else { return }
            meetingCode = code
            showMeeting = true
            incoming.meetingCode = nil
        }
        .onChange(of: incoming.url, initial: true) { _, url in
            guard let url else { return }
            messageURL = url
            showMessage = true
            incoming.url = nil
        }
    }

    // MARK: - Bölümler

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Theme.accent)
                    .frame(width: 34, height: 34)
                    .overlay(Image(systemName: "character.bubble").foregroundStyle(.white).font(.system(size: 16, weight: .semibold)))
                    .accessibilityHidden(true)
                Text("Talk & Translate")
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundStyle(Theme.ink)
                Spacer()
                Button { showSettings = true } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Theme.body)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(Theme.card.opacity(0.9)))
                }
                .accessibilityLabel("Ayarlar")
            }
            (Text("Kendi dilinde ").foregroundColor(Theme.ink) + Text("konuş").foregroundColor(Theme.sky))
                .font(.system(size: 30, weight: .heavy))
                .padding(.top, 10)
            Text("Dünyayla iletişim kur.")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(Theme.body)
        }
        .padding(.top, 8)
    }

    private var languagePicker: some View {
        HStack(spacing: 4) {
            languageMenu(title: "Benim dilim", selection: $mineID, exclude: otherID)
            Button {
                let m = mineID
                mineID = otherID
                otherID = m
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(Circle().stroke(Theme.line))
            }
            .accessibilityLabel("Dilleri değiştir")
            languageMenu(title: "Karşı taraf", selection: $otherID, exclude: mineID)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line))
    }

    private func languageMenu(title: String, selection: Binding<String>, exclude: String) -> some View {
        Menu {
            ForEach(AppLanguage.all.filter { $0.id != exclude }) { lang in
                Button("\(lang.flag)  \(lang.name)") { selection.wrappedValue = lang.id }
            }
        } label: {
            let lang = AppLanguage.find(selection.wrappedValue)
            VStack(spacing: 1) {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.muted)
                Text("\(lang.flag) \(lang.name)")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.ink)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.ground))
        }
    }

    private var talkCard: some View {
        NavigationLink {
            LiveConversationView(mine: mine, other: other)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    RoundedRectangle(cornerRadius: 14)
                        .fill(.white.opacity(0.15))
                        .frame(width: 44, height: 44)
                        .overlay(Image(systemName: "mic.fill").foregroundStyle(.white).font(.system(size: 20)))
                    Spacer()
                    Text("Düğmesiz")
                        .font(.system(size: 12, weight: .bold))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(.white.opacity(0.15)))
                }
                Text("Konuş")
                    .font(.system(size: 24, weight: .heavy))
                Text("Telefonu masaya koyun, sırayla konuşun. Dili kendisi anlar; çeviri hem yazılı hem sesli.")
                    .font(.system(size: 14))
                    .foregroundStyle(Color(hex: 0xDCE6FF))
                    .multilineTextAlignment(.leading)
            }
            .foregroundStyle(.white)
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 22)
                    .fill(LinearGradient(colors: [Theme.sky, Theme.accent], startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            .shadow(color: Theme.accent.opacity(0.25), radius: 14, y: 8)
        }
        .buttonStyle(.plain)
    }

    private var moreModes: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Diğer modlar")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.muted)
                .padding(.leading, 4)
            VStack(spacing: 0) {
                NavigationLink {
                    HistoryView()
                } label: {
                    modeRow(icon: "clock.arrow.circlepath", tint: Color(hex: 0x475569), title: "Geçmiş",
                            text: "Kayıtlı konuşmalar; yazılı ya da PDF paylaşın", badge: nil)
                }
                .buttonStyle(.plain)
                Divider().padding(.leading, 66)
                NavigationLink {
                    EmergencyView(mine: mine, other: other)
                } label: {
                    modeRow(icon: "cross.case.fill", tint: Theme.danger, title: "Acil durum",
                            text: "Hazır ifadeler, internetsiz", badge: nil)
                }
                .buttonStyle(.plain)
                Divider().padding(.leading, 66)
                NavigationLink {
                    RemoteView(mine: mine)
                } label: {
                    modeRow(icon: "globe", tint: Color(hex: 0x2563EB), title: "Uzaktan",
                            text: "Başka şehir/ülkedeki kişiyle tercümeli konuşma", badge: nil)
                }
                .buttonStyle(.plain)
                Divider().padding(.leading, 66)
                NavigationLink {
                    MeetingView(mine: mine, joinCode: nil)
                } label: {
                    modeRow(icon: "person.3.fill", tint: Color(hex: 0x7C3AED), title: "Toplantı",
                            text: "İki telefon ya da 8 kişi, QR ile, internetsiz", badge: nil)
                }
                .buttonStyle(.plain)
                Divider().padding(.leading, 66)
                NavigationLink {
                    TextTranslateView(mine: mine, other: other)
                } label: {
                    modeRow(icon: "camera.fill", tint: Color(hex: 0x0891B2), title: "Kamera ve belge",
                            text: "Menü, tabela, PDF ve yazı çevirisi", badge: nil)
                }
                .buttonStyle(.plain)
                Divider().padding(.leading, 66)
                NavigationLink {
                    GlossaryView()
                } label: {
                    modeRow(icon: "gearshape.2.fill", tint: Color(hex: 0xD97706), title: "Profesyonel",
                            text: "Sektör sözlüğü ve kritik bilgi kontrolü", badge: nil)
                }
                .buttonStyle(.plain)
            }
            .background(RoundedRectangle(cornerRadius: 20).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.line))
        }
    }

    private func modeRow(icon: String, tint: Color, title: String, text: String, badge: String?) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Circle().fill(tint))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.ink)
                Text(text).font(.system(size: 13)).foregroundStyle(Theme.body)
            }
            Spacer()
            if let badge {
                Text(badge)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.body)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Capsule().fill(Theme.ground))
            } else {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.muted)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .opacity(badge == nil ? 1 : 0.75)
        .accessibilityElement(children: .combine)
    }

    private func featureCard(icon: String, tint: Color, soft: Color, title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                RoundedRectangle(cornerRadius: 13)
                    .fill(soft)
                    .frame(width: 44, height: 44)
                    .overlay(Image(systemName: icon).foregroundStyle(tint).font(.system(size: 19, weight: .semibold)))
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Theme.muted)
            }
            Text(title).font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.ink)
            Text(text).font(.system(size: 13)).foregroundStyle(Theme.body)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.line))
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    HomeView()
        .environmentObject(IncomingAudio())
}
