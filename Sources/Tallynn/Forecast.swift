import Charts
import SwiftUI

/// A release's downloads as Tallynn saw them come in.
nonisolated struct Track {
    /// Some downloads made between two looks.
    struct Step {
        let since: Date, at: Date
        let downloads: Int
    }

    let tag: String
    let published: Date?
    /// When Tallynn first knew its count: as it came out, or at the first look.
    let tracked: Date
    /// GitHub's count at the last look.
    let downloads: Int
    let steps: [Step]
}

/// The new downloads estimated for each of the next 24 hours, added up. Never a count from GitHub.
nonisolated struct Forecast: Equatable {
    let expected: [Double]
    /// About 8 times out of 10 the real number is in between.
    let low: [Double], high: [Double]
    let deviation: Double
    /// From less than 7 days, so a rougher one.
    let early: Bool

    var total: Double { expected.last ?? 0 }
}

nonisolated enum Outlook: Equatable {
    case forecast(Forecast)
    case quiet  // no downloads for a week, or since it is tracked
    case tooLittle
}

nonisolated enum Leader: Equatable {
    case clear(String)
    case close(String, String)
}

/// How a project's downloads spread over the day, 1 being the average hour, or all 1 until a week shows it. Pulled
/// halfway to flat, as a few downloads at one hour are no habit.
nonisolated func dailyPattern(_ tracks: [Track], now: Date, calendar: Calendar = .days) -> [Double] {
    let flat = [Double](repeating: 1, count: 24)
    guard let first = tracks.map(\.tracked).min(), now.timeIntervalSince(first) >= 7 * 86400 else { return flat }
    var hours = [Double](repeating: 0, count: 24)
    // A step over a longer gap doesn't say when its downloads came.
    for step in tracks.flatMap(\.steps) where step.at.timeIntervalSince(step.since) <= 2 * 3600 {
        let middle = step.since + step.at.timeIntervalSince(step.since) / 2
        hours[calendar.component(.hour, from: middle)] += Double(step.downloads)
    }
    let mean = hours.reduce(0, +) / 24
    guard mean * 24 >= 50 else { return flat }
    return hours.indices.map { ((hours[($0 + 23) % 24] + hours[$0] + hours[($0 + 1) % 24]) / 3 + mean) / (2 * mean) }
}

/// A release's next 24 hours from its last 7 days, or as many as it is known, each day counting alike: their rate,
/// spread by the project's daily pattern, and fading as downloads usually do at its age. `looked` is how many hours of
/// those days had a refresh.
nonisolated func outlook(_ track: Track, pattern: [Double], looked: Int, now: Date, calendar: Calendar = .days) -> Outlook {
    let hours = min(now.timeIntervalSince(track.tracked) / 3600, 7 * 24)
    var recent = [Double](repeating: 0, count: 7 * 24)  // downloads by hours ago
    for step in track.steps where step.at <= now + 60 {
        let from = now.timeIntervalSince(step.at) / 3600, to = max(from + 1 / 60, now.timeIntervalSince(max(step.since, track.tracked)) / 3600)
        for hour in Int(max(0, from))..<max(Int(max(0, from)), min(recent.count, Int(to.rounded(.up)))) {
            recent[hour] += Double(step.downloads) * max(0, min(to, Double(hour + 1)) - max(from, Double(hour))) / (to - from)
        }
    }
    let age = track.published.map { now.timeIntervalSince($0) / 86400 } ?? .infinity
    let justOut = age < 1 && hours < 24, week = recent.reduce(0, +)
    if justOut {
        guard hours >= 3, week >= 3 else { return .tooLittle }
    } else {
        guard hours >= 24 else { return .tooLittle }
        guard week >= 0.5 else { return .quiet }
        guard looked >= 12 else { return .tooLittle }
    }

    func usual(_ hoursFromNow: Double) -> Double { pattern[calendar.component(.hour, from: now + hoursFromNow * 3600)] }
    let fade = age < 3 ? 0.7 : age < 7 ? 0.85 : age < 30 ? 0.95 : 1  // how much of a day's rate is usually left the next
    /// Downloads an hour, as of now.
    func rate(_ latest: Int) -> Double {
        var exposure = 0.0
        for hour in 0..<min(latest, Int(hours.rounded(.up))) {
            exposure += min(1, hours - Double(hour)) * usual(-Double(hour) - 0.5) * pow(fade, -(Double(hour) + 0.5) / 24)
        }
        return recent.prefix(latest).reduce(0, +) / exposure
    }
    let lastDay = rate(24), rate = rate(7 * 24)

    // Downloads come in bursts: how much more the 6-hour sums vary than chance alone would make them, starting from 1.5
    // while there are few.
    let blocks = stride(from: 0, to: Int(hours) / 6 * 6, by: 6).map { recent[$0..<$0 + 6].reduce(0, +) }
    let mean = max(blocks.reduce(0, +), 0.5) / Double(max(1, blocks.count))
    let bursts = max(1, (blocks.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / mean + 1.5 * 4) / Double(blocks.count + 3))
    // How unsure the rate is: more with few downloads, when the last day was unlike the others, and while it fades fast.
    let apart = (lastDay - rate) / rate
    let unsure = bursts / (week + 1) + apart * apart + (age < 7 ? 0.1 : 0.05)

    var expected: [Double] = [], deviations: [Double] = [], sum = 0.0
    for hour in 0..<24 {
        let ahead = Double(hour) + 0.5
        sum += rate * pow(fade, ahead / 24) * usual(ahead)
        expected.append(sum)
        // 0.75 makes the range hold 8 times out of 10 in made up releases of many kinds.
        deviations.append((bursts * sum + sum * sum * unsure).squareRoot() * 0.75 * (justOut ? 1.6 : 1))
    }
    return .forecast(
        Forecast(
            expected: expected, low: zip(expected, deviations).map { max(0, $0 - 1.25 * $1) },
            high: zip(expected, deviations).map { $0 + 1.25 * $1 }, deviation: deviations[23], early: hours < 7 * 24))
}

/// The version expected to get the most downloads, or two that could: clear when it leads 8 times out of 10. nil when
/// hardly any are expected.
nonisolated func leader(_ forecasts: [(tag: String, forecast: Forecast)]) -> Leader? {
    let sorted = forecasts.sorted { $0.forecast.total > $1.forecast.total }
    guard let first = sorted.first, first.forecast.total >= 0.5 else { return nil }
    guard sorted.count > 1 else { return .clear(first.tag) }
    let second = sorted[1], a = first.forecast, b = second.forecast
    let lead = (a.total - b.total) / (a.deviation * a.deviation + b.deviation * b.deviation).squareRoot()
    return lead >= 0.84 ? .clear(first.tag) : .close(first.tag, second.tag)
}

/// Settings' Forecast tab: a project's versions over the last 7 days, recorded, and the next 24 hours, estimated.
struct ForecastView: View {
    let settings: SettingsModel

    struct Version: Identifiable {
        let track: Track
        let outlook: Outlook
        var color = SeriesColor.other
        var id: String { track.tag }
        var forecast: Forecast? { if case .forecast(let forecast) = outlook { forecast } else { nil } }

        /// "+59", its new downloads in the next 24 hours, "(42 to 76)", and "214 now, about 273 then".
        var words: (gain: String, range: String, counts: String) {
            let gain = Int((forecast?.total ?? 0).rounded()), low = Int(forecast?.low.last ?? 0), high = Int((forecast?.high.last ?? 0).rounded(.up))
            return (
                "+\(number(gain))", "(\(tr("forecast_range", ["from": number(low), "to": number(high)])))",
                tr("forecast_then", ["now": number(track.downloads), "then": number(track.downloads + gain)])
            )
        }
    }

    var body: some View {
        let _ = settings.refreshes
        let (versions, now) = load()
        let forecasts = ranked(versions)
        Form {
            Section {
                if settings.project != nil { ProjectPicker(settings: settings) }
            }
            Section {
                if let repo = settings.project, case let all = settings.versions(of: repo), !all.isEmpty, all.allSatisfy(\.skipped) {
                    Text(tr("all_skipped"))
                } else if forecasts.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(versions.contains { $0.outlook == .tooLittle } || versions.isEmpty ? tr("forecast_little") : tr("forecast_quiet"))
                        Text(tr("forecast_little_text")).font(.callout).foregroundStyle(.secondary)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        if versions.count > 1 { headline(forecasts) }
                        ForecastChart(versions: forecasts, now: now)
                    }
                    .padding(.vertical, 4)
                    ForEach(forecasts) { row($0) }
                }
                let quiet = versions.filter { $0.outlook == .quiet }.map(\.track.tag), little = versions.filter { $0.outlook == .tooLittle }.map(\.track.tag)
                if !forecasts.isEmpty, !little.isEmpty { others(tr("forecast_little"), little) }
                if !quiet.isEmpty, quiet.count < versions.count { others(tr("forecast_quiet"), quiet) }
            } footer: {
                if let note = note(forecasts, now) { Text(note).sectionNote() }
            }
        }
        .formStyle(.grouped)
        .id(settings.language)  // a new language redraws every row, not only those with new numbers
        .frame(width: settingsWidth)
        .frame(maxHeight: 640)
    }

    /// The ones with an estimate, the one expected to get the most new downloads first.
    func ranked(_ versions: [Version]) -> [Version] {
        versions.filter { $0.forecast != nil }.sorted { ($0.forecast?.total ?? 0) > ($1.forecast?.total ?? 0) }
    }

    /// What the chart's shaded range is, when there is one.
    func note(_ forecasts: [Version], _ now: Date) -> String? {
        forecasts.isEmpty ? nil : tr("forecast_note", ["time": now.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: .app()))])
    }

    /// The versions, newest first, as of the last look at the project.
    func load() -> ([Version], Date) {
        guard let repo = settings.project, let found = try? settings.app.store.tracks(of: settings.app.fullName(repo)) else { return ([], .now) }
        // Its next 24 hours are over.
        guard found.now > .now - 86400 else { return ([], found.now) }
        let pattern = dailyPattern(found.tracks, now: found.now)
        var versions = found.tracks.map { Version(track: $0, outlook: outlook($0, pattern: pattern, looked: found.looked, now: found.now)) }
        // The colors go to the ones expected to get the most, but in the order of the versions, so they don't swap as
        // the estimates move.
        let top = Set(ranked(versions).prefix(SeriesColor.all.count).map(\.id))
        var colors = SeriesColor.all.makeIterator()
        for index in versions.indices where top.contains(versions[index].id) { versions[index].color = colors.next() ?? SeriesColor.other }
        return (versions, found.now)
    }

    @ViewBuilder func headline(_ forecasts: [Version]) -> some View {
        switch leader(forecasts.compactMap { version in version.forecast.map { (version.id, $0) } }) {
        case .clear(let tag): Text(tr("forecast_leader", ["tag": tag])).font(.headline)
        case .close(let first, let second): Text(tr("forecast_close", ["a": first, "b": second])).font(.headline)
        case nil: Text(tr("forecast_hardly")).font(.headline)
        }
    }

    func row(_ version: Version) -> some View {
        let words = version.words
        return HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(version.color).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 0) {
                Text(version.track.tag).lineLimit(1).truncationMode(.middle)
                Text(words.counts).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(words.gain).font(.headline)
                    Text(words.range).foregroundStyle(.secondary)
                }
                .monospacedDigit()
                Text(tr(version.forecast?.early == true ? "forecast_early" : "estimate")).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    func others(_ title: String, _ tags: [String]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.callout)
            Text(tags.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// New downloads from 7 days ago: solid as recorded up to the last look, then dashed as estimated, in its range.
struct ForecastChart: View {
    let versions: [ForecastView.Version]
    let now: Date

    /// Or in the app's own window the chart's scale grows to fit the labels, though they are above it.
    let above = AnnotationOverflowResolution(x: .disabled, y: .disabled)

    var body: some View {
        Chart {
            ForEach(versions) { version in
                let recorded = recorded(version.track)
                let sofar = recorded.last?.downloads ?? 0
                if let forecast = version.forecast {
                    ForEach(0..<25, id: \.self) { hour in
                        AreaMark(
                            x: .value(tr("date"), now + Double(hour) * 3600), yStart: .value(tr("estimate"), sofar + (hour == 0 ? 0 : forecast.low[hour - 1])),
                            yEnd: .value(tr("estimate"), sofar + (hour == 0 ? 0 : forecast.high[hour - 1])), series: .value(tr("version", ["version": ""]), "range \(version.id)")
                        )
                        .foregroundStyle(version.color.opacity(0.14))
                    }
                    ForEach(0..<25, id: \.self) { hour in
                        LineMark(
                            x: .value(tr("date"), now + Double(hour) * 3600), y: .value(tr("estimate"), sofar + (hour == 0 ? 0 : forecast.expected[hour - 1])),
                            series: .value(tr("version", ["version": ""]), "estimate \(version.id)")
                        )
                        .foregroundStyle(version.color)
                        .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 4]))
                    }
                }
                ForEach(recorded.indices, id: \.self) { index in
                    LineMark(
                        x: .value(tr("date"), recorded[index].date), y: .value(tr("downloads"), recorded[index].downloads),
                        series: .value(tr("version", ["version": ""]), version.id)
                    )
                    .foregroundStyle(version.color)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
            }
            RuleMark(x: .value(tr("date"), now))
                .foregroundStyle(Color.secondary)
                .lineStyle(StrokeStyle(lineWidth: 1))
                .annotation(position: .topLeading, spacing: 7, overflowResolution: above) { Text(tr("recorded")).font(.caption).foregroundStyle(.secondary).padding(.trailing, 6) }
                .annotation(position: .topTrailing, spacing: 7, overflowResolution: above) { Text(tr("estimate")).font(.caption).foregroundStyle(.secondary).padding(.leading, 6) }
        }
        .chartXScale(domain: start...now + 86400)
        .chartXAxis {
            AxisMarks(values: (1..<7).map { start + Double($0) * 86400 }) { _ in AxisGridLine() }
            AxisMarks(values: [now + 86400]) { _ in AxisGridLine() }
            AxisMarks(values: [start, now]) { value in
                AxisGridLine()
                AxisValueLabel(centered: false, anchor: [.topLeading, .topTrailing][value.index], horizontalSpacing: 0) { end(value.index) }
            }
        }
        .chartYAxis { AxisMarks(format: FloatingPointFormatStyle<Double>(locale: .app()), values: .automatic(desiredCount: 4)) }
        // The y axis's name, but as the x axis's: on the left the y axis's own takes a column from the plot.
        .chartXAxisLabel(tr("new_downloads"), position: .top, alignment: .leading, spacing: 7)
        .frame(height: 190)
        // Not an axis label: a day is too narrow for it in some languages, and Charts drops one that passes the plot's edge.
        .overlay(alignment: .bottomTrailing) { end(2) }
        .accessibilityLabel(tr("forecast"))
    }

    var start: Date { now - 7 * 86400 }

    /// The two ends of the axis and now: a clock would show the same time on all three.
    var ends: [String] { [tr("days_ago"), tr("now"), tr("hours_ahead")] }

    func end(_ index: Int) -> some View { Text(ends[index]).font(.caption).foregroundStyle(Color.secondary) }

    /// Its downloads since 7 days ago, at each look that found some.
    func recorded(_ track: Track) -> [(date: Date, downloads: Double)] {
        let from = max(start, track.tracked)
        var points = [(date: from, downloads: 0.0)], sum = 0.0
        for step in track.steps.sorted(by: { $0.at < $1.at }) where step.at > from {
            let since = max(from, step.since), length = step.at.timeIntervalSince(step.since)
            if let last = points.last, since > last.date { points.append((since, sum)) }
            sum += Double(step.downloads) * (length > 0 ? step.at.timeIntervalSince(since) / length : 1)
            points.append((min(step.at, now), sum))
        }
        return points + [(now, sum)]
    }
}
