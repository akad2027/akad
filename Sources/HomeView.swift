// Talk & Translate · v0.3
import SwiftUI

struct HomeView: View {
    @AppStorage("mineLang") private var mineID = "tr"
    @AppStorage("otherLang") private var otherID = "en"
    @EnvironmentObject private var incoming: IncomingAudio
    @State private var messageURL: URL?
    @State private var showMessage = false

    private var mine: AppLanguage { AppLanguage.find(mineID) }
    private var other: AppLanguage { AppLanguage.find(otherID) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    languagePicker
                    liveCard
                    HStack(spacing: 12) {
                        NavigationLink {
                            VoiceMessageView(mine: mine, initialURL: nil)
                        } label: {
                            featureCard(icon: "waveform", tint: Color(hex: 0x0B7A55), soft: Color(hex: 0xE3F5EE),
                                        title: "Sesli mesaj", text: "WhatsApp'tan paylaşın, çevirsin", badge: nil)
                        }
                        .buttonStyle(.plain)
                        featureCard(icon: "record.circle", tint: Color(hex: 0xC02626), soft: Color(hex: 0xFDECEC),
                                    title: "Görüşme kaydı", text: "Yazıya döker, çevirir, özetler", badge: "Yakında")
                    }
                    Text("Sürüm 0.3 · Çeviri iPhone'unuzun kendi motoruyla yapılır.")
                        .font(.footnote)
                        .foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                }
                .padding(20)
            }
            .background(Theme.ground.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(isPresented: $showMessage) {
                VoiceMessageView(mine: mine, initialURL: messageURL)
                    .id(messageURL)
            }
        }
        .onChange(of: incoming.url, initial: true) { _, url in
            guard let url else { return }
            messageURL = url
            showMessage = true
            incoming.url = nil
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 10)
                .fill(Theme.accent)
                .frame(width: 36, height: 36)
                .overlay(Image(systemName: "character.bubble").foregroundStyle(.white).font(.system(size: 17, weight: .semibold)))
                .accessibilityHidden(true)
            Text("Talk & Translate")
                .font(.system(size: 20, weight: .heavy))
                .foregroundStyle(Theme.ink)
            Spacer()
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
                Button(lang.name) { selection.wrappedValue = lang.id }
            }
        } label: {
            VStack(spacing: 1) {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.muted)
                Text(AppLanguage.find(selection.wrappedValue).name)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Theme.ink)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.ground))
        }
    }

    private var liveCard: some View {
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
                    Text("Canlı")
                        .font(.system(size: 12, weight: .bold))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(.white.opacity(0.15)))
                }
                Text("Karşılıklı konuşma")
                    .font(.system(size: 21, weight: .heavy))
                Text("Telefonu masaya koyun, sırayla konuşun. Çeviri hem yazılı hem sesli.")
                    .font(.system(size: 14))
                    .foregroundStyle(Color(hex: 0xDCE6FF))
                    .multilineTextAlignment(.leading)
            }
            .foregroundStyle(.white)
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 22).fill(Theme.accent))
        }
        .buttonStyle(.plain)
    }

    private func featureCard(icon: String, tint: Color, soft: Color, title: String, text: String, badge: String?) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                RoundedRectangle(cornerRadius: 13)
                    .fill(soft)
                    .frame(width: 44, height: 44)
                    .overlay(Image(systemName: icon).foregroundStyle(tint).font(.system(size: 19, weight: .semibold)))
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
            Text(title).font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.ink)
            Text(text).font(.system(size: 13)).foregroundStyle(Theme.body)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 138, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.line))
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    HomeView()
        .environmentObject(IncomingAudio())
}
