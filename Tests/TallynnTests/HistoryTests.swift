import Foundation
import Testing
@testable import Tallynn

let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

func date(_ text: String) -> Date { try! Date(text + "T12:00:00Z", strategy: .iso8601) }

/// The page's bars, for a project whose recorded days are the ones with downloads unless told.
private func bars(_ period: Period, _ downloads: [String: Int], recorded: [String]? = nil, back: Int = 0, until now: String, calendar: Calendar = utc) -> [HistoryPoint] {
    period.points(
        downloads.map { Rise(day: $0.key, series: nil, downloads: $0.value) }, recorded: Set(recorded ?? Array(downloads.keys)),
        edges: period.edges(back: back, until: date(now), calendar: calendar), until: date(now), calendar: calendar)
}

@Test func thirtyDaysShowTheOnesNotRecorded() {
    let downloads = ["2026-12-21": 3, "2026-12-20": 4, "2026-12-14": 5, "2026-11-22": 6, "2026-11-21": 7]
    let month = bars(.month, downloads, until: "2026-12-21")
    #expect(month.count == 30)
    #expect(month.reduce(0) { $0 + $1.downloads } == 18)  // 21 November is a day too old
    #expect(month.filter { $0.state == .recorded }.map(\.downloads) == [6, 5, 4, 3])
    #expect(month.filter { $0.state == .unknown }.count == 26)
    #expect(Period.month.pages(recorded: Set(downloads.keys), until: date("2026-12-21"), calendar: utc) == [0])
}

@Test func monthsAddUpTheirDaysAcrossNewYear() {
    let downloads = ["2027-01-31": 1, "2026-12-31": 2, "2026-12-01": 3, "2026-02-01": 4, "2026-01-31": 5]
    let year = bars(.year, downloads, until: "2027-01-31")
    #expect(year.map(\.downloads) == [4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5, 1])  // January 2026 is a month too old
    #expect(year.first?.date == utc.startOfDay(for: date("2026-02-01")))
    #expect(bars(.year, downloads, back: 1, until: "2027-01-31").map(\.downloads) == [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5])
}

@Test func aWeekStartsOnItsCalendarsFirstDay() {
    var monday = utc, sunday = utc
    (monday.firstWeekday, sunday.firstWeekday) = (2, 1)
    let downloads = ["2026-12-27": 1, "2026-12-28": 2, "2026-12-30": 4]  // Sunday, Monday, Wednesday
    #expect(bars(.week, downloads, until: "2026-12-30", calendar: monday).map(\.downloads) == [2, 0, 4, 0, 0, 0, 0])
    #expect(bars(.week, downloads, until: "2026-12-30", calendar: sunday).map(\.downloads) == [1, 2, 0, 4, 0, 0, 0])
    #expect(bars(.week, downloads, back: 1, until: "2026-12-30", calendar: monday).map(\.downloads) == [0, 0, 0, 0, 0, 0, 1])
}

@Test func aZeroANotRecordedDayAndOneToComeDiffer() {
    var monday = utc
    monday.firstWeekday = 2
    let week = bars(.week, ["2026-12-28": 2], recorded: ["2026-12-28", "2026-12-30"], until: "2026-12-30", calendar: monday)
    #expect(week.map(\.state) == [.recorded, .unknown, .recorded, .toCome, .toCome, .toCome, .toCome])
}

@Test func weeksAddUpTheirDays() {
    var monday = utc
    monday.firstWeekday = 2
    let weeks = bars(.weeks, ["2026-12-30": 1, "2026-12-28": 2, "2026-12-27": 4, "2026-10-12": 8, "2026-10-11": 16], until: "2026-12-30", calendar: monday)
    #expect(weeks.map(\.downloads) == [8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 4, 3])
    #expect(weeks.map(\.state).filter { $0 == .unknown }.count == 9)
}

@Test func onlyPagesWithSomethingRecordedAreOffered() {
    var monday = utc
    monday.firstWeekday = 2
    let now = date("2026-12-30")
    let recorded: Set = ["2026-12-30", "2026-12-07", "2026-12-08", "2026-11-22", "2022-01-01"]
    #expect(Period.week.pages(recorded: recorded, until: now, calendar: monday) == [0, 3, 6, 261])
    #expect(Period.weeks.pages(recorded: recorded, until: now, calendar: monday) == [0, 21])
    #expect(Period.year.pages(recorded: recorded, until: now, calendar: monday) == [0, 4])
    for period in [Period.week, .weeks, .year] { #expect(period.pages(recorded: [], until: now, calendar: monday) == [0]) }
}

@MainActor @Test func fiveYearsAreTheMost() throws {
    let store = try Store(in: nil, old: ["z/app": Dictionary(uniqueKeysWithValues: (2016...2026).map { ("\($0)-06-01", 1) })])
    try store.look([release(1, "v1", asset(1, "App.dmg", 1))], at: "2026-12-30")
    let recorded = try store.recordedDays(of: "z/app")
    #expect(recorded.sorted() == ["2022-06-01", "2023-06-01", "2024-06-01", "2025-06-01", "2026-06-01", "2026-12-30"])
    #expect(Period.year.pages(recorded: recorded, until: date("2026-12-30"), calendar: utc) == [0, 1, 2, 3, 4])
}

@MainActor @Test func aRepositoryOfOnesOwnAddedWhileSignedOutHasItsHistory() throws {
    let app = appWithHistory(), files = [release(1, "v1", asset(1, "App.dmg", 102))]
    app.disconnect(.signedOut)
    app.show("z/app", true)
    app.apply(.success(["z/app": files]))
    app.apply(.success(["z/app": files]))
    let settings = SettingsModel(app: app)
    #expect(settings.countedRepos == ["z/app"] && app.shortName("z/app") == "z/app")
    let points = try #require(HistoryView(settings: settings, period: .month).load().points["z/app"])
    #expect(points.last?.state == .recorded)
}

@MainActor @Test func separateFilesAddUpToMix() throws {
    let store = try Store(in: nil, old: ["z/app": ["2026-12-20": 5]])
    try store.look([release(1, "v1", asset(1, "App-1.dmg", 10), asset(2, "App-1.zip", 90))], at: "2026-12-20")
    try store.look(
        [
            release(2, "v2", published: "2026-12-21", asset(3, "App-2.dmg", 4, created: "2026-12-21")),
            release(1, "v1", asset(1, "App-1.dmg", 12), asset(2, "App-1.zip", 91)),
        ], at: "2026-12-21")
    let rises = try store.rises(of: "z/app")
    #expect(rises.contains(Rise(day: "2026-12-21", series: "App.dmg", downloads: 6)))  // v1's and v2's
    #expect(rises.contains(Rise(day: "2026-12-21", series: "App.zip", downloads: 1)))
    #expect(rises.contains(Rise(day: "2026-12-20", series: nil, downloads: 5)))
    #expect(rises.reduce(0) { $0 + $1.downloads } == 12)
    #expect(try store.series(of: "z/app") == ["App.zip", "App.dmg"])
}

@Test func weeksStartOnSundayWhateverTheRegion() {
    for period in [Period.week, .weeks] {
        let first = period.edges(back: 0, until: date("2026-12-31"))[0]
        #expect(Calendar.days.component(.weekday, from: first) == 1)
    }
}
