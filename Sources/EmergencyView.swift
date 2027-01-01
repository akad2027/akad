// Talk & Translate · v0.4
// Acil durum: hazır ifadeler karşı tarafın dilinde, tek dokunuşla büyük yazı ve sesli.
// Bir kez çevrildikten sonra internetsiz de çalışır (çeviriler telefonda saklanır).
import SwiftUI

struct EmergencyView: View {
    let mine: AppLanguage
    let other: AppLanguage

    struct Phrase: Identifiable, Hashable {
        let id: String
        let icon: String
        let text: String
    }

    static let phrases: [Phrase] = [
        Phrase(id: "help", icon: "exclamationmark.triangle.fill", text: "Yardıma ihtiyacım var."),
        Phrase(id: "ambulance", icon: "cross.case.fill", text: "Lütfen ambulans çağırın."),
        Phrase(id: "hospital", icon: "building.2.fill", text: "Hastaneye gitmem gerekiyor."),
        Phrase(id: "police", icon: "shield.fill", text: "Lütfen polisi arayın."),
        Phrase(id: "passport", icon: "person.text.rectangle.fill", text: "Pasaportumu kaybettim."),
        Phrase(id: "diabetes", icon: "drop.fill", text: "Şeker hastasıyım."),
        Phrase(id: "allergy", icon: "pills.fill", text: "İlaca alerjim var."),
        Phrase(id: "pharmacy", icon: "cross.fill", text: "En yakın eczane nerede?"),
        Phrase(id: "consulate", icon: "flag.fill", text: "Türk konsolosluğuna ulaşmam gerekiyor."),
        Phrase(id: "lost", icon: "map.fill", text: "Kayboldum. Bu adrese gitmem gerekiyor."),
        Phrase(id: "english", icon: "person.wave.2.fill", text: "İngilizce bilen biri var mı?"),
        Phrase(id: "slow", icon: "tortoise.fill", text: "Lütfen yavaş konuşun.")
    ]

    @StateObject private var translator = Translator()
    @StateObject private var speaker = Speaker()
    @State private var translations: [String: String] = [:]
    @State private var shown: Phrase?
    @State private var loading = false
    @State private var failed = false

    private let source = AppLanguage.find("tr")
    /// İfadeler Türkçe yazılı; karşı taraf Türkçe ise kendi dilinize çevrilir.
    private var target: AppLanguage { other.id == "tr" ? mine : other }
    private var cacheKey: String { "emergency.\(target.id)" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                (Text("Acil ").foregroundColor(Theme.danger) + Text("durum").foregroundColor(Theme.ink))
                    .font(.system(size: 30, weight: .heavy))
                Text("İfadeye dokunun: \(target.name) büyük yazıyla gösterilir ve sesli okunur. İnternet olmadan da çalışır.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.body)

                if loading {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("\(target.name) hazırlanıyor… (yalnızca ilk seferde)")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(Theme.body)
                    }
                }
                if failed {
                    Text("Bazı ifadeler çevrilemedi. \(target.name) dil paketinin indirilmesine izin verip tekrar açın.")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Theme.danger)
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(Self.phrases) { phrase in
                        Button { open(phrase) } label: { card(phrase) }
                            .buttonStyle(.plain)
                    }
                }
            }
            .padding(20)
        }
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle("Acil durum")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .translationTask(translator.config) { session in
            await translator.run(session)
        }
        .task { await prepare() }
        .onDisappear {
            speaker.stop()
            translator.cancelAll()
        }
        .fullScreenCover(item: $shown) { phrase in
            showCard(phrase)
        }
    }

    private func card(_ phrase: Phrase) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: phrase.icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Theme.danger)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(hex: 0xFDECEC)))
            Text(phrase.text)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(translations[phrase.id] ?? " ")
                .font(.system(size: 13))
                .foregroundStyle(Theme.muted)
                .lineLimit(2)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line))
    }

    /// Karşı tarafa gösterilen tam ekran kart
    private func showCard(_ phrase: Phrase) -> some View {
        VStack(spacing: 24) {
            HStack {
                Spacer()
                Button {
                    speaker.stop()
                    shown = nil
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(Circle().fill(.white.opacity(0.2)))
                }
                .accessibilityLabel("Kapat")
            }
            Spacer()
            Text(target.flag).font(.system(size: 44))
            Text(translations[phrase.id] ?? phrase.text)
                .font(.system(size: 40, weight: .heavy))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.5)
            Text(phrase.text)
                .font(.system(size: 18))
                .foregroundStyle(.white.opacity(0.8))
                .multilineTextAlignment(.center)
            Spacer()
            Button {
                speak(phrase)
            } label: {
                Label("Tekrar oku", systemImage: "speaker.wave.2.fill")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(Theme.danger)
                    .frame(maxWidth: .infinity, minHeight: 58)
                    .background(Capsule().fill(.white))
            }
        }
        .padding(24)
        .background(Theme.danger.ignoresSafeArea())
        .onAppear { speak(phrase) }
    }

    // MARK: - Akış

    private func open(_ phrase: Phrase) {
        shown = phrase
    }

    private func speak(_ phrase: Phrase) {
        speaker.enabled = true
        if let text = translations[phrase.id] {
            speaker.speak(text, languageCode: target.locale)
        }
    }

    private func prepare() async {
        if let saved = UserDefaults.standard.dictionary(forKey: cacheKey) as? [String: String] {
            translations = saved
        }
        let missing = Self.phrases.filter { translations[$0.id] == nil }
        guard !missing.isEmpty, target.id != source.id else { return }
        loading = true
        failed = false
        for phrase in missing {
            if let text = await translator.translate(phrase.text, from: source, to: target) {
                translations[phrase.id] = text
            } else {
                failed = true
                break   // dil paketi yoksa her ifade için tekrar sormasın
            }
        }
        UserDefaults.standard.set(translations, forKey: cacheKey)
        loading = false
    }
}

#Preview {
    NavigationStack {
        EmergencyView(mine: AppLanguage.find("tr"), other: AppLanguage.find("it"))
    }
}
