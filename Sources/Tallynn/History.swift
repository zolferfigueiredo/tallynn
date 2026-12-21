import Charts
import SwiftUI

/// Each counted repository's new downloads by local date ("2026-12-21"), kept 30 days: a few hundred small numbers
/// in the preferences.
typealias History = [String: [String: Int]]

nonisolated struct HistoryPoint: Equatable {
    let date: Date
    let downloads: Int
}

nonisolated func day(_ date: Date, calendar: Calendar = .current) -> String {
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
}

/// Adds a refresh's new downloads to each repository's day, and forgets days over 30 days old and repositories no
/// longer counted. Downloads made while Tallynn wasn't running land on the day of its next refresh.
// ponytail: only rises count, so a count GitHub lowers and raises again is counted twice.
nonisolated func recording(_ changes: [Change], counted: Set<String>, at date: Date, in history: History,
                           calendar: Calendar = .current) -> History {
    var history = history.filter { counted.contains($0.key) }
    for change in changes where change.new > change.old {
        history[change.repo, default: [:]][day(date, calendar: calendar), default: 0] += change.new - change.old
    }
    let oldest = day(calendar.date(byAdding: .day, value: -30, to: date) ?? date, calendar: calendar)
    return history.mapValues { $0.filter { $0.key >= oldest } }.filter { !$0.value.isEmpty }  // "yyyy-MM-dd" sorts as dates do
}

/// A repository's last `days` days, today last, days without downloads at 0.
nonisolated func daily(_ downloads: [String: Int], days: Int, until date: Date, calendar: Calendar = .current) -> [HistoryPoint] {
    let today = calendar.startOfDay(for: date)
    return (0..<days).reversed().compactMap { back in
        calendar.date(byAdding: .day, value: -back, to: today).map { HistoryPoint(date: $0, downloads: downloads[day($0, calendar: calendar)] ?? 0) }
    }
}

extension AppDelegate {
    var history: History { defaults.dictionary(forKey: "history") as? History ?? [:] }

    func record(_ found: [Change], counted: Set<String>) {
        let history = recording(found, counted: counted, at: .now, in: self.history)
        defaults.set(history, forKey: "history")
        (settingsWindow?.delegate as? SettingsModel)?.history = history
    }
}

/// Settings' History tab: each counted repository's downloads per day over the last 7 or 30 days.
struct HistoryView: View {
    let settings: SettingsModel
    @State private var days = 7

    var body: some View {
        // Read here so a new language redraws every string below.
        let _ = settings.language
        let history = settings.history, now = Date.now
        let repos = (settings.app.shownReleases?.keys).map { $0.sorted { $0.localizedStandardCompare($1) == .orderedAscending } } ?? []
        Form {
            Section {
                Picker(tr("history"), selection: $days) {
                    ForEach([7, 30], id: \.self) { Text(tr("days", ["n": $0])).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: .infinity)
            }
            Section {
                if history.isEmpty {
                    Text(tr("history_empty")).foregroundStyle(.secondary)
                } else {
                    ForEach(repos, id: \.self) { repo in
                        row(repo, daily(history[repo] ?? [:], days: days, until: now))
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

    /// The name and the period's downloads, over a bar per day. A week's bars carry their numbers, a month's an axis.
    func row(_ repo: String, _ points: [HistoryPoint]) -> some View {
        let week = days == 7
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(repo)
                Spacer()
                Text(points.reduce(0) { $0 + $1.downloads }.formatted()).font(.headline).monospacedDigit()
            }
            Chart(points, id: \.date) { point in
                BarMark(x: .value(tr("date"), point.date, unit: .day), y: .value(tr("downloads"), point.downloads))
                    .annotation(position: .top, spacing: 2) {
                        if week, point.downloads > 0 {
                            Text(point.downloads.formatted()).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: week ? 1 : 7)) { _ in
                    AxisValueLabel(format: week ? .dateTime.weekday(.abbreviated) : .dateTime.day().month(.abbreviated), centered: week)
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
