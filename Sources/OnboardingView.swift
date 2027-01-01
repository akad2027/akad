// Talk & Translate · v0.10
// İlk açılış: ilerleme çubuklu adım adım kurulum (rakiplerdeki gibi), en sonda izinler.
import SwiftUI

struct OnboardingView: View {
    let onFinish: () -> Void

    @AppStorage("mineLang") private var mineID = "tr"
    @AppStorage("otherLang") private var otherID = "en"
    @AppStorage("appTheme") private var appTheme = AppTheme.system.rawValue
    @AppStorage("usageChoices") private var usageRaw = ""
    @State private var accent = AccentChoice(rawValue: UserDefaults.standard.string(forKey: "accentChoice") ?? "") ?? .blue
    @State private var step = 0

    private let stepCount = 5

    struct Usage: Identifiable {
        let id: String
        let icon: String
        let title: String
    }

    private let usages: [Usage] = [
        Usage(id: "talk", icon: "person.2.wave.2.fill", title: "Yüz yüze konuşma"),
        Usage(id: "listen", icon: "airpodspro", title: "Kulaklıkla dinleme"),
        Usage(id: "message", icon: "waveform", title: "Sesli mesaj çevirisi"),
        Usage(id: "meeting", icon: "person.3.fill", title: "Toplantı"),
        Usage(id: "travel", icon: "airplane", title: "Seyahat"),
        Usage(id: "work", icon: "gearshape.2.fill", title: "İş ve teknik görüşme")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if step > 0 {
                HStack(spacing: 12) {
                    Button {
                        withAnimation { step -= 1 }
                    } label: {
                        Image(systemName: "chevron.left").font(.system(size: 17, weight: .bold))
                    }
                    .accessibilityLabel("Geri")
                    ProgressView(value: Double(step), total: Double(stepCount - 1))
                        .tint(accent.color)
                    Text("\(step)/\(stepCount - 1)")
                        .font(.system(size: 13, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Theme.muted)
                }
                .padding(.horizontal, 24)
                .padding(.top, 12)
            }

            ScrollView {
                Group {
                    switch step {
                    case 0: welcome
                    case 1: usageStep
                    case 2: languageStep
                    case 3: themeStep
                    default: permissionStep
                    }
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button {
                next()
            } label: {
                HStack(spacing: 6) {
                    Text(buttonTitle)
                    Image(systemName: "chevron.right")
                }
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 58)
                .background(Capsule().fill(LinearGradient(colors: [Theme.sky, accent.color],
                                                          startPoint: .leading, endPoint: .trailing)))
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .background(Theme.skyGround.ignoresSafeArea())
        .tint(accent.color)
    }

    private var buttonTitle: String {
        switch step {
        case 0: return "Başlayalım"
        case stepCount - 1: return "İzin ver ve başla"
        default: return "Devam et"
        }
    }

    private func next() {
        if step < stepCount - 1 {
            withAnimation { step += 1 }
        } else {
            Task {
                _ = await SpeechRecognizer.requestPermissions()
                UserDefaults.standard.set(accent.rawValue, forKey: "accentChoice")
                onFinish()
            }
        }
    }

    private func title(_ first: String, _ colored: String, _ last: String = "") -> some View {
        (Text(first).foregroundColor(Theme.ink) + Text(colored).foregroundColor(Theme.sky) + Text(last).foregroundColor(Theme.ink))
            .font(.system(size: 32, weight: .heavy))
    }

    // MARK: - Adımlar

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 20) {
            ZStack {
                Circle().fill(Theme.card.opacity(0.7)).frame(width: 150, height: 150)
                RoundedRectangle(cornerRadius: 30)
                    .fill(LinearGradient(colors: [Theme.sky, Theme.accent], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 100, height: 100)
                    .overlay(Image(systemName: "character.bubble.fill").font(.system(size: 44)).foregroundStyle(.white))
                    .shadow(color: Theme.accent.opacity(0.35), radius: 16, y: 8)
                Text("🇹🇷").font(.system(size: 32)).offset(x: -80, y: -50)
                Text("🇮🇹").font(.system(size: 30)).offset(x: 82, y: -40)
                Text("🇬🇧").font(.system(size: 28)).offset(x: 70, y: 60)
                Text("🇩🇪").font(.system(size: 26)).offset(x: -76, y: 56)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)

            title("Kendi dilinde ", "konuş.", "\nDünyayla iletişim kur.")
            Text("Talk & Translate konuşmaları canlı çevirir: yüz yüze, kulaklıkla, toplantıda ve sesli mesajda.")
                .font(.system(size: 16))
                .foregroundStyle(Theme.body)
            VStack(alignment: .leading, spacing: 12) {
                bullet("wifi.slash", "İnternet olmadan çalışır")
                bullet("lock.shield.fill", "Sesiniz telefonunuzda kalır")
                bullet("hand.raised.fill", "Düğmeye basmadan konuşma")
            }
        }
    }

    private func bullet(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(Circle().fill(Theme.accent))
            Text(text).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
        }
    }

    private var usageStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            title("", "Yapılandıralım", "\nÇevirmeninizi")
            Text("En çok nasıl kullanacaksınız? Birden fazla seçebilirsiniz.")
                .font(.system(size: 16))
                .foregroundStyle(Theme.body)
            ForEach(usages) { usage in
                let selected = usageSet.contains(usage.id)
                Button { toggleUsage(usage.id) } label: {
                    HStack(spacing: 14) {
                        Image(systemName: usage.icon)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 40, height: 40)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.accentSoft))
                        Text(usage.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                        Spacer()
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 22))
                            .foregroundStyle(selected ? Theme.accent : Theme.line)
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(selected ? Theme.accent : Theme.line, lineWidth: selected ? 2 : 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var usageSet: Set<String> {
        Set(usageRaw.split(separator: ",").map(String.init))
    }

    private func toggleUsage(_ id: String) {
        var set = usageSet
        if set.contains(id) { set.remove(id) } else { set.insert(id) }
        usageRaw = set.sorted().joined(separator: ",")
    }

    private var languageStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            title("Dillerinizi ", "seçin")
            Text("Sonradan ana ekrandan her zaman değiştirebilirsiniz.")
                .font(.system(size: 16))
                .foregroundStyle(Theme.body)
            languageGrid(title: "Benim dilim", selection: $mineID, exclude: otherID)
            languageGrid(title: "Konuşacağım kişinin dili", selection: $otherID, exclude: mineID)
        }
    }

    private func languageGrid(title: String, selection: Binding<String>, exclude: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.muted)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(AppLanguage.all) { lang in
                    let selected = selection.wrappedValue == lang.id
                    Button { selection.wrappedValue = lang.id } label: {
                        HStack(spacing: 8) {
                            Text(lang.flag).font(.system(size: 22))
                            Text(lang.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12)
                        .frame(height: 50)
                        .background(RoundedRectangle(cornerRadius: 14).fill(selected ? Theme.accentSoft : Theme.card))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(selected ? Theme.accent : Theme.line, lineWidth: selected ? 2 : 1))
                    }
                    .buttonStyle(.plain)
                    .disabled(lang.id == exclude)
                    .opacity(lang.id == exclude ? 0.35 : 1)
                }
            }
        }
    }

    private var themeStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            title("Uygulama ", "temasını", " seçin")
            Text("Tema").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.muted)
            ThemePicker(selection: $appTheme)
            Text("Renk").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.muted)
            AccentPicker(selection: $accent)
        }
    }

    private var permissionStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            title("Son ", "adım")
            Text("Konuşmaları çevirebilmek için iki izin gerekiyor. Sesiniz desteklenen dillerde telefonunuzda işlenir.")
                .font(.system(size: 16))
                .foregroundStyle(Theme.body)
            bullet("mic.fill", "Mikrofon: konuşmaları duymak için")
            bullet("waveform", "Konuşma tanıma: yazıya dökmek için")
            bullet("arrow.down.circle.fill", "İlk çeviride dil paketi bir kez indirilir")
        }
    }
}

// MARK: - Tema ve renk seçiciler (Ayarlar'da da kullanılır)

struct ThemePicker: View {
    @Binding var selection: String

    var body: some View {
        HStack(spacing: 12) {
            ForEach(AppTheme.allCases) { theme in
                let selected = selection == theme.rawValue
                Button { selection = theme.rawValue } label: {
                    VStack(spacing: 10) {
                        phonePreview(theme)
                        Text(theme.title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                        Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                            .font(.system(size: 20))
                            .foregroundStyle(selected ? Theme.accent : Theme.muted)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(theme.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.line))
    }

    private func phonePreview(_ theme: AppTheme) -> some View {
        let light = Color(hex: 0xF6F7F9), dark = Color(hex: 0x0B1220)
        return RoundedRectangle(cornerRadius: 10)
            .fill(theme == .dark ? dark : light)
            .frame(width: 52, height: 92)
            .overlay {
                if theme == .system {
                    HStack(spacing: 0) {
                        light
                        dark
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                }
            }
            .overlay(alignment: .top) {
                VStack(spacing: 4) {
                    Capsule().fill(Color(hex: 0x3B8CF0)).frame(height: 6)
                    RoundedRectangle(cornerRadius: 3).fill(Color(hex: 0x3B8CF0).opacity(0.35)).frame(height: 16)
                    RoundedRectangle(cornerRadius: 3).fill(Color(hex: 0x3B8CF0).opacity(0.35)).frame(height: 16)
                }
                .padding(7)
            }
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: 0x94A3B8), lineWidth: 2))
    }
}

struct AccentPicker: View {
    @Binding var selection: AccentChoice

    var body: some View {
        HStack(spacing: 12) {
            ForEach(AccentChoice.allCases) { choice in
                Button { selection = choice } label: {
                    HStack(spacing: 10) {
                        Circle()
                            .fill(choice.color)
                            .frame(width: 34, height: 34)
                            .overlay(Circle().stroke(Theme.card, lineWidth: 3))
                            .overlay(Circle().stroke(selection == choice ? choice.color : .clear, lineWidth: 2).padding(-4))
                        Text(choice.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                        Spacer(minLength: 0)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == choice ? .isSelected : [])
            }
        }
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.line))
    }
}

#Preview {
    OnboardingView { }
}
