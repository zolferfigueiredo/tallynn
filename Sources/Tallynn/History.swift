import Charts
import SwiftUI

/// "2026-12-21", which sorts as dates do.
nonisolated func day(_ date: Date, calendar: Calendar = .days) -> String {
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
}

/// The first days of the last `count` months, this month last.
nonisolated func months(_ count: Int, until date: Date, calendar: Calendar = .days) -> [Date] {
    let month = calendar.dateInterval(of: .month, for: date)?.start ?? date
    return (0..<count).reversed().compactMap { calendar.date(byAdding: .month, value: -$0, to: month) }
}

/// A day's new downloads of one file across versions, its `series`, nil for the ones no file is known for.
nonisolated struct Rise: Equatable {
    let day: String
    let series: String?
    let downloads: Int
}

/// One bar: a day, a week or a month.
nonisolated struct HistoryPoint: Equatable {
    /// `unknown`: Tallynn didn't look, so no downloads there is no zero.
    enum State { case recorded, unknown, toCome }

    let date: Date
    var state = State.recorded
    var rises: [String?: Int] = [:]
    var downloads: Int { rises.values.reduce(0, +) }
}

nonisolated enum Period {
    case week, month, weeks, year

    /// Where each bar of the page `back` pages before the current one starts, then where the last ends. A week is the
    /// Mac's, by its own first weekday; a month is the last 30 days, and has one page.
    func edges(back: Int, until now: Date, calendar: Calendar = .days) -> [Date] {
        let week = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        let (first, unit, step, count): (Date, Calendar.Component, Int, Int) =
            switch self {
            case .week: (week, .day, 1, 7)
            case .month: (calendar.date(byAdding: .day, value: -29, to: calendar.startOfDay(for: now)) ?? now, .day, 1, 30)
            case .weeks: (calendar.date(byAdding: .day, value: -77, to: week) ?? week, .day, 7, 12)
            case .year: (months(12, until: now, calendar: calendar).first ?? now, .month, 1, 12)
            }
        return (0...count).compactMap { calendar.date(byAdding: unit, value: ($0 - back * count) * step, to: first) }
    }

    /// The pages to offer, as pages back from the current one, which always is. An earlier one needs a day that Tallynn
    /// recorded.
    func pages(recorded: Set<String>, until now: Date, calendar: Calendar = .days) -> [Int] {
        guard self != .month, var from = edges(back: 0, until: now, calendar: calendar).first.map({ day($0, calendar: calendar) }) else { return [0] }
        var pages = [0], back = 0
        for recorded in recorded.sorted(by: >) where recorded < from {
            while recorded < from {
                back += 1
                guard let first = edges(back: back, until: now, calendar: calendar).first else { return pages }
                from = day(first, calendar: calendar)
            }
            pages.append(back)
        }
        return pages
    }

    /// A project's bars between `edges`. Only a bar without a single recorded day is unknown.
    func points(_ rises: [Rise], recorded: Set<String>, edges: [Date], until now: Date, calendar: Calendar = .days) -> [HistoryPoint] {
        let starts = edges.map { day($0, calendar: calendar) }
        guard edges.count > 1 else { return [] }
        var points = edges.dropLast().map { HistoryPoint(date: $0, state: $0 > now ? .toCome : .unknown) }
        func bar(_ day: String) -> Int? { starts.lastIndex { $0 <= day }.flatMap { points.indices.contains($0) ? $0 : nil } }
        for recorded in recorded { if let bar = bar(recorded) { points[bar].state = .recorded } }
        for rise in rises { if let bar = bar(rise.day) { points[bar].rises[rise.series, default: 0] += rise.downloads } }
        return points
    }
}

/// Settings' History tab: each counted repository's downloads per day, week or month, a page at a time.
struct HistoryView: View {
    let settings: SettingsModel
    @State var period = Period.week
    @State var back = 0

    var body: some View {
        let _ = settings.refreshes
        let store = settings.app.store
        let repos = settings.countedRepos
        let (names, pages, edges, points) = load()
        Form {
            Section {
                Picker(tr("history"), selection: Binding(get: { period }, set: { (period, back) = ($0, 0) })) {
                    Text(tr("days", ["n": 7])).tag(Period.week)
                    Text(tr("days", ["n": 30])).tag(Period.month)
                    Text(tr("weeks")).tag(Period.weeks)
                    Text(tr("months", ["n": 12])).tag(Period.year)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: .infinity)
                if period != .month { pager(pages, edges) }
            }
            if settings.app.historyFailed {
                Section {
                    Label(tr("history_failed", ["path": settings.app.historyPath]), systemImage: "exclamationmark.triangle.fill")
                }
            }
            Section {
                if !names.values.contains(where: { (try? store.hasDownloads($0)) == true }) {
                    Text(tr("history_empty")).foregroundStyle(.secondary)
                } else {
                    // A page back only has the repositories with something recorded in it.
                    ForEach(repos.filter { back == 0 || points[$0]?.contains { $0.state == .recorded } == true }, id: \.self) { repo in
                        HistoryRow(
                            repo: repo, points: points[repo] ?? [], period: period,
                            series: settings.separateFiles ? (try? store.series(of: names[repo] ?? repo)) ?? [] : nil)
                    }
                }
            } header: {
                StateKey(states: points.values.joined().map(\.state))
            } footer: {
                Text(tr("history_note")).sectionNote()
            }
            if (try? store.projects())?.isEmpty == false {
                Section {
                    HStack(spacing: 8) {
                        Button(tr(settings.exporting ? "exporting" : "export")) { settings.exportHistory() }.disabled(settings.exporting)
                        if settings.exporting { ProgressView().controlSize(.small) }
                        Button(tr("clear_data")) { settings.clearHistory() }.disabled(!store.saved)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .id(settings.language)  // a new language redraws every row, not only those with new numbers
        .frame(width: settingsWidth)
        .frame(maxHeight: 640)
    }

    /// The names the shown repositories are recorded under, the pages to offer, where this one's bars start, and each
    /// repository's.
    func load(now: Date = .now) -> (names: [String: String], pages: [Int], edges: [Date], points: [String: [HistoryPoint]]) {
        let store = settings.app.store
        let names = Dictionary(uniqueKeysWithValues: settings.countedRepos.map { ($0, settings.app.fullName($0)) })
        let recorded = names.mapValues { (try? store.recordedDays(of: $0)) ?? [] }
        let edges = period.edges(back: back, until: now)
        let points = names.map { repo, name in
            let rises = (try? store.rises(of: name, from: day(edges[0]), before: day(edges[edges.count - 1]))) ?? []
            return (repo, period.points(rises, recorded: recorded[repo] ?? [], edges: edges, until: now))
        }
        let pages = period.pages(recorded: recorded.values.reduce(into: []) { $0.formUnion($1) }, until: now)
        return (names, pages, edges, Dictionary(uniqueKeysWithValues: points))
    }

    /// The page's name and dates between the arrows, which skip pages nothing was recorded in.
    func pager(_ pages: [Int], _ edges: [Date]) -> some View {
        let earlier = pages.first { $0 > back }, later = pages.last { $0 < back }
        let title = title(edges)
        return HStack {
            arrow("chevron.left", tr("earlier"), earlier)
            VStack(spacing: 1) {
                Text(title.name).font(.headline)
                if let dates = title.dates { Text(dates).font(.caption).foregroundStyle(.secondary) }
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            arrow("chevron.right", tr("later_page"), later)
        }
    }

    func arrow(_ symbol: String, _ label: String, _ page: Int?) -> some View {
        Button {
            if let page { back = page }
        } label: {
            Image(systemName: symbol).frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(page == nil)
        .help(label)
        .accessibilityLabel(label)
    }

    /// "This week" over its dates, or an earlier page's dates alone.
    func title(_ edges: [Date]) -> (name: String, dates: String?) {
        let last = edges[edges.count - 1] - 1
        let style = Date.FormatStyle(locale: .app(), calendar: .days)
        let dates = tr(
            "range",
            period == .year
                ? ["from": edges[0].formatted(style.month(.abbreviated).year()), "to": last.formatted(style.month(.abbreviated).year())]
                : ["from": edges[0].formatted(style.day().month(.abbreviated)), "to": last.formatted(style.day().month(.abbreviated).year())])
        switch (period, back) {
        case (.week, 0): return (tr("this_week"), dates)
        case (.week, 1): return (tr("last_week"), dates)
        case (.weeks, 0): return (tr("last_weeks", ["n": 12]), dates)
        case (.year, 0): return (tr("last_months", ["n": 12]), dates)
        default: return (dates, nil)
        }
    }
}

/// The name and the period's downloads, over a bar per day, week or month. A week's bars carry their numbers, the
/// others an axis. In Separate each bar is made of its files, listed below with theirs.
struct HistoryRow: View {
    let repo: String
    let points: [HistoryPoint]
    let period: Period
    /// Its files, most downloaded first, nil in Mix.
    let series: [String]?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(repo)
                Spacer()
                Text(number(points.reduce(0) { $0 + $1.downloads })).font(.headline).monospacedDigit()
            }
            chart
            if series != nil { files }
        }
        .padding(.vertical, 4)
    }

    var chart: some View {
        let year = period == .year, days = period == .week || period == .month
        let unit: Calendar.Component = year ? .month : days ? .day : .weekOfYear
        let style = Date.FormatStyle(locale: .app(), calendar: .days)  // an axis doesn't take the view's locale
        let numbered = period == .week, empty = points.allSatisfy { $0.downloads == 0 }
        return Chart {
            if empty, let first = points.first {
                // Without any height, zeros would be drawn halfway up.
                PointMark(x: .value(tr("date"), first.date, unit: unit, calendar: .days), y: .value(tr("downloads"), 1)).opacity(0).accessibilityHidden(true)
            }
            ForEach(points, id: \.date) { point in
                if point.state == .unknown {
                    RectangleMark(x: .value(tr("date"), point.date, unit: unit, calendar: .days))
                        .foregroundStyle(StateKey.unknown)
                }
                if point.state == .toCome {
                    RectangleMark(x: .value(tr("date"), point.date, unit: unit, calendar: .days), y: .value(tr("downloads"), 0), height: .fixed(1))
                        .foregroundStyle(Color.secondary)
                }
                let parts = parts(of: point)
                ForEach(parts.indices, id: \.self) { part in
                    BarMark(
                        x: .value(tr("date"), point.date, unit: unit, calendar: .days), y: .value(tr("downloads"), parts[part].downloads)
                    )
                    .foregroundStyle(parts[part].color)
                    .annotation(position: .top, spacing: 2) {
                        if numbered, part == parts.count - 1, point.state == .recorded || point.downloads > 0 {
                            Text(number(point.downloads)).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .chartXAxis {
            if period == .weeks {
                AxisMarks(values: points.enumerated().filter { $0.offset % 3 == 0 }.map(\.element.date)) { _ in
                    AxisValueLabel(format: style.day().month(.abbreviated))
                }
            } else {
                AxisMarks(values: .stride(by: year ? .month : .day, count: period == .month ? 7 : 1)) { _ in
                    AxisValueLabel(
                        format: numbered
                            ? style.weekday(.abbreviated)
                            : year
                                ? style.month(.abbreviated)
                                : style.day().month(.abbreviated), centered: period != .month)
                }
            }
        }
        .chartYScale(range: .plotDimension(startPadding: 0, endPadding: numbered ? 14 : 0))  // room for the numbers
        .chartYAxis {
            if empty, !numbered { AxisMarks(values: [0]) } else if !numbered { AxisMarks(format: IntegerFormatStyle<Int>(locale: .app()), values: .automatic(desiredCount: 3)) }
        }
        .frame(height: series == nil ? 70 : 100)
    }

    /// Each file with downloads in the period: its color in the bars, its name, what it is for, and its downloads.
    var files: some View {
        let totals = points.reduce(into: [String?: Int]()) { $0.merge($1.rises, uniquingKeysWith: +) }
        return VStack(alignment: .leading, spacing: 5) {
            ForEach((series ?? []).filter { totals[$0] ?? 0 > 0 }, id: \.self) { name in
                line(name, FileKind(name).label(), color(name), totals[name] ?? 0)
            }
            if let unsplit = totals[nil], unsplit > 0 { line(tr("not_split"), nil, SeriesColor.none, unsplit) }
        }
        .font(.callout)
    }

    func line(_ name: String, _ kind: String?, _ color: Color, _ downloads: Int) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 0) {
                Text(name).lineLimit(1).truncationMode(.middle)
                if let kind { Text(kind).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(number(downloads)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    func color(_ name: String) -> Color {
        guard let place = series?.firstIndex(of: name), place < SeriesColor.all.count else { return SeriesColor.other }
        return SeriesColor.all[place]
    }

    /// A bar's parts from the bottom up, at least one, so a day without downloads keeps its place.
    func parts(of point: HistoryPoint) -> [(color: Color, downloads: Int)] {
        guard let series else { return [(.accentColor, point.downloads)] }
        let known = series.prefix(SeriesColor.all.count).compactMap { name in point.rises[name].map { (color(name), $0) } }
        let other = series.dropFirst(SeriesColor.all.count).reduce(0) { $0 + (point.rises[$1] ?? 0) }
        let parts = known + [(SeriesColor.other, other), (SeriesColor.none, point.rises[nil] ?? 0)].filter { $0.1 > 0 }
        return parts.isEmpty ? [(.accentColor, 0)] : parts
    }
}

/// The colors of files and versions, always given in this order: neighbors stay apart for color-blind eyes too.
enum SeriesColor {
    static let all = [(0x257DE0, 0x338CED), (0xF47230, 0xE76624), (0x00B894, 0x00A888), (0xF2A600, 0xD28E05), (0xEE7FAC, 0xE24D8B)]
        .map { color(light: $0.0, dark: $0.1) }
    static let other = Color(nsColor: .systemGray)
    /// Downloads no file is known for.
    static let none = Color(nsColor: .tertiaryLabelColor)

    private static func color(light: Int, dark: Int) -> Color {
        Color(
            nsColor: NSColor(name: nil) {
                let hex = $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
                return NSColor(
                    srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
            })
    }
}

/// What a bar's place without a bar means, when there is one: not recorded, or still to come. A recorded 0 says 0.
struct StateKey: View {
    static let unknown = Color(nsColor: .labelColor).opacity(0.07)
    let states: [HistoryPoint.State]

    var body: some View {
        if states.contains(where: { $0 != .recorded }) {
            HStack(spacing: 14) {
                if states.contains(.unknown) {
                    entry(tr("not_recorded")) { RoundedRectangle(cornerRadius: 2).fill(Self.unknown).frame(width: 10, height: 10) }
                }
                if states.contains(.toCome) {
                    entry(tr("to_come")) { Rectangle().fill(.secondary).frame(width: 10, height: 1) }
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    func entry(_ text: String, _ mark: () -> some View) -> some View {
        HStack(spacing: 5) {
            mark()
            Text(text)
        }
    }
}
