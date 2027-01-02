// Talk & Translate · v0.18
// Profesyonel: sektör sözlükleri, kendi terimleriniz ve kritik bilgi uyarısı.
import SwiftUI

/// Çevirinin altında gösterilen kritik bilgi uyarıları
struct CheckWarnings: View {
    let original: String
    let translated: String
    let from: AppLanguage
    let to: AppLanguage
    var dark = false
    @AppStorage("criticalCheck") private var enabled = true

    var body: some View {
        let warnings = enabled ? CriticalCheck.warnings(original: original, translated: translated, from: from.id, to: to.id) : []
        if !warnings.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(warnings, id: \.self) { w in
                    Label(w, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(dark ? Color(hex: 0xFDBA74) : Color(hex: 0xB45309))
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 10).fill(dark ? Color.white.opacity(0.08) : Color(hex: 0xFEF3C7)))
            .accessibilityElement(children: .combine)
        }
    }
}

struct GlossaryView: View {
    @ObservedObject private var store = GlossaryStore.shared
    @AppStorage("criticalCheck") private var criticalCheck = true
    @State private var fromLang = "tr"
    @State private var toLang = "en"
    @State private var source = ""
    @State private var target = ""
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                (Text("Profesyonel ").foregroundColor(Theme.ink) + Text("çeviri").foregroundColor(Theme.sky))
                    .font(.system(size: 30, weight: .heavy))
                Text("Teknik terimler sizin istediğiniz karşılıkla çevrilir: tekstilde \"pastal\" → \"marker\". Sayılar, tutarlar ve \"olmaz\" gibi olumsuzluklar çeviride kaybolursa uyarı çıkar.")
                    .font(.system(size: 15))
                    .foregroundStyle(Theme.body)

                section("Sektör sözlükleri") {
                    VStack(spacing: 0) {
                        ForEach(GlossaryPreset.all) { preset in
                            Toggle(isOn: Binding(
                                get: { store.enabledPresets.contains(preset.id) },
                                set: { on in
                                    if on { store.enabledPresets.insert(preset.id) } else { store.enabledPresets.remove(preset.id) }
                                })) {
                                HStack(spacing: 12) {
                                    Image(systemName: preset.icon)
                                        .foregroundStyle(.white)
                                        .frame(width: 34, height: 34)
                                        .background(Circle().fill(Theme.accent))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(preset.title).font(.system(size: 16, weight: .bold)).foregroundStyle(Theme.ink)
                                        Text(preview(preset)).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
                                    }
                                }
                            }
                            .tint(Theme.accent)
                            .padding(14)
                            if preset.id != GlossaryPreset.all.last?.id { Divider().padding(.leading, 60) }
                        }
                    }
                    .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line))
                    Text("Hazır sözlükler Türkçe ↔ İngilizce. Başka diller için aşağıdan kendi terimlerinizi ekleyin.")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.muted)
                }

                section("Kendi terimleriniz") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            langMenu($fromLang)
                            Image(systemName: "arrow.right").foregroundStyle(Theme.muted)
                            langMenu($toLang)
                        }
                        TextField("Terim (ör. pastal)", text: $source)
                            .focused($focused)
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.ground))
                        TextField("Karşılığı (ör. marker)", text: $target)
                            .focused($focused)
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.ground))
                        Button {
                            let s = source.trimmingCharacters(in: .whitespaces)
                            let t = target.trimmingCharacters(in: .whitespaces)
                            guard !s.isEmpty, !t.isEmpty, fromLang != toLang else { return }
                            store.custom.insert(GlossaryTerm(fromLang: fromLang, source: s, toLang: toLang, target: t), at: 0)
                            source = ""
                            target = ""
                            focused = false
                        } label: {
                            Label("Ekle", systemImage: "plus")
                                .font(.system(size: 15, weight: .bold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.accent)
                        .disabled(source.trimmingCharacters(in: .whitespaces).isEmpty
                                  || target.trimmingCharacters(in: .whitespaces).isEmpty || fromLang == toLang)

                        ForEach(store.custom) { term in
                            HStack {
                                Text("\(AppLanguage.find(term.fromLang).flag) \(term.source)")
                                    .font(.system(size: 15, weight: .semibold))
                                Image(systemName: "arrow.right").font(.system(size: 11)).foregroundStyle(Theme.muted)
                                Text("\(AppLanguage.find(term.toLang).flag) \(term.target)")
                                    .font(.system(size: 15))
                                Spacer()
                                Button(role: .destructive) {
                                    store.custom.removeAll { $0.id == term.id }
                                } label: {
                                    Image(systemName: "trash").font(.system(size: 14))
                                }
                                .accessibilityLabel("Sil")
                            }
                            .foregroundStyle(Theme.ink)
                            .padding(.vertical, 6)
                        }
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line))
                }

                section("Kritik bilgi kontrolü") {
                    Toggle("Sayı, tutar ve olumsuzluk uyarıları", isOn: $criticalCheck)
                        .font(.system(size: 15, weight: .semibold))
                        .tint(Theme.accent)
                        .padding(14)
                        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.line))
                }
            }
            .padding(20)
        }
        .background(Theme.ground.ignoresSafeArea())
        .navigationTitle("Profesyonel")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private func preview(_ preset: GlossaryPreset) -> String {
        preset.terms.filter { $0.fromLang == "tr" }.prefix(4).map { "\($0.source) → \($0.target)" }.joined(separator: ", ")
    }

    private func langMenu(_ selection: Binding<String>) -> some View {
        Menu {
            ForEach(AppLanguage.all) { lang in
                Button("\(lang.flag)  \(lang.name)") { selection.wrappedValue = lang.id }
            }
        } label: {
            Text("\(AppLanguage.find(selection.wrappedValue).flag) \(AppLanguage.find(selection.wrappedValue).name)")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Capsule().fill(Theme.accentSoft))
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
            content()
        }
    }
}
