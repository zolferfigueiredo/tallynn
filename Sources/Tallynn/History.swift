import Charts
import SwiftUI

/// New downloads each day, across every counted repository, by local date ("2026-12-21"). A year and a day are kept,
/// a few kilobytes in the preferences.
typealias History = [String: Int]

nonisolated struct HistoryPoint: Equatable {
    let date: Date
    let downloads: Int
}

nonisolated func day(_ date: Date, calendar: Calendar = .current) -> String {
    let parts = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
}

/// Adds a refresh's new downloads to its day and forgets days over a year old. Downloads made while Tallynn wasn't
/// running land on the day of its next refresh.
// ponytail: only rises count, so a count GitHub lowers and raises again is counted twice.
nonisolated func recording(_ changes: [Change], at date: Date, in history: History, calendar: Calendar = .current) -> History {
    var history = history
    let gained = changes.reduce(0) { $0 + max(0, $1.new - $1.old) }
    if gained > 0 { history[day(date, calendar: calendar), default: 0] += gained }
    let oldest = day(calendar.date(byAdding: .day, value: -366, to: date) ?? date, calendar: calendar)
    return history.filter { $0.key >= oldest }  // "yyyy-MM-dd" sorts as dates do
}

/// The last `days` days, today last, days without downloads at 0.
nonisolated func daily(_ history: History, days: Int, until date: Date, calendar: Calendar = .current) -> [HistoryPoint] {
    let today = calendar.startOfDay(for: date)
    return (0..<days).reversed().compactMap { back in
        calendar.date(byAdding: .day, value: -back, to: today).map { HistoryPoint(date: $0, downloads: history[day($0, calendar: calendar)] ?? 0) }
    }
}

/// The last 12 months, this one last.
nonisolated func monthly(_ history: History, until date: Date, calendar: Calendar = .current) -> [HistoryPoint] {
    let month = calendar.dateInterval(of: .month, for: date)?.start ?? date
    return (0..<12).reversed().compactMap { back in
        guard let start = calendar.date(byAdding: .month, value: -back, to: month) else { return nil }
        let prefix = day(start, calendar: calendar).prefix(7)  // "yyyy-MM"
        return HistoryPoint(date: start, downloads: history.filter { $0.key.hasPrefix(prefix) }.values.reduce(0, +))
    }
}

/// The last `days` days' downloads, today included.
nonisolated func downloads(_ history: History, days: Int, until date: Date, calendar: Calendar = .current) -> Int {
    daily(history, days: days, until: date, calendar: calendar).reduce(0) { $0 + $1.downloads }
}

extension AppDelegate {
    var history: History { defaults.dictionary(forKey: "history") as? History ?? [:] }

    func record(_ found: [Change]) {
        let history = recording(found, at: .now, in: self.history)
        defaults.set(history, forKey: "history")
        (settingsWindow?.delegate as? SettingsModel)?.history = history
    }
}

/// Settings' History tab: the totals, then a chart of the last 30 days or 12 months.
struct HistoryView: View {
    let settings: SettingsModel
    @State private var byMonth = false

    var body: some View {
        // Read here so a new language redraws every string below.
        let _ = settings.language
        let history = settings.history, now = Date.now
        Form {
            Section {
                HStack(alignment: .top) {
                    tile(tr("today"), downloads(history, days: 1, until: now))
                    tile(tr("days", ["n": 7]), downloads(history, days: 7, until: now))
                    tile(tr("days", ["n": 30]), downloads(history, days: 30, until: now))
                    tile(tr("months_12"), monthly(history, until: now).reduce(0) { $0 + $1.downloads })
                }
                .padding(.vertical, 4)
            }
            Section {
                Picker(tr("history"), selection: $byMonth) {
                    Text(tr("days", ["n": 30])).tag(false)
                    Text(tr("months_12")).tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: .infinity)
                if history.isEmpty {
                    Text(tr("history_empty")).foregroundStyle(.secondary)
                } else {
                    let points = byMonth ? monthly(history, until: now) : daily(history, days: 30, until: now)
                    Chart(points, id: \.date) { point in
                        BarMark(x: .value(tr("date"), point.date, unit: byMonth ? .month : .day),
                                y: .value(tr("downloads"), point.downloads))
                    }
                    .frame(height: 180)
                }
            } footer: {
                Text(tr("history_note")).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: settingsWidth)
    }

    func tile(_ label: String, _ downloads: Int) -> some View {
        VStack(spacing: 2) {
            Text(downloads.formatted()).font(.title2.weight(.semibold)).monospacedDigit()
            Text(label).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
