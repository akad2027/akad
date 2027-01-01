// Talk & Translate · v0.14
// Sektör sözlüğü: teknik terimler çeviriden önce istenen karşılıkla değiştirilir (ör. pastal → marker).
// Kritik bilgi kontrolü: sayılar, tutarlar, para birimleri ve olumsuzluklar çeviride kaybolmuş mu?
import Foundation

struct GlossaryTerm: Codable, Identifiable, Hashable {
    var id = UUID()
    var fromLang: String
    var source: String
    var toLang: String
    var target: String
}

struct GlossaryPreset: Identifiable {
    let id: String
    let title: String
    let icon: String
    let terms: [GlossaryTerm]

    private static func pair(_ tr: String, _ en: String) -> [GlossaryTerm] {
        [GlossaryTerm(fromLang: "tr", source: tr, toLang: "en", target: en),
         GlossaryTerm(fromLang: "en", source: en, toLang: "tr", target: tr)]
    }

    static let all: [GlossaryPreset] = [
        GlossaryPreset(id: "automation", title: "Makine otomasyonu", icon: "gearshape.2.fill", terms:
            pair("servo sürücü", "servo drive") + pair("servo motor", "servo motor") + pair("hareket kontrol", "motion control")
            + pair("eksen", "axis") + pair("enkoder", "encoder") + pair("referans alma", "homing")
            + pair("tork", "torque") + pair("redüktör", "gearbox") + pair("kam profili", "cam profile")
            + pair("uçan testere", "flying saw") + pair("etiketleme", "labelling") + pair("PLC", "PLC")
            + pair("EtherCAT", "EtherCAT") + pair("operatör paneli", "HMI")),
        GlossaryPreset(id: "textile", title: "Tekstil ve kesim", icon: "scissors", terms:
            pair("pastal", "marker") + pair("serim", "spreading") + pair("çentik", "notch")
            + pair("kesim masası", "cutting table") + pair("kumaş topu", "fabric roll")
            + pair("pastal planı", "marker plan") + pair("vakum", "vacuum")),
        GlossaryPreset(id: "trade", title: "Dış ticaret", icon: "shippingbox.fill", terms:
            pair("proforma fatura", "proforma invoice") + pair("teslim süresi", "lead time") + pair("gümrük", "customs")
            + pair("navlun", "freight") + pair("peşin ödeme", "advance payment") + pair("akreditif", "letter of credit")
            + pair("menşe şahadetnamesi", "certificate of origin") + pair("teklif", "quotation"))
    ]
}

@MainActor
final class GlossaryStore: ObservableObject {
    static let shared = GlossaryStore()

    @Published var enabledPresets: Set<String> {
        didSet { UserDefaults.standard.set(Array(enabledPresets), forKey: "glossaryPresets") }
    }
    @Published var custom: [GlossaryTerm] {
        didSet {
            if let data = try? JSONEncoder().encode(custom) {
                UserDefaults.standard.set(data, forKey: "glossaryCustom")
            }
        }
    }

    private init() {
        enabledPresets = Set(UserDefaults.standard.stringArray(forKey: "glossaryPresets") ?? [])
        if let data = UserDefaults.standard.data(forKey: "glossaryCustom"),
           let terms = try? JSONDecoder().decode([GlossaryTerm].self, from: data) {
            custom = terms
        } else {
            custom = []
        }
    }

    /// Bu dil çiftinde geçerli terimler (uzun terimler önce, "pastal planı" "pastal"dan önce gelsin)
    func terms(from: String, to: String) -> [GlossaryTerm] {
        let presetTerms = GlossaryPreset.all.filter { enabledPresets.contains($0.id) }.flatMap(\.terms)
        return (custom + presetTerms)
            .filter { $0.fromLang == from && $0.toLang == to && !$0.source.isEmpty && !$0.target.isEmpty }
            .sorted { $0.source.count > $1.source.count }
    }

    /// Çeviriden önce terimleri hedef karşılıklarıyla değiştirir.
    func apply(_ text: String, from: String, to: String) -> String {
        var result = text
        for term in terms(from: from, to: to) where term.source.lowercased() != term.target.lowercased() {
            let escaped = NSRegularExpression.escapedPattern(for: term.source)
            // Türkçe ekleri koru: "pastalı", "pastalın" → "marker" (kelimenin başı eşleşir)
            let pattern = from == "tr" ? "(?<![\\p{L}\\d])\(escaped)[\\p{L}]{0,4}(?![\\p{L}\\d])"
                                       : "(?<![\\p{L}\\d])\(escaped)(?![\\p{L}\\d])"
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(in: result, range: range,
                                                    withTemplate: NSRegularExpression.escapedTemplate(for: term.target))
        }
        return result
    }
}

// MARK: - Kritik bilgi kontrolü

enum CriticalCheck {
    /// Orijinalde olup çeviride bulunamayan kritik bilgiler (kısa uyarılar, Türkçe)
    static func warnings(original: String, translated: String, from: String, to: String) -> [String] {
        guard !original.isEmpty, !translated.isEmpty else { return [] }
        var out: [String] = []

        let a = numbers(in: original), b = Set(numbers(in: translated))
        let missing = a.filter { !b.contains($0) }
        if !missing.isEmpty {
            out.append("Sayı kontrol: \(missing.prefix(3).joined(separator: ", "))")
        }

        let currencies: [(String, [String])] = [
            ("EUR", ["€", "eur", "euro", "avro"]), ("USD", ["$", "usd", "dollar", "dolar"]),
            ("TL", ["₺", "tl", "lira"]), ("GBP", ["£", "gbp", "pound", "sterlin"])
        ]
        let lowO = original.lowercased(), lowT = translated.lowercased()
        for (code, marks) in currencies where marks.contains(where: { contains(lowO, $0) })
            && !marks.contains(where: { contains(lowT, $0) }) {
            out.append("Para birimi kontrol: \(code)")
        }

        if isNegative(original, lang: from) != isNegative(translated, lang: to),
           supportsNegation(from), supportsNegation(to) {
            out.append("Olumsuzluk kontrol: anlam tersine dönmüş olabilir")
        }
        return out
    }

    /// "15.000", "15,000", "15000" aynı sayı sayılır.
    private static func numbers(in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: "\\d[\\d.,]*\\d|\\d") else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            guard let r = Range(match.range, in: text) else { return nil }
            var s = String(text[r])
            // binlik ayraçları kaldır; ondalık ayraç olarak son ayırıcıdan sonraki 1–2 haneyi koru
            let parts = s.split(whereSeparator: { $0 == "." || $0 == "," }).map(String.init)
            if parts.count > 1, let last = parts.last, last.count <= 2 {
                s = parts.dropLast().joined() + "." + last
            } else {
                s = parts.joined()
            }
            return s
        }
    }

    private static func contains(_ text: String, _ mark: String) -> Bool {
        if mark.count <= 1 || mark.unicodeScalars.contains(where: { !CharacterSet.letters.contains($0) }) {
            return text.contains(mark)
        }
        return text.range(of: "(?<![\\p{L}])\(NSRegularExpression.escapedPattern(for: mark))(?![\\p{L}])",
                          options: .regularExpression) != nil
    }

    private static func supportsNegation(_ lang: String) -> Bool { ["tr", "en", "it", "de", "fr", "es"].contains(lang) }

    private static func isNegative(_ text: String, lang: String) -> Bool {
        let t = " " + text.lowercased() + " "
        let patterns: [String]
        switch lang {
        case "tr":
            patterns = ["(?<![\\p{L}])(değil|yok|olmaz|hayır|asla|hiç)", "\\p{L}+(m[ae]z|m[ıiuü]yor|m[ae]d[ıi]|m[ae]y[ae]c|m[ae]m[ıiuü]ş|m[ae]yın|m[ae]y[ıi]n)(?![\\p{L}])"]
        case "en":
            patterns = ["(?<![\\p{L}])(not|no|never|cannot|none|nothing)(?![\\p{L}])", "n't(?![\\p{L}])"]
        case "it":
            patterns = ["(?<![\\p{L}])(non|mai|nessun[oa]?|niente)(?![\\p{L}])"]
        case "de":
            patterns = ["(?<![\\p{L}])(nicht|kein|keine|keinen|nie|niemals|nein)(?![\\p{L}])"]
        case "fr":
            patterns = ["(?<![\\p{L}])(pas|jamais|aucun|aucune|rien)(?![\\p{L}])"]
        case "es":
            patterns = ["(?<![\\p{L}])(no|nunca|ningún|ninguna|nada|jamás)(?![\\p{L}])"]
        default:
            return false
        }
        return patterns.contains { t.range(of: $0, options: .regularExpression) != nil }
    }
}
