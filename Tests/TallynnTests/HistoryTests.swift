import Foundation
import Testing
@testable import Tallynn

let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

func date(_ text: String) -> Date { try! Date(text + "T12:00:00Z", strategy: .iso8601) }

@Test func aRefreshAddsItsNewDownloadsToItsDay() {
    let found = [Change(repo: "a", tag: "v2", old: 10, new: 14), Change(repo: "b", tag: "v1", old: 0, new: 3),
                 Change(repo: "b", tag: "v0", old: 5, new: 4)]  // a drop isn't a download
    var history = recording(found, at: date("2026-12-21"), in: [:], calendar: utc)
    #expect(history == ["2026-12-21": 7])
    history = recording([Change(repo: "a", tag: "v2", old: 14, new: 16)], at: date("2026-12-21"), in: history, calendar: utc)
    #expect(history == ["2026-12-21": 9])
}

@Test func daysOverAYearOldAreForgotten() {
    let history = recording([Change(repo: "a", tag: "v1", old: 0, new: 1)], at: date("2026-12-21"),
                            in: ["2025-12-19": 5, "2025-12-20": 6, "2026-06-01": 2], calendar: utc)
    #expect(history == ["2025-12-20": 6, "2026-06-01": 2, "2026-12-21": 1])
}

@Test func totalsAndBarsCoverTheLastDaysAndMonths() {
    let history: History = ["2026-12-21": 3, "2026-12-20": 4, "2026-12-14": 5, "2026-11-22": 6, "2026-01-05": 7, "2025-12-31": 8]
    let now = date("2026-12-21")
    #expect(downloads(history, days: 1, until: now, calendar: utc) == 3)
    #expect(downloads(history, days: 7, until: now, calendar: utc) == 7)
    #expect(downloads(history, days: 8, until: now, calendar: utc) == 12)
    #expect(downloads(history, days: 30, until: now, calendar: utc) == 18)
    let days = daily(history, days: 30, until: now, calendar: utc)
    #expect(days.count == 30)
    #expect(days.last?.downloads == 3)
    #expect(days.first?.date == utc.startOfDay(for: date("2026-11-22")))
    let months = monthly(history, until: now, calendar: utc)
    #expect(months.map(\.downloads) == [7, 0, 0, 0, 0, 0, 0, 0, 0, 0, 6, 12])  // January to December, last year's left out
}
