import Foundation

/// The languages the app speaks, in the website's order.
nonisolated enum Language: String, CaseIterable {
    case de, en, es, fr, it, pl, pt, ru, uk, zh, ja, ko

    var name: String {
        switch self {
        case .de: "Deutsch"
        case .en: "English"
        case .es: "Español"
        case .fr: "Français"
        case .it: "Italiano"
        case .pl: "Polski"
        case .pt: "Português"
        case .ru: "Русский"
        case .uk: "Українська"
        case .zh: "中文"
        case .ja: "日本語"
        case .ko: "한국어"
        }
    }

    /// An emoji, not a drawn flag, as in ClaudioStat. Portuguese shows Brazil's.
    var flag: String {
        switch self {
        case .de: "🇩🇪"
        case .en: "🇬🇧"
        case .es: "🇪🇸"
        case .fr: "🇫🇷"
        case .it: "🇮🇹"
        case .pl: "🇵🇱"
        case .pt: "🇧🇷"
        case .ru: "🇷🇺"
        case .uk: "🇺🇦"
        case .zh: "🇨🇳"
        case .ja: "🇯🇵"
        case .ko: "🇰🇷"
        }
    }

    /// The one picked in Settings, else the Mac's.
    static var current: Language {
        UserDefaults.standard.string(forKey: "language").flatMap(Language.init) ?? system
    }

    /// The first of the Mac's preferred languages the app speaks, else English.
    static var system: Language {
        Locale.preferredLanguages.lazy.compactMap { Language(rawValue: String($0.prefix(2)).lowercased()) }.first ?? .en
    }
}

/// Every string the app shows, by language and then by key. Each language's table is in Strings/.
nonisolated enum Strings {
    static let all: [Language: [String: String]] = [
        .de: de, .en: en, .es: es, .fr: fr, .it: it, .pl: pl,
        .pt: pt, .ru: ru, .uk: uk, .zh: zh, .ja: ja, .ko: ko,
    ]
}

/// The string for `key` in the current language, English if that language lacks it, with each {name} filled in.
nonisolated func tr(_ key: String, _ values: [String: Any] = [:], in language: Language = .current) -> String {
    var text = Strings.all[language]?[key] ?? Strings.en[key] ?? key
    for (name, value) in values { text = text.replacingOccurrences(of: "{\(name)}", with: "\(value)") }
    return text
}

extension Locale {
    /// For every date and number a person reads: the app's language with the Mac's region, so its first weekday, its
    /// clock and its separators stay.
    nonisolated static func app(_ language: Tallynn.Language = .current, mac: Locale = .current) -> Locale {
        guard mac.language.languageCode?.identifier != language.rawValue else { return mac }
        var parts = Locale.Components(locale: mac)
        parts.languageComponents = Locale.Language.Components(languageCode: Locale.LanguageCode(language.rawValue))
        parts.region = mac.region
        return Locale(components: parts)
    }
}

/// A count as `Locale.app` writes it: "1.234".
nonisolated func number(_ count: Int, in language: Language = .current) -> String { count.formatted(.number.locale(.app(language))) }
