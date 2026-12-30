import Charts
import SwiftUI

nonisolated struct HistoryPoint: Equatable {
    let date: Date
    let downloads: Int
}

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

/// A repository's last `count` months, this month last, months without downloads at 0.
nonisolated func monthly(_ downloads: [String: Int], months count: Int, until date: Date, calendar: Calendar = .days) -> [HistoryPoint] {
    let totals = Dictionary(downloads.map { ($0.key.prefix(7), $0.value) }, uniquingKeysWith: +)  // by "yyyy-MM"
    return months(count, until: date, calendar: calendar).map {
        HistoryPoint(date: $0, downloads: totals[day($0, calendar: calendar).prefix(7)] ?? 0)
    }
}

/// A repository's last `days` days, today last, days without downloads at 0.
nonisolated func daily(_ downloads: [String: Int], days: Int, until date: Date, calendar: Calendar = .days) -> [HistoryPoint] {
    let today = calendar.startOfDay(for: date)
    return (0..<days).reversed().compactMap { back in
        calendar.date(byAdding: .day, value: -back, to: today).map { HistoryPoint(date: $0, downloads: downloads[day($0, calendar: calendar)] ?? 0) }
    }
}

/// Settings' History tab: each counted repository's downloads per day over the last 7 or 30 days, or per month over
/// the last 12.
struct HistoryView: View {
    enum Period { case week, month, year }

    let settings: SettingsModel
    @State private var period = Period.week

    var body: some View {
        // Read here so a new language redraws every string below.
        let _ = settings.language
        let _ = settings.refreshes
        let now = Date.now
        let repos = (settings.app.shownReleases?.keys).map { $0.sorted { $0.localizedStandardCompare($1) == .orderedAscending } } ?? []
        let history = Dictionary(uniqueKeysWithValues: repos.map { ($0, (try? settings.app.store.days(of: settings.app.fullName($0))) ?? [:]) })
        Form {
            Section {
                Picker(tr("history"), selection: $period) {
                    Text(tr("days", ["n": 7])).tag(Period.week)
                    Text(tr("days", ["n": 30])).tag(Period.month)
                    Text(tr("months", ["n": 12])).tag(Period.year)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: .infinity)
            }
            if settings.app.historyFailed {
                Section {
                    Label(tr("history_failed", ["path": settings.app.historyPath]), systemImage: "exclamationmark.triangle.fill")
                }
            }
            Section {
                if history.values.allSatisfy(\.isEmpty) {
                    Text(tr("history_empty")).foregroundStyle(.secondary)
                } else {
                    ForEach(repos, id: \.self) { repo in
                        let downloads = history[repo] ?? [:]
                        row(
                            repo,
                            period == .year
                                ? monthly(downloads, months: 12, until: now)
                                : daily(downloads, days: period == .week ? 7 : 30, until: now))
                    }
                }
            } footer: {
                Text(tr("history_note")).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: settingsWidth)
        .frame(maxHeight: 640)
    }

    /// The name and the period's downloads, over a bar per day, or per month for a year. A week's bars carry their
    /// numbers, the others an axis.
    func row(_ repo: String, _ points: [HistoryPoint]) -> some View {
        let week = period == .week, year = period == .year
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(repo)
                Spacer()
                Text(points.reduce(0) { $0 + $1.downloads }.formatted()).font(.headline).monospacedDigit()
            }
            Chart(points, id: \.date) { point in
                BarMark(x: .value(tr("date"), point.date, unit: year ? .month : .day), y: .value(tr("downloads"), point.downloads))
                    .annotation(position: .top, spacing: 2) {
                        if week, point.downloads > 0 {
                            Text(point.downloads.formatted()).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: year ? .month : .day, count: period == .month ? 7 : 1)) { _ in
                    AxisValueLabel(
                        format: week
                            ? .dateTime.weekday(.abbreviated)
                            : year
                                ? .dateTime.month(.abbreviated)
                                : .dateTime.day().month(.abbreviated), centered: period != .month)
                }
            }
            .chartYAxis {
                if !week { AxisMarks(values: .automatic(desiredCount: 3)) }
            }
            .frame(height: 70)
        }
        .padding(.vertical, 4)
    }
}
