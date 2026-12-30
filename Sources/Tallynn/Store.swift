import Foundation
import SQLite3

nonisolated struct StoreError: Error { let message: String }

extension Calendar {
    /// Days are kept by the Gregorian calendar whichever one the Mac shows, so changing that doesn't move them.
    nonisolated static var days: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .current
        calendar.firstWeekday = Calendar.current.firstWeekday
        return calendar
    }
}

/// Each file's new downloads by local day, kept five years in one SQLite file. GitHub only gives counts so far, so a
/// file's downloads are the rises over the highest count it had: one GitHub lowers and raises again isn't counted
/// twice, and what a refresh missed is in the next one's rise.
final class Store {
    nonisolated static let file = "history.sqlite"
    nonisolated static let years = 5

    nonisolated(unsafe) private let db: OpaquePointer
    /// False for the one kept in memory while the file can't be opened.
    let saved: Bool

    /// A new file starts with `old`, the days earlier versions kept per project in the preferences, which stay there
    /// untouched. nil for a folder keeps everything in memory.
    init(in folder: URL?, old: [String: [String: Int]] = [:]) throws {
        if let folder {
            // Private repositories' names are in it.
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        var handle: OpaquePointer?
        let path = folder?.appending(path: Self.file).path ?? ":memory:"
        let status = sqlite3_open_v2(path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil)
        guard let handle else { throw StoreError(message: "no memory") }
        db = handle
        saved = folder != nil
        guard status == SQLITE_OK else { throw failure }
        sqlite3_busy_timeout(db, 2000)  // the copy this one takes over from may still be writing
        switch try rows("PRAGMA user_version", read: { $0.int(0) }).first {
        case 0: try create(old)
        case 1: break
        default: throw StoreError(message: "made by a newer Tallynn")
        }
    }

    deinit { sqlite3_close_v2(db) }

    // A file and a release have GitHub's own ids: a renamed file keeps its, one uploaded again gets a new one.
    // `count` is GitHub's last answer, `peak` the highest. A look has a bit for each hour of its day with a refresh:
    // without one, no downloads is no zero. A milestone's file is '' for the whole project, and its date NULL when it was
    // passed before Tallynn could see it. hour has a release's rises for the forecast, for 35 days. old_day has the
    // downloads no file is known for.
    private func create(_ old: [String: [String: Int]]) throws {
        try transaction {
            for table in [
                "project(id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE COLLATE NOCASE, seen INTEGER)",
                "release(id INTEGER PRIMARY KEY, project INTEGER NOT NULL, tag TEXT NOT NULL, published INTEGER, tracked INTEGER NOT NULL)",
                "file(id INTEGER PRIMARY KEY, release INTEGER NOT NULL, name TEXT NOT NULL, series TEXT NOT NULL, count INTEGER NOT NULL, peak INTEGER NOT NULL, listed INTEGER NOT NULL)",
                "day(file INTEGER NOT NULL, day TEXT NOT NULL, rise INTEGER NOT NULL, count INTEGER NOT NULL, since INTEGER, at INTEGER NOT NULL, PRIMARY KEY(file, day)) WITHOUT ROWID",
                "hour(release INTEGER NOT NULL, hour INTEGER NOT NULL, rise INTEGER NOT NULL, since INTEGER NOT NULL, at INTEGER NOT NULL, PRIMARY KEY(release, hour)) WITHOUT ROWID",
                "look(project INTEGER NOT NULL, day TEXT NOT NULL, hours INTEGER NOT NULL, PRIMARY KEY(project, day)) WITHOUT ROWID",
                "milestone(project INTEGER NOT NULL, file TEXT NOT NULL, goal INTEGER NOT NULL, reached INTEGER, PRIMARY KEY(project, file, goal)) WITHOUT ROWID",
                "old_day(project INTEGER NOT NULL, day TEXT NOT NULL, rise INTEGER NOT NULL, PRIMARY KEY(project, day)) WITHOUT ROWID",
            ] { try run("CREATE TABLE \(table)") }
            for index in ["release_project ON release(project)", "file_release ON file(release)", "day_day ON day(day)"] {
                try run("CREATE INDEX \(index)")
            }
            for (name, days) in old {
                let project = try id(of: name)
                for (day, rise) in days { try addOldDay(project, day, rise) }
            }
            try run("PRAGMA user_version = 1")
        }
    }

    // MARK: Recording

    struct Found {
        let project: String
        let releases: [GitHubRelease]
        /// The refresh before, nil after a quiet baseline.
        let previous: [Release]?
    }

    /// What a refresh found, all of it or nothing, and the milestones it got to. `last` is the refresh before it.
    @discardableResult
    func record(_ found: [Found], last: Date?, at now: Date, calendar: Calendar = .days, goals: (String) -> [Int] = { _ in [] }) throws -> [Milestone] {
        var reached: [Milestone] = []
        try transaction {
            let hour = calendar.component(.hour, from: now)
            for found in found {
                reached += try record(found, last: last, at: now, today: day(now, calendar: calendar), hour: hour, goals: goals(found.project))
            }
            let oldest = day(months(Self.years * 12, until: now, calendar: calendar).first ?? now, calendar: calendar)
            for table in ["day", "old_day", "look"] { try run("DELETE FROM \(table) WHERE day < ?", oldest) }
            try run("DELETE FROM hour WHERE hour < ?", Int(now.timeIntervalSince1970) / 3600 - 35 * 24)
        }
        return reached
    }

    private func record(_ found: Found, last: Date?, at now: Date, today: String, hour: Int, goals: [Int]) throws -> [Milestone] {
        let project = try id(of: found.project)
        let seen = try rows("SELECT seen FROM project WHERE id = ?", project) { $0.date(0) }.first ?? nil
        var known: [Int: (name: String, count: Int, peak: Int, listed: Bool)] = [:]
        try each("SELECT file.id, file.name, count, peak, listed FROM file JOIN release ON release.id = file.release WHERE project = ?", project) {
            known[$0.int(0)] = ($0.text(1), $0.int(2), $0.int(3), $0.int(4) == 1)
        }
        // GitHub sometimes answers with an empty list for a project that has releases.
        if found.releases.isEmpty, !known.isEmpty { return [] }
        // The first refresh after updating still has the version before's last look.
        let last = seen ?? (found.previous == nil ? nil : last)
        var listed: Set<Int> = []
        var new: [String: Int] = [:]  // downloads by file across versions, '' for the project's

        for release in found.releases {
            try run(
                "INSERT INTO release VALUES(?, ?, ?, ?, ?) ON CONFLICT(id) DO UPDATE SET tag = excluded.tag, published = excluded.published",
                release.id, project, release.tagName, release.publishedAt, release.publishedAt.flatMap { out in last.map { isNew(out, since: $0) } == true ? out : nil } ?? now)
            var rises = 0
            let files = release.assets.filter { counted($0.name) }
            // That version kept a release's downloads but not its files': the ones since are the file's when there is
            // only one, else the project's.
            let before = seen == nil ? found.previous?.first { $0.tag == release.tagName }?.downloads : nil
            let missed = before.map { max(0, files.reduce(0) { $0 + $1.downloadCount } - $0) } ?? 0
            for file in files {
                listed.insert(file.id)
                let count = file.downloadCount, series = seriesName(file.name, tag: release.tagName)
                var rise = 0
                if let old = known[file.id] {
                    if old != (file.name, count, max(old.peak, count), true) {
                        try run(
                            "UPDATE file SET name = ?, series = ?, count = ?, peak = ?, listed = 1 WHERE id = ?",
                            file.name, series, count, max(old.peak, count), file.id)
                    }
                    rise = max(0, count - old.peak)
                    if old.count != count { try add(rise, to: file.id, count: count, since: last, at: now, today: today) }
                } else {
                    // A file that is new since the last look had none then. Any other is a quiet baseline.
                    let born = max(file.createdAt ?? .distantPast, release.publishedAt ?? .distantPast)
                    rise = before != nil ? (files.count == 1 ? missed : 0) : last.map { isNew(born, since: $0) } == true ? count : 0
                    try run("INSERT INTO file VALUES(?, ?, ?, ?, ?, ?, 1)", file.id, release.id, file.name, series, count, count)
                    try add(rise, to: file.id, count: count, since: rise > 0 ? last : nil, at: now, today: today)
                }
                new[series, default: 0] += rise
                new["", default: 0] += rise
                rises += rise
            }
            if files.count > 1, missed > 0 {
                try addOldDay(project, today, missed)
                new["", default: 0] += missed
                rises += missed
            }
            if rises > 0, let last {
                try run(
                    """
                    INSERT INTO hour VALUES(?, ?, ?, ?, ?) ON CONFLICT(release, hour) DO UPDATE SET rise = rise + excluded.rise, at = excluded.at
                    """, release.id, Int(now.timeIntervalSince1970) / 3600, rises, last, now)
            }
        }
        for (id, file) in known where file.listed && !listed.contains(id) { try run("UPDATE file SET listed = 0 WHERE id = ?", id) }
        try run(
            "INSERT INTO look VALUES(?, ?, ?) ON CONFLICT(project, day) DO UPDATE SET hours = hours | excluded.hours", project, today, 1 << hour)
        try run("UPDATE project SET seen = ? WHERE id = ?", now, project)
        let reached = try note(goals, of: project, new: new, at: now)
        // Quiet after a baseline: the first refresh after updating, after ticking or signing in, or with another number
        // of releases counted.
        return seen == nil || found.previous == nil ? [] : reached.map { Milestone(project: found.project, file: $0.file, goal: $0.goal) }
    }

    /// Notes the goals passed and not noted yet, for the project and each of its files, and returns the ones that `new`
    /// downloads got to. The others were passed earlier: a goal just added, or releases that weren't counted before.
    @discardableResult
    private func note(_ goals: [Int], of project: Int, new: [String: Int] = [:], at now: Date? = nil) throws -> [(file: String?, goal: Int)] {
        guard !goals.isEmpty else { return [] }
        var noted: Set<String> = []
        try each("SELECT file, goal FROM milestone WHERE project = ?", project) { noted.insert("\($0.int(1)) \($0.text(0))") }
        var reached: [(file: String?, goal: Int)] = []
        for (file, downloads) in try totals(of: project) {
            for goal in goals where goal <= downloads && !noted.contains("\(goal) \(file)") {
                let now = downloads - (new[file] ?? 0) < goal ? now : nil
                try run("INSERT INTO milestone VALUES(?, ?, ?, ?)", project, file, goal, now)
                if now != nil { reached.append((file.isEmpty ? nil : file, goal)) }
            }
        }
        return reached
    }

    func notePassed(_ goals: [Int], of project: String) throws {
        try transaction { try note(goals, of: try id(of: project)) }
    }

    /// The downloads of each file across versions, '' for the project's, from the highest count of every file ever seen:
    /// a release that is deleted, or no longer among the newest, doesn't take its own away.
    private func totals(of project: Int) throws -> [String: Int] {
        var totals: [String: Int] = [:]
        try each("SELECT series, SUM(peak) FROM file JOIN release ON release.id = file.release WHERE project = ? GROUP BY series", project) {
            totals[$0.text(0)] = $0.int(1)
        }
        totals[""] = totals.values.reduce(0, +)
        return totals
    }

    private func id(of project: String) throws -> Int {
        try run("INSERT INTO project(name) VALUES(?) ON CONFLICT DO NOTHING", project)
        return try rows("SELECT id FROM project WHERE name = ?", project) { $0.int(0) }[0]
    }

    private func add(_ rise: Int, to file: Int, count: Int, since: Date?, at now: Date, today: String) throws {
        try run(
            """
            INSERT INTO day VALUES(?, ?, ?, ?, ?, ?) ON CONFLICT(file, day) DO UPDATE
            SET rise = rise + excluded.rise, count = excluded.count, since = COALESCE(since, excluded.since), at = excluded.at
            """, file, today, rise, count, since, now)
    }

    private func addOldDay(_ project: Int, _ day: String, _ rise: Int) throws {
        try run("INSERT INTO old_day VALUES(?, ?, ?) ON CONFLICT(project, day) DO UPDATE SET rise = rise + excluded.rise", project, day, rise)
    }

    // MARK: Reading

    /// A project's new downloads by day and file, from one day up to but not including another.
    func rises(of project: String, from: String = "", before: String = "9999", limit: Int = -1) throws -> [Rise] {
        try rows(
            """
            SELECT day.day, series, SUM(rise) FROM day JOIN file ON file.id = day.file JOIN release ON release.id = file.release
            JOIN project ON project.id = release.project
            WHERE project.name = ?1 AND day.day >= ?2 AND day.day < ?3 AND rise > 0 GROUP BY day.day, series
            UNION ALL SELECT day, NULL, rise FROM old_day JOIN project ON project.id = old_day.project
            WHERE project.name = ?1 AND day >= ?2 AND day < ?3 LIMIT ?4
            """, project, from, before, limit
        ) { Rise(day: $0.text(0), series: $0.isNull(1) ? nil : $0.text(1), downloads: $0.int(2)) }
    }

    /// The days Tallynn looked, and the ones earlier versions noted downloads on: they kept no note of a day without.
    func recordedDays(of project: String) throws -> Set<String> {
        Set(
            try rows(
                """
                SELECT day FROM look JOIN project ON project.id = look.project WHERE name = ?1
                UNION SELECT day FROM old_day JOIN project ON project.id = old_day.project WHERE name = ?1
                """, project
            ) { $0.text(0) })
    }

    func hasDownloads(_ project: String) throws -> Bool { try !rises(of: project, limit: 1).isEmpty }

    /// A project's files across versions, the most downloaded so far first.
    func series(of project: String) throws -> [String] {
        try rows(
            """
            SELECT series FROM file JOIN release ON release.id = file.release JOIN project ON project.id = release.project
            WHERE project.name = ? GROUP BY series ORDER BY SUM(peak) DESC, series
            """, project
        ) { $0.text(0) }
    }

    /// Every recorded day of a project's files, and of the project before files were known, oldest first.
    func exportRows(of project: String, calendar: Calendar = .days, row: (ExportRow) throws -> Void) throws {
        try each("SELECT day, rise FROM old_day JOIN project ON project.id = old_day.project WHERE name = ? ORDER BY day", project) {
            try row(ExportRow(repository: project, day: $0.text(0), newDownloads: $0.int(1), source: .repositoryOnly))
        }
        try each(
            """
            SELECT day.day, tag, file.name, day.count, rise, at, since FROM day JOIN file ON file.id = day.file
            JOIN release ON release.id = file.release JOIN project ON project.id = release.project
            WHERE project.name = ? ORDER BY day.day, published, file.name
            """, project
        ) {
            let day = $0.text(0), tag = $0.text(1), version = versionNumber(tag), at = $0.date(5), since = $0.int(4) > 0 ? $0.date(6) : nil
            let next = since.flatMap { calendar.date(byAdding: .day, value: 1, to: $0) }.map { Tallynn.day($0, calendar: calendar) }
            try row(
                ExportRow(
                    repository: project, release: tag, version: version.isEmpty ? tag : version, asset: $0.text(2), day: day, downloadCount: $0.int(3),
                    newDownloads: $0.int(4), observedAt: at, previousObservedAt: since,
                    source: next.map { $0 < day } == true ? .reconstructed : .observed))
        }
    }

    /// A project's releases, newest first, with their rises of the last weeks, as of the last look at it, and how many
    /// hours had a look that day and the two before.
    func tracks(of project: String, calendar: Calendar = .days) throws -> (tracks: [Track], looked: Int, now: Date)? {
        guard let (id, seen) = try rows("SELECT id, seen FROM project WHERE name = ?", project, read: { ($0.int(0), $0.date(1)) }).first, let seen
        else { return nil }
        var steps: [Int: [Track.Step]] = [:]
        try each("SELECT release, since, at, rise FROM hour JOIN release ON release.id = hour.release WHERE project = ?", id) {
            guard let since = $0.date(1), let at = $0.date(2) else { return }
            steps[$0.int(0), default: []].append(.init(since: since, at: at, downloads: $0.int(3)))
        }
        let tracks = try rows(
            """
            SELECT release.id, tag, published, tracked, SUM(count) FROM release JOIN file ON file.release = release.id
            WHERE project = ? AND listed = 1 GROUP BY release.id ORDER BY published DESC
            """, id
        ) { Track(tag: $0.text(1), published: $0.date(2), tracked: $0.date(3) ?? seen, downloads: $0.int(4), steps: steps[$0.int(0)] ?? []) }
        let looks = try rows("SELECT hours FROM look WHERE project = ? AND day >= ?", id, day(seen - 2 * 86400, calendar: calendar)) { $0.int(0).nonzeroBitCount }
        return (tracks, looks.reduce(0, +), seen)
    }

    struct Progress {
        /// nil for the whole project.
        let file: String?
        let downloads: Int
        /// The lowest first. No date for one passed before Tallynn could see it.
        let reached: [(goal: Int, date: Date?)]
    }

    /// The project's downloads and milestones, then its files' across versions, the most downloaded first.
    func progress(of project: String) throws -> [Progress] {
        guard let project = try rows("SELECT id FROM project WHERE name = ?", project, read: { $0.int(0) }).first else { return [] }
        var reached: [String: [(goal: Int, date: Date?)]] = [:]
        try each("SELECT file, goal, reached FROM milestone WHERE project = ? ORDER BY goal", project) {
            reached[$0.text(0), default: []].append(($0.int(1), $0.date(2)))
        }
        return try totals(of: project).sorted { ($0.key.isEmpty ? 0 : 1, -$0.value, $0.key) < ($1.key.isEmpty ? 0 : 1, -$1.value, $1.key) }
            .map { Progress(file: $0.key.isEmpty ? nil : $0.key, downloads: $0.value, reached: reached[$0.key] ?? []) }
    }

    struct FileCount: Equatable {
        let name: String
        let downloads: Int
    }

    /// The files with downloads that GitHub listed last, by their release's tag.
    func files(of project: String) throws -> [String: [FileCount]] {
        var files: [String: [FileCount]] = [:]
        try each(
            """
            SELECT tag, file.name, count FROM file JOIN release ON release.id = file.release JOIN project ON project.id = release.project
            WHERE project.name = ? AND listed = 1 AND count > 0 ORDER BY file.name
            """, project
        ) { files[$0.text(0), default: []].append(FileCount(name: $0.text(1), downloads: $0.int(2))) }
        return files
    }

    // MARK: SQLite

    struct Row {
        fileprivate let statement: OpaquePointer?
        func int(_ column: Int32) -> Int { Int(sqlite3_column_int64(statement, column)) }
        func text(_ column: Int32) -> String { sqlite3_column_text(statement, column).map { String(cString: $0) } ?? "" }
        func isNull(_ column: Int32) -> Bool { sqlite3_column_type(statement, column) == SQLITE_NULL }
        func date(_ column: Int32) -> Date? {
            isNull(column) ? nil : Date(timeIntervalSince1970: TimeInterval(int(column)))
        }
    }

    private var failure: StoreError { StoreError(message: String(cString: sqlite3_errmsg(db))) }

    private func each(_ sql: String, _ values: Any?..., row: (Row) throws -> Void) throws { try step(sql, values, row) }

    private func run(_ sql: String, _ values: Any?...) throws { try step(sql, values) { _ in } }

    private func rows<T>(_ sql: String, _ values: Any?..., read: (Row) -> T) throws -> [T] {
        var rows: [T] = []
        try step(sql, values) { rows.append(read($0)) }
        return rows
    }

    private func step(_ sql: String, _ values: [Any?], _ row: (Row) throws -> Void) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw failure }
        defer { sqlite3_finalize(statement) }
        for (index, value) in values.enumerated() {
            let at = Int32(index + 1)
            switch value {
            case let value as Int: sqlite3_bind_int64(statement, at, Int64(value))
            case let value as Date: sqlite3_bind_int64(statement, at, Int64(value.timeIntervalSince1970))
            // -1 is SQLITE_TRANSIENT, a macro Swift can't import: SQLite copies the text.
            case let value as String: sqlite3_bind_text(statement, at, value, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            default: sqlite3_bind_null(statement, at)
            }
        }
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: try row(Row(statement: statement))
            case SQLITE_DONE: return
            default: throw failure
            }
        }
    }

    private func transaction(_ body: () throws -> Void) throws {
        try run("BEGIN IMMEDIATE")
        do {
            try body()
            try run("COMMIT")
        } catch {
            try? run("ROLLBACK")
            throw error
        }
    }
}

extension AppDelegate {
    /// A project as the history knows it, "owner/repo", also for the user's own, so another account's of the same name
    /// is another project.
    func fullName(_ repo: String) -> String {
        guard !isAdded(repo), let login = defaults.string(forKey: "login") else { return repo }
        return "\(login)/\(repo)"
    }

    /// The other way round from fullName.
    func shortName(_ name: String) -> String {
        guard let login = defaults.string(forKey: "login"), name.hasPrefix("\(login)/") else { return name }
        return String(name.dropFirst(login.count + 1))
    }

    /// With "~" for the home folder, to show.
    var historyPath: String { (folder.appending(path: Store.file).path as NSString).abbreviatingWithTildeInPath }

    /// The history file, or while it can't be opened one in memory that starts with the old days, so the app keeps
    /// working. The file is tried again on each refresh.
    func openStore() -> Store {
        // Earlier versions wrote the days by the Mac's own calendar.
        let old = (defaults.dictionary(forKey: "history") as? [String: [String: Int]] ?? [:]).mapValues { gregorianDays($0) }
        let named = Dictionary(old.map { (fullName($0.key), $0.value) }, uniquingKeysWith: { $0.merging($1, uniquingKeysWith: +) })
        do {
            return try Store(in: folder, old: named)
        } catch {
            log.error("history file: \(String(describing: error), privacy: .public)")
            return try! Store(in: nil, old: named)
        }
    }

    /// Returns the milestones to tell about, none while they can't be saved, as they would be told again.
    func recordHistory(_ fetched: [String: [GitHubRelease]], at now: Date = .now) -> [Milestone] {
        var reached: [Milestone] = []
        if !store.saved {
            let again = openStore()
            if again.saved { store = again }
        }
        let previous = shownReleases
        do {
            reached = try store.record(
                fetched.map { Store.Found(project: fullName($0.key), releases: $0.value, previous: previous?[$0.key]) }, last: lastRefresh, at: now,
                goals: goals)
            historyFailed = !store.saved
        } catch {
            historyFailed = true
            log.error("history not saved: \(String(describing: error), privacy: .public)")
        }
        (settingsWindow?.delegate as? SettingsModel)?.historyChanged()
        return historyFailed ? [] : announced(reached)
    }
}

/// Days written as "yyyy-MM-dd" in `calendar`, in the Gregorian one.
nonisolated func gregorianDays(_ days: [String: Int], from calendar: Calendar = .current) -> [String: Int] {
    guard calendar.identifier != .gregorian else { return days }
    let moved = days.compactMap { key, downloads -> (String, Int)? in
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)) else { return nil }
        return (day(date, calendar: .days), downloads)
    }
    return Dictionary(moved, uniquingKeysWith: +)
}
