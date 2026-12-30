import Foundation
import Testing
@testable import Tallynn

@Test func everyLanguageHasEnglishKeysAndPlaceholders() {
    let placeholders = { (text: String) in Set(text.matches(of: /\{\w+\}/).map { String($0.output) }) }
    for (language, table) in Strings.all {
        #expect(Set(table.keys) == Set(Strings.en.keys), "\(language.rawValue)")
        for (key, text) in Strings.en {
            #expect(placeholders(table[key] ?? "") == placeholders(text), "\(language.rawValue) \(key)")
        }
    }
}

@Test func fillsPlaceholdersAndFallsBackToTheKey() {
    #expect(tr("signed_in_as", ["login": "zolfer"], in: .en) == "Signed in as @zolfer")
    #expect(tr("minutes", ["n": 5], in: .pl) == "5 minut")
    #expect(tr("hour", in: .ja) == "1 時間")
    #expect(tr("no-such-key", in: .de) == "no-such-key")
}

@Test func datesAndNumbersUseTheAppsLanguageAndTheMacsRegion() {
    let mac = Locale(identifier: "en_DE"), evening = Date(timeIntervalSince1970: 1_798_659_300)  // 30 December 2026, 19:35 UTC
    for (language, month, weekday) in [(Language.ru, "дек", "ср"), (.de, "Dez", "mi"), (.en, "Dec", "wed")] {
        let locale = Locale.app(language, mac: mac), style = Date.FormatStyle(date: .abbreviated, time: .shortened, locale: locale, timeZone: .gmt)
        #expect(evening.formatted(style).contains(month) && evening.formatted(style).contains("19:35"), "\(language)")
        #expect(evening.formatted(Date.FormatStyle(locale: locale, timeZone: .gmt).weekday(.abbreviated)).lowercased().hasPrefix(weekday), "\(language)")
        #expect(1_234_567.formatted(.number.locale(locale)) == "1.234.567", "\(language)")
        #expect(locale.firstDayOfWeek == .monday && locale.region == .germany, "\(language)")
    }
    let american = evening.formatted(Date.FormatStyle(time: .shortened, locale: .app(.de, mac: Locale(identifier: "en_US")), timeZone: .gmt))
    #expect(american.contains("7:35"))
    // The Mac's own language keeps everything set there by hand.
    #expect(Locale.app(.en, mac: mac) == mac)
}
