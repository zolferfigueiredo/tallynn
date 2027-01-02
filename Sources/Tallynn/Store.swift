import Foundation
import SQLite3

nonisolated struct StoreError: Error { let message: String }

extension Calendar {
    /// Days are kept by the Gregorian calendar whichever one the Mac shows, so changing that doesn't move them. Weeks
    /// start on Sunday, whatever the Mac's region says.
    nonisolated static var days: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .current
        calendar.firstWeekday = 1
        return calendar
    }
}

/// Each file's new downloads by local day, kept five years in one SQLite file. GitHub only gives counts so far, so a
/// file's downloads are the rises over the highest count it had: one GitHub lowers and raises again isn't counted
/// twice, and what a refresh missed is in the next one's rise. Used from one thread at a time: the app's on the main
/// one, a copy for an export wherever that runs.
nonisolated final class Store: @unchecked Sendable {
    static let file = "history.sqlite"
    static let years = 5

    private let db: OpaquePointer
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
        // By GitHub's id, so a release stays skipped under another name of its own or its project's. Not in `create` with
        // a new user_version: an earlier Tallynn then still opens the file.
        try run("CREATE TABLE IF NOT EXISTS skipped(release INTEGER PRIMARY KEY)")
        // What is shown, announced or exported reads this one. Recording reads release.
        try run("CREATE TEMP VIEW counted AS SELECT * FROM release WHERE id NOT IN (SELECT release FROM skipped)")
    }

    deinit { sqlite3_close_v2(db) }

    /// All of it as it is now, in memory, to read while refreshes go on being saved here.
    func copy() throws -> Store {
        let copy = try Store(in: nil)
        guard let backup = sqlite3_backup_init(copy.db, "main", db, "main") else { throw copy.failure }
        let status = sqlite3_backup_step(backup, -1)
        sqlite3_backup_finish(backup)
        guard status == SQLITE_DONE else { throw StoreError(message: String(cString: sqlite3_errstr(status))) }
        return copy
    }

    // A file and a release have GitHub's own ids: a renamed file keeps its, one uploaded again gets a new one. So has a
    // project in `github`, once the user's own was seen signed in: GitHub gives no id with an added one's releases.
    // `count` is GitHub's last answer, `peak` the highest, `gone` the last look that had the file, once one doesn't. A
    // day's rise is late when the file was left out of the looks before it, so it is no download of that day. A look has
    // a bit for each hour of its day with a refresh: without one, no downloads is no zero. A milestone's file is '' for
    // the whole project, and its date NULL when it was passed before Tallynn could see it. hour has a release's rises for
    // the forecast, for 35 days. old_day has the downloads no file is known for.
    private func create(_ old: [String: [String: Int]]) throws {
        try transaction {
            for table in [
                "project(id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE COLLATE NOCASE, seen INTEGER, github INTEGER)",
                "release(id INTEGER PRIMARY KEY, project INTEGER NOT NULL, tag TEXT NOT NULL, published INTEGER, tracked INTEGER NOT NULL)",
                "file(id INTEGER PRIMARY KEY, release INTEGER NOT NULL, name TEXT NOT NULL, series TEXT NOT NULL, count INTEGER NOT NULL, peak INTEGER NOT NULL, gone INTEGER)",
                "day(file INTEGER NOT NULL, day TEXT NOT NULL, late INTEGER NOT NULL, rise INTEGER NOT NULL, count INTEGER NOT NULL, since INTEGER, at INTEGER NOT NULL, PRIMARY KEY(file, day, late)) WITHOUT ROWID",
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

    struct Found {
        let project: String
        let releases: [GitHubRelease]
        /// The refresh before, nil after a quiet baseline.
        let previous: [Release]?
        /// Set while refreshes couldn't be saved.
        var unsaved: Unsaved?

        fileprivate var github: Int? { releases.first?.repoID }
        fileprivate var ids: String { releases.map { String($0.id) }.joined(separator: ",") }
    }

    typealias Move = (from: String, to: String)

    /// What a project had before the first refresh that couldn't be saved: the next one that is counts from there.
    struct Unsaved: Codable, Equatable {
        let at: Date
        let releases: [Release]
    }

    struct Recorded {
        /// The milestones it got to.
        var reached: [Milestone] = []
        /// The projects that couldn't be saved. The others were.
        var failed: [String: any Error] = [:]
    }

    /// What a refresh found, for each project all of it or nothing. `last` is the refresh before it. `moved` hears of the
    /// projects that go on under another name, all at once, before any `goals` are asked for.
    @discardableResult
    func record(
        _ found: [Found], last: Date?, at now: Date, calendar: Calendar = .days, goals: (String) -> [Int] = { _ in [] },
        moved: ([Move]) -> Void = { _ in }
    ) throws -> Recorded {
        var recorded = Recorded()
        try transaction {
            do {
                moved(try transaction("SAVEPOINT part") { try carryOver(found) })
            } catch {
                for found in found where try otherName(of: found) != nil { recorded.failed[found.project] = error }
            }
            for found in found {
                do {
                    try transaction("SAVEPOINT part") {
                        recorded.reached += try record(found, last: last, at: now, calendar: calendar, goals: goals(found.project))
                    }
                } catch {
                    recorded.failed[found.project] = error
                }
            }
            let oldest = day(months(Self.years * 12, until: now, calendar: calendar).first ?? now, calendar: calendar)
            for table in ["day", "old_day", "look"] { try run("DELETE FROM \(table) WHERE day < ?", oldest) }
            try run("DELETE FROM hour WHERE hour < ?", Int(now.timeIntervalSince1970) / 3600 - 35 * 24)
        }
        return recorded
    }

    /// GitHub's ids outlive a new name or owner: what is known by them goes on under the name they came with now. The
    /// names are freed first, as another project may have taken one. A project whose name is now another's is set aside
    /// whole, under a name GitHub doesn't allow, until its own repository is seen again.
    private func carryOver(_ found: [Found]) throws -> [Move] {
        // Counted without its id, a repository goes on with what its name had. Once the id says it's another one, the
        // releases listed leave, and the rest is the old one's.
        for here in found {
            guard let github = here.github else { continue }
            let theirs = "SELECT id FROM project WHERE github != ?1 AND id IN (SELECT project FROM release WHERE id IN (\(here.ids)))"
            guard let id = try rows(theirs, github, read: { $0.int(0) }).first else { continue }
            try run(
                "INSERT INTO project(name, seen, github) SELECT ?1, seen, ?2 FROM project WHERE id = ?3 AND NOT EXISTS (SELECT 1 FROM project WHERE github = ?2)",
                "//\(github)", github, id)
            try run("UPDATE release SET project = (SELECT id FROM project WHERE github = ?1) WHERE id IN (\(here.ids)) AND project IN (\(theirs))", github)
        }
        var moves: [(id: Int, from: String, to: String)] = []
        for here in found {
            guard let (id, name) = try otherName(of: here) else { continue }
            if let there = found.first(where: { $0.project.caseInsensitiveCompare(name) == .orderedSame }) {
                // One shown under both its names stays where it is.
                if !Set(there.releases.map(\.id)).isDisjoint(with: here.releases.map(\.id)) { continue }
                // Another project has the old name, and is recorded there already: only the releases leave.
                if try !rows("SELECT 1 FROM release WHERE project = ? AND id IN (\(there.ids))", id, read: { $0.int(0) }).isEmpty {
                    try run("UPDATE release SET project = ? WHERE id IN (\(here.ids))", try self.id(of: here.project))
                    continue
                }
            }
            moves.append((id, name, here.project))
        }
        for move in moves { try run("UPDATE project SET name = ? WHERE id = ?", "/\(move.id)", move.id) }
        var aside: [Move] = []
        for here in found {
            // By the ids of both, else by the releases: none that this name had is among the ones listed with a moved one.
            let another = try rows(
                """
                SELECT id FROM project WHERE name = ?1 AND CASE WHEN github IS NOT NULL AND ?2 IS NOT NULL THEN github != ?2
                ELSE ?3 AND EXISTS (SELECT 1 FROM release WHERE project = project.id)
                AND NOT EXISTS (SELECT 1 FROM release WHERE project = project.id AND id IN (\(here.ids))) END
                """, here.project, here.github, moves.contains { $0.to == here.project } ? 1 : 0
            ) { $0.int(0) }
            for id in another {
                aside.append((here.project, "\(here.project) (\(id))"))
                try run("UPDATE project SET name = ? WHERE id = ?", aside.last?.to, id)
            }
        }
        for move in moves {
            if let there = try rows("SELECT id FROM project WHERE name = ? AND id != ?", move.to, move.id, read: { $0.int(0) }).first {
                for sql in [
                    """
                    UPDATE file SET gone = seen FROM release JOIN project ON project.id = release.project WHERE release.id = file.release
                    AND project.id IN (?1, ?2) AND gone IS NULL AND seen < (SELECT max(seen) FROM project WHERE id IN (?1, ?2))
                    """,
                    "UPDATE release SET project = ?2 WHERE project = ?1",
                    "INSERT INTO look SELECT ?2, day, hours FROM look WHERE project = ?1 ON CONFLICT DO UPDATE SET hours = hours | excluded.hours",
                    "INSERT INTO old_day SELECT ?2, day, rise FROM old_day WHERE project = ?1 ON CONFLICT DO UPDATE SET rise = rise + excluded.rise",
                    "INSERT INTO milestone SELECT ?2, file, goal, reached FROM milestone WHERE project = ?1 ON CONFLICT DO UPDATE SET reached = min(reached, excluded.reached)",
                    "UPDATE project SET seen = (SELECT max(seen) FROM project WHERE id IN (?1, ?2)), github = (SELECT max(github) FROM project WHERE id IN (?1, ?2)) WHERE id = ?2",
                    "DELETE FROM look WHERE project = ?1", "DELETE FROM old_day WHERE project = ?1",
                    "DELETE FROM milestone WHERE project = ?1", "DELETE FROM project WHERE id = ?1",
                ] { try run(sql, move.id, there) }
            } else {
                try run("UPDATE project SET name = ? WHERE id = ?", move.to, move.id)
            }
        }
        return moves.map { ($0.from, $0.to) } + aside
    }

    /// The project that is this repository, or has its releases, under another name.
    private func otherName(of found: Found) throws -> (id: Int, name: String)? {
        try rows(
            "SELECT id, name FROM project WHERE name != ?1 AND (github = ?2 OR id IN (SELECT project FROM release WHERE id IN (\(found.ids)))) LIMIT 1", found.project,
            found.github
        ) { ($0.int(0), $0.text(1)) }.first
    }

    private func record(_ found: Found, last: Date?, at now: Date, calendar: Calendar, goals: [Int]) throws -> [Milestone] {
        // Shown under two names, and recorded under the other.
        if try otherName(of: found) != nil { return [] }
        let today = day(now, calendar: calendar)
        let project = try id(of: found.project)
        let seen = try rows("SELECT seen FROM project WHERE id = ?", project) { $0.date(0) }.first ?? nil
        var known: [Int: (name: String, series: String, count: Int, peak: Int, gone: Date?)] = [:]
        try each("SELECT file.id, file.name, series, count, peak, gone FROM file JOIN release ON release.id = file.release WHERE project = ?", project) {
            known[$0.int(0)] = ($0.text(1), $0.text(2), $0.int(3), $0.int(4), $0.date(5))
        }
        // The first refresh after updating still has the version before's last look.
        let last = seen ?? found.unsaved?.at ?? (found.previous == nil ? nil : last)
        let earlier = seen == nil ? found.unsaved?.releases ?? found.previous : nil
        // GitHub sometimes answers with an empty list for a project that has releases.
        if found.releases.isEmpty, !known.isEmpty || earlier?.isEmpty == false { return [] }
        var listed: Set<Int> = []
        var new: [String: Int] = [:]  // downloads by file across versions, '' for the project's
        let skipped = try skipped()[found.project.lowercased()] ?? []

        for release in found.releases {
            try run(
                "INSERT INTO release VALUES(?, ?, ?, ?, ?) ON CONFLICT(id) DO UPDATE SET tag = excluded.tag, published = excluded.published",
                release.id, project, release.tagName, release.publishedAt, release.publishedAt.flatMap { out in last.map { isNew(out, since: $0) } == true ? out : nil } ?? now)
            // Also one deleted and made again, which has a new id.
            let skips = skipped.contains(release.tagName)
            if skips { try run("INSERT OR IGNORE INTO skipped VALUES(?)", release.id) }
            var rises = 0, since = last, wasAway = false
            let files = release.assets.filter { counted($0.name) }
            let series = seriesNames(files.map(\.name), tag: release.tagName)
            // That version kept a release's downloads but not its files': the ones since are the file's when there is
            // only one, else the project's.
            let before = earlier?.first { $0.tag == release.tagName }?.downloads
            let missed = before.map { max(0, files.reduce(0) { $0 + $1.downloadCount } - $0) } ?? 0
            for file in files {
                listed.insert(file.id)
                let count = file.downloadCount, series = series[file.name] ?? file.name
                // Not in the look before this one, or its project was left out for a whole day: what came since isn't
                // today's.
                let gone = known[file.id]?.gone, from = gone ?? last
                let late = gone.map { day($0, calendar: calendar) < today } ?? (found.previous == nil && last.map { skipsADay($0, today, calendar) } == true)
                var rise = 0
                if let old = known[file.id] {
                    if old != (file.name, series, count, max(old.peak, count), nil) {
                        try run(
                            "UPDATE file SET name = ?, series = ?, count = ?, peak = ?, gone = NULL WHERE id = ?",
                            file.name, series, count, max(old.peak, count), file.id)
                    }
                    rise = max(0, count - old.peak)
                    if old.count != count { try add(rise, to: file.id, late: late, count: count, since: from, at: now, today: today) }
                } else {
                    // A file that is new since the last look had none then. Any other is a quiet baseline.
                    let born = max(file.createdAt ?? .distantPast, release.publishedAt ?? .distantPast)
                    rise = before != nil ? (files.count == 1 ? missed : 0) : last.map { isNew(born, since: $0) } == true ? count : 0
                    try run("INSERT INTO file VALUES(?, ?, ?, ?, ?, ?, NULL)", file.id, release.id, file.name, series, count, count)
                    try add(rise, to: file.id, late: late && rise > 0, count: count, since: rise > 0 ? last : nil, at: now, today: today)
                }
                if late {
                    wasAway = true
                    continue
                }
                if rise > 0, let from, let before = since { since = min(from, before) }
                if !skips {
                    new[series, default: 0] += rise
                    new["", default: 0] += rise
                }
                rises += rise
            }
            if files.count > 1, missed > 0 {
                try addOldDay(project, today, missed)
                new["", default: 0] += missed
                rises += missed
            }
            // The forecast starts over: nothing says when the downloads made while it was away came.
            if wasAway { try run("UPDATE release SET tracked = ? WHERE id = ?", now, release.id) }
            if rises > 0, let since {
                try run(
                    """
                    INSERT INTO hour VALUES(?, ?, ?, ?, ?) ON CONFLICT(release, hour) DO UPDATE SET rise = rise + excluded.rise, at = excluded.at
                    """, release.id, Int(now.timeIntervalSince1970) / 3600, rises, since, now)
            }
        }
        for (id, file) in known where file.gone == nil && !listed.contains(id) { try run("UPDATE file SET gone = ? WHERE id = ?", seen, id) }
        try run(
            "INSERT INTO look VALUES(?, ?, ?) ON CONFLICT(project, day) DO UPDATE SET hours = hours | excluded.hours", project, today,
            1 << calendar.component(.hour, from: now))
        try run("UPDATE project SET seen = ?, github = COALESCE(github, ?) WHERE id = ?", now, found.github, project)
        let reached = try note(goals, of: project, new: new, at: now)
        // Quiet after a baseline: the first refresh after updating, after ticking or signing in, or with another number
        // of releases counted. One that couldn't be saved was that baseline.
        return seen == nil && found.unsaved == nil || found.previous == nil ? [] : reached.map { Milestone(project: found.project, file: $0.file, goal: $0.goal) }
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
        try each("SELECT series, SUM(peak) FROM file JOIN counted ON counted.id = file.release WHERE project = ? GROUP BY series", project) {
            totals[$0.text(0)] = $0.int(1)
        }
        totals[""] = totals.values.reduce(0, +)
        return totals
    }

    private func id(of project: String) throws -> Int {
        try run("INSERT INTO project(name) VALUES(?) ON CONFLICT DO NOTHING", project)
        return try rows("SELECT id FROM project WHERE name = ?", project) { $0.int(0) }[0]
    }

    private func add(_ rise: Int, to file: Int, late: Bool, count: Int, since: Date?, at now: Date, today: String) throws {
        try run(
            """
            INSERT INTO day VALUES(?, ?, ?, ?, ?, ?, ?) ON CONFLICT(file, day, late) DO UPDATE
            SET rise = rise + excluded.rise, count = excluded.count, since = COALESCE(since, excluded.since), at = excluded.at
            """, file, today, late ? 1 : 0, rise, count, since, now)
    }

    private func addOldDay(_ project: Int, _ day: String, _ rise: Int) throws {
        try run("INSERT INTO old_day VALUES(?, ?, ?) ON CONFLICT(project, day) DO UPDATE SET rise = rise + excluded.rise", project, day, rise)
    }

    /// A project's new downloads by day and file, from one day up to but not including another. Late ones have no day.
    func rises(of project: String, from: String = "", before: String = "9999", limit: Int = -1) throws -> [Rise] {
        try rows(
            """
            SELECT day.day, series, SUM(rise) FROM day JOIN file ON file.id = day.file JOIN counted ON counted.id = file.release
            JOIN project ON project.id = counted.project
            WHERE project.name = ?1 AND day.day >= ?2 AND day.day < ?3 AND rise > 0 AND late = 0 GROUP BY day.day, series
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

    /// What `clear` would take from a project: its downloads, skipped versions' too, and the days recorded.
    func recorded(of project: String, from: String, to: String) throws -> (downloads: Int, days: Int) {
        let downloads = try rows(
            """
            SELECT COALESCE(SUM(rise), 0) FROM (
            SELECT rise FROM day JOIN file ON file.id = day.file JOIN release ON release.id = file.release JOIN project ON project.id = release.project
            WHERE project.name = ?1 AND late = 0 AND day.day >= ?2 AND day.day <= ?3
            UNION ALL SELECT rise FROM old_day JOIN project ON project.id = old_day.project WHERE project.name = ?1 AND day >= ?2 AND day <= ?3)
            """, project, from, to
        ) { $0.int(0) }[0]
        return (downloads, try recordedDays(of: project).filter { $0 >= from && $0 <= to }.count)
    }

    /// Takes a project's days out for good, both ends included. A file's `peak` stays, so no refresh counts them again,
    /// and neither the totals nor the milestones change. The forecast starts over after them: without their hours they
    /// would be days without a download.
    func clear(_ project: String, from: Date, to: Date, at now: Date = .now, calendar: Calendar = .days) throws {
        let start = calendar.startOfDay(for: from)
        guard let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: to)) else { return }
        let first = day(from, calendar: calendar), last = day(to, calendar: calendar)
        try transaction {
            guard let id = try rows("SELECT id FROM project WHERE name = ?", project, read: { $0.int(0) }).first else { return }
            try run(
                "DELETE FROM day WHERE file IN (SELECT file.id FROM file JOIN release ON release.id = file.release WHERE project = ?) AND day >= ? AND day <= ?",
                id, first, last)
            for table in ["old_day", "look"] { try run("DELETE FROM \(table) WHERE project = ? AND day >= ? AND day <= ?", id, first, last) }
            try run("DELETE FROM hour WHERE release IN (SELECT id FROM release WHERE project = ?) AND at >= ? AND at < ?", id, start, end)
            try run("UPDATE release SET tracked = ?2 WHERE project = ?1 AND tracked < ?2", id, min(end, now))
        }
    }

    func hasDownloads(_ project: String) throws -> Bool { try !rises(of: project, limit: 1).isEmpty }

    /// A project's files across versions, the most downloaded so far first.
    func series(of project: String) throws -> [String] {
        try rows(
            """
            SELECT series FROM file JOIN counted ON counted.id = file.release JOIN project ON project.id = counted.project
            WHERE project.name = ? GROUP BY series ORDER BY SUM(peak) DESC, series
            """, project
        ) { $0.text(0) }
    }

    /// The projects with something recorded, also the ones no longer counted.
    func projects() throws -> [String] {
        try rows("SELECT name FROM project WHERE id IN (SELECT project FROM look UNION SELECT project FROM old_day)") { $0.text(0) }
    }

    /// Every recorded day of a project's files, oldest first, after the ones of the project as a whole: from before files
    /// were known, and a 0 for a day it was looked at without a new download.
    func exportRows(of project: String, calendar: Calendar = .days, row: (ExportRow) throws -> Void) throws {
        try each(
            """
            WITH own AS (SELECT id FROM project WHERE name = ?)
            SELECT day, rise, 1 FROM old_day WHERE project IN own
            UNION ALL SELECT day, 0, 0 FROM look WHERE project IN own AND day NOT IN (SELECT day FROM old_day WHERE project IN own) AND day NOT IN
            (SELECT day FROM day JOIN file ON file.id = day.file JOIN counted ON counted.id = file.release WHERE project IN own AND late = 0)
            ORDER BY day
            """, project
        ) { try row(ExportRow(repository: project, day: $0.text(0), newDownloads: $0.int(1), source: $0.int(2) == 1 ? .repositoryOnly : .observed)) }
        try each(
            """
            SELECT day.day, tag, file.name, day.count, rise, at, since, late FROM day JOIN file ON file.id = day.file
            JOIN counted ON counted.id = file.release JOIN project ON project.id = counted.project
            WHERE project.name = ? ORDER BY day.day, published, file.name, late DESC
            """, project
        ) {
            let day = $0.text(0), tag = $0.text(1), version = versionNumber(tag), at = $0.date(5), since = $0.int(4) > 0 ? $0.date(6) : nil
            try row(
                ExportRow(
                    repository: project, release: tag, version: version.isEmpty ? tag : version, asset: $0.text(2), day: day, downloadCount: $0.int(3),
                    newDownloads: $0.int(4), observedAt: at, previousObservedAt: since,
                    source: $0.int(7) == 1 || since.map { skipsADay($0, day, calendar) } == true ? .reconstructed : .observed))
        }
    }

    /// No look on at least one whole day before `day`.
    private func skipsADay(_ since: Date, _ day: String, _ calendar: Calendar) -> Bool {
        calendar.date(byAdding: .day, value: 1, to: since).map { Tallynn.day($0, calendar: calendar) < day } == true
    }

    /// A project's releases, newest first, with their rises of the last weeks, as of the last look at it, and how many
    /// hours had a look that day and the six before.
    func tracks(of project: String, calendar: Calendar = .days) throws -> (tracks: [Track], looked: Int, now: Date)? {
        guard let (id, seen) = try rows("SELECT id, seen FROM project WHERE name = ?", project, read: { ($0.int(0), $0.date(1)) }).first, let seen
        else { return nil }
        var steps: [Int: [Track.Step]] = [:]
        try each("SELECT release, since, at, rise FROM hour JOIN release ON release.id = hour.release WHERE project = ? AND at >= tracked", id) {
            guard let since = $0.date(1), let at = $0.date(2) else { return }
            steps[$0.int(0), default: []].append(.init(since: since, at: at, downloads: $0.int(3)))
        }
        let tracks = try rows(
            """
            SELECT counted.id, tag, published, tracked, SUM(count) FROM counted JOIN file ON file.release = counted.id
            WHERE project = ? AND gone IS NULL GROUP BY counted.id ORDER BY published DESC
            """, id
        ) { Track(tag: $0.text(1), published: $0.date(2), tracked: $0.date(3) ?? seen, downloads: $0.int(4), steps: steps[$0.int(0)] ?? []) }
        let looks = try rows("SELECT hours FROM look WHERE project = ? AND day >= ?", id, day(seen - 6 * 86400, calendar: calendar)) { $0.int(0).nonzeroBitCount }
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
            SELECT tag, file.name, count FROM file JOIN counted ON counted.id = file.release JOIN project ON project.id = counted.project
            WHERE project.name = ? AND gone IS NULL AND count > 0 ORDER BY file.name
            """, project
        ) { files[$0.text(0), default: []].append(FileCount(name: $0.text(1), downloads: $0.int(2))) }
        return files
    }

    struct Version: Equatable {
        let tag: String
        let downloads: Int
        let skipped: Bool
    }

    /// Every version recorded, newest first, also the ones skipped or no longer among those counted.
    func versions(of project: String) throws -> [Version] {
        try rows(
            """
            SELECT tag, COALESCE(SUM(count) FILTER (WHERE gone IS NULL), SUM(count), 0), MAX(release.id IN (SELECT release FROM skipped))
            FROM release JOIN project ON project.id = release.project LEFT JOIN file ON file.release = release.id
            WHERE project.name = ? GROUP BY tag ORDER BY MAX(published) DESC, MAX(release.id) DESC
            """, project
        ) { Version(tag: $0.text(0), downloads: $0.int(1), skipped: $0.int(2) == 1) }
    }

    /// The versions left out everywhere, by their project in lower case, as GitHub's names ignore case.
    func skipped() throws -> [String: Set<String>] {
        var skipped: [String: Set<String>] = [:]
        try each("SELECT project.name, tag FROM skipped JOIN release ON release.id = skipped.release JOIN project ON project.id = release.project") {
            skipped[$0.text(0).lowercased(), default: []].insert($0.text(1))
        }
        return skipped
    }

    /// A skipped version goes on being recorded, so once counted again it has all its days.
    func skip(_ tag: String, of project: String, _ on: Bool) throws {
        let releases = "SELECT release.id FROM release JOIN project ON project.id = release.project WHERE project.name = ? AND tag = ?"
        try run(on ? "INSERT OR IGNORE INTO skipped \(releases)" : "DELETE FROM skipped WHERE release IN (\(releases))", project, tag)
    }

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

    /// All of it or nothing. "SAVEPOINT part" is a part of another one, which can go on without it.
    @discardableResult
    private func transaction<T>(_ begin: String = "BEGIN IMMEDIATE", _ body: () throws -> T) throws -> T {
        let part = begin != "BEGIN IMMEDIATE"
        try run(begin)
        do {
            let result = try body()
            try run(part ? "RELEASE part" : "COMMIT")
            return result
        } catch {
            try? run(part ? "ROLLBACK TO part" : "ROLLBACK")
            if part { try? run("RELEASE part") }
            throw error
        }
    }
}

extension AppDelegate {
    /// A project as the history knows it, "owner/repo", also for the user's own, so another account's of the same name
    /// is another project.
    func fullName(_ repo: String) -> String { fullName(repo, login: defaults.string(forKey: "login")) }

    private func fullName(_ repo: String, login: String?) -> String {
        guard !isAdded(repo), let login else { return repo }
        return "\(login)/\(repo)"
    }

    /// The other way round from fullName. One of the user's own added while signed out is shown by its full name.
    func shortName(_ name: String) -> String {
        guard !shownRepos.contains(name), let login = defaults.string(forKey: "login"), name.hasPrefix("\(login)/") else { return name }
        return String(name.dropFirst(login.count + 1))
    }

    /// With "~" for the home folder, to show.
    var historyPath: String { (folder.appending(path: Store.file).path as NSString).abbreviatingWithTildeInPath }

    /// The history file, or while it can't be opened one in memory that starts with the old days, so the app keeps
    /// working. The file is tried again on each refresh.
    func openStore() -> Store {
        // Earlier versions wrote the days by the Mac's own calendar.
        let old = (defaults.dictionary(forKey: "history") as? [String: [String: Int]] ?? [:]).mapValues { gregorianDays($0) }
        let login = defaults.string(forKey: "historyLogin") ?? defaults.string(forKey: "login")
        let named = Dictionary(old.map { (fullName($0.key, login: login), $0.value) }, uniquingKeysWith: { $0.merging($1, uniquingKeysWith: +) })
        do {
            return try Store(in: folder, old: named)
        } catch {
            log.error("history file: \(String(describing: error), privacy: .public)")
            return try! Store(in: nil, old: named)
        }
    }

    /// By full name.
    var unsaved: [String: Store.Unsaved] {
        get { (try? JSONDecoder().decode([String: Store.Unsaved].self, from: defaults.data(forKey: "unsaved") ?? Data())) ?? [:] }
        set { if newValue != unsaved { defaults.set(newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue), forKey: "unsaved") } }
    }

    /// Returns the milestones to tell about, none while they can't be saved, as they would be told again.
    func recordHistory(_ fetched: [String: [GitHubRelease]], at now: Date = .now) -> [Milestone] {
        if !store.saved {
            let again = openStore()
            if again.saved { store = again }
        }
        let previous = listedReleases, last = lastRefresh
        var unsaved = unsaved, recorded = Store.Recorded()
        let found = fetched.map { Store.Found(project: fullName($0.key), releases: $0.value, previous: previous?[$0.key], unsaved: unsaved[fullName($0.key)]) }
        do {
            recorded = try store.record(found, last: last, at: now, goals: goals, moved: moveGoals)
        } catch {
            for found in found { recorded.failed[found.project] = error }
        }
        for (name, error) in recorded.failed {
            log.error("history of \(name, privacy: .public) not saved: \(String(describing: error), privacy: .public)")
        }
        historyFailed = !store.saved || !recorded.failed.isEmpty
        for (repo, releases) in fetched {
            let name = fullName(repo)
            let before = unsaved[name] ?? last.flatMap { last in previous?[repo].map { Store.Unsaved(at: last, releases: $0) } }
            // An empty answer for one that has releases saves nothing either.
            if !store.saved || recorded.failed[name] != nil || releases.isEmpty && before?.releases.isEmpty == false {
                unsaved[name] = before ?? .init(at: now, releases: releaseDownloads(releases))
            } else {
                unsaved[name] = nil
            }
        }
        self.unsaved = unsaved
        (settingsWindow?.delegate as? SettingsModel)?.historyChanged()
        return store.saved ? announced(recorded.reached) : []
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
