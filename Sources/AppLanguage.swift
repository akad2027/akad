// Talk & Translate · v0.15
import Foundation

struct AppLanguage: Identifiable, Hashable {
    /// Çeviri motorunun dil kodu (ör. "tr", "en")
    let id: String
    /// Türkçe adı (menülerde)
    let name: String
    /// Kendi dilindeki adı (karşı tarafın ekranında)
    let native: String
    /// Konuşma tanıma ve sesli okuma için bölge kodu
    let locale: String
    /// Karşı tarafın ekranındaki yönlendirmeler, kendi dilinde
    let tapToSpeak: String
    let listening: String

    var language: Locale.Language { Locale.Language(identifier: id) }

    /// Diğer taraf konuşurken ya da çeviri okunurken o tarafa gösterilen "bekleyin"
    var pleaseWait: String {
        ["tr": "Lütfen bekleyin…", "en": "Please wait…", "it": "Attendi, per favore…", "de": "Bitte warten…",
         "fr": "Veuillez patienter…", "es": "Espere, por favor…", "ru": "Пожалуйста, подождите…",
         "ar": "يرجى الانتظار…"][id] ?? "Please wait…"
    }

    /// "Tekrar oku" düğmesinin o dildeki adı (karşı taraf kendi dilinde görür)
    var repeatLabel: String {
        ["tr": "Tekrar", "en": "Repeat", "it": "Ripeti", "de": "Wiederholen", "fr": "Répéter",
         "es": "Repetir", "ru": "Повторить", "ar": "كرر"][id] ?? "Repeat"
    }

    /// Altyazı ve kartlarda gösterilen bayrak
    var flag: String {
        ["tr": "🇹🇷", "en": "🇬🇧", "it": "🇮🇹", "de": "🇩🇪", "fr": "🇫🇷",
         "es": "🇪🇸", "ru": "🇷🇺", "ar": "🇸🇦"][id] ?? "🌐"
    }

    static let all: [AppLanguage] = [
        AppLanguage(id: "tr", name: "Türkçe", native: "Türkçe", locale: "tr-TR",
                    tapToSpeak: "Konuşmak için dokunun", listening: "Dinliyorum…"),
        AppLanguage(id: "en", name: "İngilizce", native: "English", locale: "en-US",
                    tapToSpeak: "Tap to speak", listening: "Listening…"),
        AppLanguage(id: "it", name: "İtalyanca", native: "Italiano", locale: "it-IT",
                    tapToSpeak: "Tocca per parlare", listening: "Ascolto…"),
        AppLanguage(id: "de", name: "Almanca", native: "Deutsch", locale: "de-DE",
                    tapToSpeak: "Zum Sprechen tippen", listening: "Ich höre zu…"),
        AppLanguage(id: "fr", name: "Fransızca", native: "Français", locale: "fr-FR",
                    tapToSpeak: "Touchez pour parler", listening: "J’écoute…"),
        AppLanguage(id: "es", name: "İspanyolca", native: "Español", locale: "es-ES",
                    tapToSpeak: "Toca para hablar", listening: "Escuchando…"),
        AppLanguage(id: "ru", name: "Rusça", native: "Русский", locale: "ru-RU",
                    tapToSpeak: "Нажмите, чтобы говорить", listening: "Слушаю…"),
        AppLanguage(id: "ar", name: "Arapça", native: "العربية", locale: "ar-SA",
                    tapToSpeak: "اضغط للتحدث", listening: "أستمع…")
    ]

    static func find(_ id: String) -> AppLanguage {
        all.first { $0.id == id } ?? all[0]
    }
}
