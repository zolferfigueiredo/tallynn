import Foundation
import Testing
@testable import Tallynn

private let now = date("2026-12-30")
private let flat = [Double](repeating: 1, count: 24)

/// Downloads by hours ago, as hourly looks find them.
private func track(_ tag: String = "v1", age: Double = 60, tracked: Double = 30, downloads: Int = 1000, _ rate: (Int) -> Int) -> Track {
    let hours = Int(min(age, tracked) * 24)
    return Track(
        tag: tag, published: now - age * 86400, tracked: now - min(age, tracked) * 86400, downloads: downloads,
        steps: (0..<min(hours, 35 * 24)).compactMap { ago in
            let count = rate(ago)
            return count > 0 ? .init(since: now - Double(ago + 1) * 3600, at: now - Double(ago) * 3600, downloads: count) : nil
        })
}

private func forecast(_ track: Track, pattern: [Double] = flat, looked: Int = 60) -> Forecast? {
    if case .forecast(let forecast) = outlook(track, pattern: pattern, looked: looked, now: now, calendar: utc) { forecast } else { nil }
}

@Test func aSteadyReleaseGoesOnTheSame() throws {
    let steady = try #require(forecast(track { _ in 2 }))
    #expect(abs(steady.total - 48) < 1)
    #expect(steady.expected.count == 24 && zip(steady.expected, steady.expected.dropFirst()).allSatisfy { $0 <= $1 })
    #expect(zip(steady.low, steady.expected).allSatisfy { $0 >= 0 && $0 < $1 } && zip(steady.high, steady.expected).allSatisfy { $0 > $1 })
}

@Test func everyDayOfTheWeekCountsAlike() throws {
    // 96 or 24 in the last day, but 34 or 86 a day over the week.
    let rising = try #require(forecast(track { $0 < 24 ? 4 : 1 })), falling = try #require(forecast(track { $0 < 24 ? 1 : 4 }))
    #expect(abs(rising.total - 34) < 1 && abs(falling.total - 86) < 1)
    let steady = try #require(forecast(track { _ in 2 })), late = try #require(forecast(track { $0 < 6 * 24 ? 2 : 0 }))
    #expect(late.total < steady.total - 2)
    #expect(forecast(track { $0 < 7 * 24 ? 2 : 50 }) == steady)  // more than a week ago
}

@Test func aNewReleaseFades() throws {
    let new = try #require(forecast(track(age: 2.5) { $0 < 24 ? 5 : 8 })), old = try #require(forecast(track { $0 < 24 ? 5 : 8 }))
    #expect(new.total < 24 * 5 && new.total < old.total)
}

@Test func tooLittleQuietAndEarly() throws {
    // Known for less than a day.
    #expect(outlook(track(tracked: 0.5) { _ in 5 }, pattern: flat, looked: 12, now: now, calendar: utc) == .tooLittle)
    // The Mac was asleep for most of the last days.
    #expect(outlook(track { _ in 5 }, pattern: flat, looked: 5, now: now, calendar: utc) == .tooLittle)
    #expect(outlook(track { $0 > 8 * 24 ? 5 : 0 }, pattern: flat, looked: 60, now: now, calendar: utc) == .quiet)
    #expect(outlook(track { _ in 0 }, pattern: flat, looked: 60, now: now, calendar: utc) == .quiet)
    // Out for 6 hours, so everything it has is known, but little.
    let early = try #require(forecast(track(age: 0.25, downloads: 30) { _ in 5 }, looked: 6))
    let settled = try #require(forecast(track { _ in 5 }))
    #expect(early.early && !settled.early)
    // Less than a week to go on: known since then, or not out for longer.
    #expect(try #require(forecast(track(tracked: 6.9) { _ in 5 })).early && #require(forecast(track(age: 3) { _ in 5 })).early)
    #expect(try !#require(forecast(track(tracked: 7) { _ in 5 })).early)
    #expect(early.deviation / early.total > settled.deviation / settled.total)
    #expect(outlook(track(age: 0.05) { _ in 5 }, pattern: flat, looked: 1, now: now, calendar: utc) == .tooLittle)
}

@Test func theDaysPatternShiftsTheHours() throws {
    // Only from 12 to 24 o'clock, UTC. It is noon now, so the next 12 hours get nearly all.
    let busy = track { ago in utc.component(.hour, from: now - (Double(ago) + 0.5) * 3600) >= 12 ? 4 : 0 }
    let pattern = dailyPattern([busy], now: now, calendar: utc)
    #expect(pattern[18] > 1.3 && pattern[6] < 0.7)
    #expect(abs(pattern.reduce(0, +) - 24) < 0.001)
    let next = try #require(forecast(busy, pattern: pattern))
    #expect(next.expected[11] > next.total * 0.65)
    #expect(dailyPattern([track(tracked: 3) { _ in 4 }], now: now, calendar: utc) == flat)  // no week yet
    #expect(dailyPattern([track { $0 % 24 == 0 ? 1 : 0 }], now: now, calendar: utc) == flat)  // too few
}

@Test func aGapInTheLooksChangesNoTotal() throws {
    // The same 48 a day, but seen once in 12 hours.
    let seldom = Track(
        tag: "v1", published: nil, tracked: now - 30 * 86400, downloads: 1000,
        steps: (0..<60).map { .init(since: now - Double($0 + 1) * 43200, at: now - Double($0) * 43200, downloads: 24) })
    #expect(abs(try #require(forecast(seldom)).total - 48) < 2)
}

@Test func aLeaderIsClearOrTooCloseToCall() throws {
    let strong = try #require(forecast(track { _ in 9 })), weak = try #require(forecast(track { _ in 1 }))
    let near = try #require(forecast(track { $0 % 10 == 0 ? 2 : 1 }))
    #expect(leader([("v1", weak), ("v2", strong)]) == .clear("v2"))
    #expect(leader([("v1", weak), ("v2", near)]) == .close("v2", "v1"))
    #expect(leader([("v1", weak)]) == .clear("v1"))
    #expect(leader([]) == nil)
}

/// 8 times out of 10, says Forecast's note. Made up releases, each with its own trend, steady or in bursts, whose next
/// day is known.
@Test func theRangeHoldsAboutEightInTen() throws {
    /// How many times it did, of `all`, for a rate by days from now.
    func share(age: Double = 60, tracked: Double = 30, bursts: Bool = false, _ shape: (inout Dice) -> (Double) -> Double) -> Double {
        var dice = Dice(state: 42), inside = 0, all = 0
        for rate in [0.3, 1, 4, 15] {
            for _ in 0..<100 {
                let shape = shape(&dice)
                func hour(_ ago: Double) -> Int {
                    let mean = min(rate * shape(-ago / 24), 200)
                    return bursts ? (Double.random(in: 0..<1, using: &dice) < 0.25 ? dice.poisson(mean * 4) : 0) : dice.poisson(mean)
                }
                guard let forecast = forecast(track(age: age, tracked: tracked) { hour(Double($0)) }) else { continue }
                let real = Double((0..<24).reduce(0) { $0 + hour(-Double($1) - 1) })
                all += 1
                if real >= forecast.low[23].rounded(.down), real <= forecast.high[23].rounded(.up) { inside += 1 }
            }
        }
        return Double(inside) / Double(all)
    }
    func fading(_ fades: ClosedRange<Double>) -> (inout Dice) -> (Double) -> Double {
        { dice in
            let fade = Double.random(in: fades, using: &dice)
            return { pow(fade, $0) }
        }
    }
    let shares = [
        share { _ in { _ in 1 } }, share(bursts: true) { _ in { _ in 1 } }, share(tracked: 2) { _ in { _ in 1 } },
        share(fading(0.85...1.1)), share(age: 5, fading(0.55...1.05)), share(age: 2.5, fading(0.4...1)), share(age: 2.5, bursts: true, fading(0.4...1)),
        // A spike in the week, one that took off, and quieter weekends.
        share { dice in
            let at = Double.random(in: -7 ... -0.1, using: &dice), size = Double.random(in: 3...12, using: &dice)
            return { $0 < at ? 1 : 1 + size * exp(at - $0) }
        },
        share { dice in
            let at = Double.random(in: -6 ... -0.5, using: &dice), size = Double.random(in: 2...6, using: &dice)
            return { $0 < at ? 1 : size }
        },
        share { dice in
            let day = Double.random(in: 0..<7, using: &dice), weekend = Double.random(in: 0.35...0.7, using: &dice)
            return { (day + $0 + 70).truncatingRemainder(dividingBy: 7) < 5 ? 1.15 : weekend }
        },
    ]
    let average = shares.reduce(0, +) / Double(shares.count)
    #expect(average > 0.78 && average < 0.87 && shares.allSatisfy { $0 > 0.68 }, "\(shares)")
}

@MainActor @Test func theStoreKeepsWhatAForecastNeeds() throws {
    let store = try Store(in: nil)
    let start = date("2026-12-28")
    func look(_ hour: Double, _ releases: GitHubRelease...) throws {
        try store.record([.init(project: "z/app", releases: releases, previous: [])], last: nil, at: start + hour * 3600, calendar: utc)
    }
    try look(0, release(1, "v1", asset(1, "App.dmg", 100), asset(2, "App.zip", 10)))
    try look(1, release(1, "v1", asset(1, "App.dmg", 103), asset(2, "App.zip", 11)))
    try look(1.2, release(1, "v1", asset(1, "App.dmg", 104), asset(2, "App.zip", 11)))
    let v2 = GitHubRelease(
        id: 2, tagName: "v2", draft: false, publishedAt: start + 1.5 * 3600, assets: [.init(id: 3, name: "App.dmg", downloadCount: 7, createdAt: start)])
    try look(2, v2, release(1, "v1", asset(1, "App.dmg", 104), asset(2, "App.zip", 11)))
    let found = try #require(try store.tracks(of: "z/app", calendar: utc))
    #expect(found.now == start + 2 * 3600 && found.looked == 3)
    #expect(found.tracks.map(\.tag) == ["v2", "v1"] && found.tracks.map(\.downloads) == [7, 115])
    #expect(found.tracks[0].tracked == start + 1.5 * 3600 && found.tracks[1].tracked == start)
    #expect(found.tracks[0].steps.map(\.downloads) == [7])
    #expect(found.tracks[1].steps.map(\.downloads) == [5])  // the two looks in one hour
    #expect(found.tracks[1].steps[0].since == start && found.tracks[1].steps[0].at == start + 1.2 * 3600)
    #expect(try store.tracks(of: "other/app") == nil)
    // Hours with a refresh, of today and the six days before.
    try look(6 * 24, release(1, "v1", asset(1, "App.dmg", 104), asset(2, "App.zip", 11)))
    #expect(try store.tracks(of: "z/app", calendar: utc)?.looked == 4)
    try look(7 * 24, release(1, "v1", asset(1, "App.dmg", 104), asset(2, "App.zip", 11)))
    #expect(try store.tracks(of: "z/app", calendar: utc)?.looked == 2)
}

@MainActor @Test func aForecastLeadsWithTheNewDownloads() throws {
    english()
    func version(_ tag: String, _ downloads: Int, _ low: Double, _ expected: Double, _ high: Double) -> ForecastView.Version {
        let all = { [Double](repeating: $0, count: 24) }
        return .init(
            track: Track(tag: tag, published: nil, tracked: now, downloads: downloads, steps: []),
            outlook: .forecast(Forecast(expected: all(expected), low: all(low), high: all(high), deviation: 1, early: false)))
    }
    let view = ForecastView(settings: SettingsModel(app: appWithHistory()))
    let little = ForecastView.Version(track: Track(tag: "v0", published: nil, tracked: now, downloads: 9, steps: []), outlook: .tooLittle)
    let ranked = view.ranked([version("v1", 350, 1, 5.2, 11.4), little, version("v2", 214, 42.9, 58.8, 75.1)])
    #expect(ranked.map(\.id) == ["v2", "v1"])
    #expect(ranked[0].words == ("+59", "(42 to 76)", "214 now, about 273 then"))
    // The note explains the range, so without one there's none.
    #expect(view.note(ranked, now)?.contains("last 7 days") == true && view.note(ranked, now)?.contains("shaded range") == true)
    #expect(view.note([], now) == nil)
    #expect(ForecastChart(versions: ranked, now: now).ends == ["7 days ago", "Now", "In 24 h"])
}

@MainActor @Test func theChartShowsTheLast7Days() {
    let chart = ForecastChart(versions: [], now: now)
    let week = chart.recorded(track { _ in 2 }), young = chart.recorded(track(age: 3) { _ in 2 })
    #expect(week.first?.date == now - 7 * 86400 && week.last?.date == now && week.last?.downloads == 7 * 48)
    #expect(young.first?.date == now - 3 * 86400 && young.last?.downloads == 3 * 48)
}
