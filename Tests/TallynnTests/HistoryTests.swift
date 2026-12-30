import Foundation
import Testing
@testable import Tallynn

let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

func date(_ text: String) -> Date { try! Date(text + "T12:00:00Z", strategy: .iso8601) }

@Test func barsCoverTheLastDaysWithZerosBetween() {
    let downloads = ["2026-12-21": 3, "2026-12-20": 4, "2026-12-14": 5, "2026-11-22": 6, "2026-11-21": 7]
    let week = daily(downloads, days: 7, until: date("2026-12-21"), calendar: utc)
    #expect(week.map(\.downloads) == [0, 0, 0, 0, 0, 4, 3])
    #expect(week.first?.date == utc.startOfDay(for: date("2026-12-15")))
    let month = daily(downloads, days: 30, until: date("2026-12-21"), calendar: utc)
    #expect(month.count == 30)
    #expect(month.reduce(0) { $0 + $1.downloads } == 18)  // 21 November is a day too old
}

@Test func monthsAddUpTheirDaysAcrossNewYear() {
    let downloads = ["2027-01-31": 1, "2026-12-31": 2, "2026-12-01": 3, "2026-02-01": 4, "2026-01-31": 5]
    let year = monthly(downloads, months: 12, until: date("2027-01-31"), calendar: utc)
    #expect(year.map(\.downloads) == [4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5, 1])  // January 2026 is a month too old
    #expect(year.first?.date == utc.startOfDay(for: date("2026-02-01")))
}
