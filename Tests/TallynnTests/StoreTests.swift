import Foundation
import SQLite3
import Testing
@testable import Tallynn

/// A folder of its own under the test run's temporary one, never the app's.
func temporaryFolder() -> URL { FileManager.default.temporaryDirectory.appending(path: "tallynn-test-\(UUID().uuidString)") }

/// Preferences of its own, never the app's. A path keeps their file out of ~/Library/Preferences.
func temporaryDefaults() -> UserDefaults { UserDefaults(suiteName: temporaryFolder().path)! }

func asset(_ id: Int, _ name: String, _ count: Int, created: String = "2026-01-01") -> GitHubRelease.Asset {
    .init(id: id, name: name, downloadCount: count, createdAt: date(created))
}

func release(_ id: Int, _ tag: String, published: String = "2026-01-01", _ files: GitHubRelease.Asset...) -> GitHubRelease {
    .init(id: id, tagName: tag, draft: false, publishedAt: date(published), assets: files)
}

extension Store {
    func days(of project: String) throws -> [String: Int] {
        Dictionary(try rises(of: project).map { ($0.day, $0.downloads) }, uniquingKeysWith: +)
    }

    func look(_ releases: [GitHubRelease], of project: String = "z/app", previous: [Release]? = [], last: Date? = nil, at now: String) throws {
        let recorded = try record([Found(project: project, releases: releases, previous: previous)], last: last, at: date(now), calendar: utc)
        if let error = recorded.failed.values.first { throw error }
    }
}

@MainActor @Test func aRefreshAddsNewDownloadsToItsDay() throws {
    let store = try Store(in: nil)
    try store.look([release(1, "v1", asset(1, "App.dmg", 225))], at: "2026-12-20")
    #expect(try store.days(of: "z/app") == [:])  // a baseline
    try store.look([release(1, "v1", asset(1, "App.dmg", 230))], at: "2026-12-21")
    try store.look([release(1, "v1", asset(1, "App.dmg", 232))], at: "2026-12-21")
    try store.look([release(2, "v2", published: "2026-12-22", asset(2, "App.dmg", 4, created: "2026-12-22")), release(1, "v1", asset(1, "App.dmg", 233))], at: "2026-12-22")
    #expect(try store.days(of: "z/app") == ["2026-12-21": 7, "2026-12-22": 5])
    #expect(try store.days(of: "Z/App").count == 2)  // GitHub's names ignore case
    #expect(try store.days(of: "other/app") == [:])
}

@MainActor @Test func aCountThatFallsAndRecoversIsntCountedTwice() throws {
    let store = try Store(in: nil)
    for (count, day) in [(100, "2026-12-20"), (90, "2026-12-21"), (100, "2026-12-22"), (103, "2026-12-23")] {
        try store.look([release(1, "v1", asset(1, "App.dmg", count))], at: day)
    }
    #expect(try store.days(of: "z/app") == ["2026-12-23": 3])
}

@MainActor @Test func renamedReplacedAndReturningFiles() throws {
    let store = try Store(in: nil)
    try store.look([release(1, "v1", asset(1, "App.dmg", 50))], at: "2026-12-20")
    try store.look([release(1, "v1", asset(1, "Better.dmg", 52))], at: "2026-12-21")  // the same file, renamed
    #expect(try store.days(of: "z/app") == ["2026-12-21": 2])
    // Uploaded again: a new file from 0, and what the old one had stays.
    try store.look([release(1, "v1", asset(2, "Better.dmg", 3, created: "2026-12-22"))], at: "2026-12-22")
    #expect(try store.days(of: "z/app") == ["2026-12-21": 2, "2026-12-22": 3])
    // An old release back among the newest, or more of them counted: its downloads were made long ago.
    try store.look([release(1, "v1", asset(2, "Better.dmg", 3)), release(9, "v0", asset(9, "Old.dmg", 500))], at: "2026-12-23")
    #expect(try store.days(of: "z/app").count == 2)
    try store.look([release(1, "v1", asset(2, "Better.dmg", 3)), release(9, "v0", asset(9, "Old.dmg", 501))], at: "2026-12-24")
    #expect(try store.days(of: "z/app")["2026-12-24"] == 1)
}

@MainActor @Test func anEmptyAnswerIsNoLook() throws {
    let store = try Store(in: nil)
    try store.look([release(1, "v1", asset(1, "App.dmg", 50))], at: "2026-12-20")
    try store.look([], at: "2026-12-21")
    try store.look([release(1, "v1", asset(1, "App.dmg", 51))], at: "2026-12-22")
    #expect(try store.days(of: "z/app") == ["2026-12-22": 1])
}

@MainActor @Test func theFirstRefreshAfterUpdatingAddsWhatCameSinceTheLast() throws {
    let old = ["z/app": ["2026-12-20": 4, "2026-12-21": 5]]
    let store = try Store(in: nil, old: old)
    #expect(try store.days(of: "z/app") == old["z/app"])
    try store.look(
        [
            release(3, "v3", published: "2026-12-21", asset(5, "App.dmg", 2, created: "2026-12-21")),
            release(2, "v2", asset(1, "App.dmg", 12), asset(2, "App.zip", 9)), release(1, "v1", asset(3, "App.dmg", 31)),
        ],
        previous: [Release(tag: "v2", downloads: 20), Release(tag: "v1", downloads: 30)], last: date("2026-12-21") - 3600, at: "2026-12-21")
    #expect(try store.days(of: "z/app") == ["2026-12-20": 4, "2026-12-21": 5 + 2 + 1 + 1])
}

@MainActor @Test func daysAreKeptFiveYears() throws {
    let store = try Store(in: nil, old: ["z/app": ["2021-12-31": 1, "2022-01-01": 2]])
    try store.look([release(1, "v1", asset(1, "App.dmg", 1))], at: "2022-01-01")
    try store.look([release(1, "v1", asset(1, "App.dmg", 9))], at: "2026-12-21")
    #expect(try store.days(of: "z/app") == ["2022-01-01": 2, "2026-12-21": 8])
}

@MainActor @Test func daysOfAnotherCalendarAreMovedToTheGregorianOne() {
    var buddhist = Calendar(identifier: .buddhist)
    buddhist.timeZone = .current
    #expect(gregorianDays(["2569-12-21": 3], from: buddhist) == ["2026-12-21": 3])
    #expect(gregorianDays(["2026-12-21": 3], from: utc) == ["2026-12-21": 3])
}

/// The app with preferences and a folder of its own, as version 0.8.3 leaves them.
@MainActor func appWithHistory(folder: URL = temporaryFolder()) -> AppDelegate {
    let defaults = temporaryDefaults()
    defaults.set("z", forKey: "login")
    defaults.set(["app", "cli/cli"], forKey: "shownRepos")
    defaults.set(["app": ["2026-12-20": 40], "cli/cli": ["2026-12-20": 1]], forKey: "history")
    defaults.set(["app": 100, "cli/cli": 7], forKey: "counts")
    defaults.set(Data(#"{"app":[{"tag":"v1","downloads":100}],"cli/cli":[{"tag":"v2","downloads":7}]}"#.utf8), forKey: "releases")
    defaults.set(Date.now - 600, forKey: "lastRefresh")
    return AppDelegate(defaults: defaults, folder: folder)
}

@MainActor @Test func historySurvivesSigningOutUntickingAndA404() throws {
    let app = appWithHistory(), today = day(.now)
    app.apply(.success(["app": [release(1, "v1", asset(1, "App.dmg", 102))], "cli/cli": [release(2, "v2", asset(2, "gh.pkg", 7))]]))
    #expect(try app.store.days(of: "z/app") == ["2026-12-20": 40, today: 2])
    app.apply(.success(["app": [release(1, "v1", asset(1, "App.dmg", 103))]]))  // cli/cli is a 404
    #expect(try app.store.days(of: "cli/cli") == ["2026-12-20": 1])
    app.disconnect(.signedOut)
    app.apply(.success(["cli/cli": [release(2, "v2", asset(2, "gh.pkg", 9))]]))
    #expect(try app.store.days(of: "z/app") == ["2026-12-20": 40, today: 3])
    app.show("cli/cli", false)
    app.apply(.success([:]))
    #expect(try app.store.days(of: "cli/cli") == ["2026-12-20": 1, today: 2])
    // The version before's own history is left as it was.
    #expect(app.defaults.dictionary(forKey: "history") as? [String: [String: Int]] == ["app": ["2026-12-20": 40], "cli/cli": ["2026-12-20": 1]])
}

@MainActor @Test func theFileOutlivesTheApp() throws {
    let folder = temporaryFolder(), first = appWithHistory(folder: folder)
    first.apply(.success(["app": [release(1, "v1", asset(1, "App.dmg", 105))]]))
    let again = AppDelegate(defaults: first.defaults, folder: folder)
    #expect(try again.store.days(of: "z/app") == ["2026-12-20": 40, day(.now): 5])
}

@MainActor @Test func aFileThatCantBeReadStopsNothingAndLosesNothing() throws {
    let folder = temporaryFolder(), file = folder.appending(path: Store.file)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let broken = Data("not a database, but maybe someone can still save it".utf8)
    try broken.write(to: file)
    let app = appWithHistory(folder: folder)
    app.apply(.success(["app": [release(1, "v1", asset(1, "App.dmg", 104))]]))
    #expect(app.historyFailed)
    #expect(app.counts == ["app": 104])
    #expect(try app.store.days(of: "z/app") == ["2026-12-20": 40, day(.now): 4])
    app.apply(.success(["app": [release(1, "v1", asset(1, "App.dmg", 105))]]))
    #expect(try app.store.days(of: "z/app") == ["2026-12-20": 40, day(.now): 5])
    #expect(try Data(contentsOf: file) == broken)
    try FileManager.default.removeItem(at: file)
    app.apply(.success(["app": [release(1, "v1", asset(1, "App.dmg", 106))]]))
    #expect(!app.historyFailed && app.store.saved)
    #expect(try app.store.days(of: "z/app")["2026-12-20"] == 40)
}

@MainActor @Test func whatAnUnavailableFileMissedIsInTheNextRise() throws {
    let folder = temporaryFolder(), file = folder.appending(path: Store.file), aside = folder.appending(path: "aside")
    let first = appWithHistory(folder: folder)
    first.apply(.success(["app": [release(1, "v1", asset(1, "App.dmg", 102))]]))
    try FileManager.default.moveItem(at: file, to: aside)
    try Data("not a database".utf8).write(to: file)
    let app = AppDelegate(defaults: first.defaults, folder: folder)
    app.apply(.success(["app": [release(1, "v1", asset(1, "App.dmg", 104))]]))
    #expect(app.historyFailed)
    try FileManager.default.removeItem(at: file)
    try FileManager.default.moveItem(at: aside, to: file)
    app.apply(.success(["app": [release(1, "v1", asset(1, "App.dmg", 105))]]))
    #expect(try !app.historyFailed && app.store.days(of: "z/app") == ["2026-12-20": 40, day(.now): 5])
}

@MainActor @Test func aFileOfANewerVersionIsLeftAlone() throws {
    let folder = temporaryFolder()
    _ = try Store(in: folder)
    var db: OpaquePointer?
    sqlite3_open(folder.appending(path: Store.file).path, &db)
    sqlite3_exec(db, "PRAGMA user_version = 99", nil, nil, nil)
    sqlite3_close(db)
    #expect(throws: StoreError.self) { try Store(in: folder) }
}

@MainActor @Test func aRenamedOrMovedRepositoryKeepsItsHistory() throws {
    let store = try Store(in: nil, old: ["z/app": ["2026-12-19": 4], "org/tool": ["2026-12-19": 1]])
    func look(_ count: Int, as name: String, at now: String, previous: [Release]? = []) throws -> Store.Recorded {
        try store.record(
            [.init(project: name, releases: [release(1, "v1", asset(1, "App.dmg", count))], previous: previous)], last: nil, at: date(now), calendar: utc,
            goals: { $0 == name ? [100] : [] })
    }
    #expect(try look(90, as: "z/app", at: "2026-12-20").failed.isEmpty)
    #expect(try look(101, as: "z/app", at: "2026-12-21").reached.count == 2)
    // Under a name that is new, then under one with days of its own.
    let days = ["2026-12-19": 4, "2026-12-21": 11, "2026-12-22": 2]
    #expect(try look(103, as: "org/app", at: "2026-12-22", previous: nil).failed.isEmpty)
    #expect(try store.days(of: "org/app") == days && store.days(of: "z/app") == [:])
    let last = try look(104, as: "org/tool", at: "2026-12-23")
    #expect(last.failed.isEmpty && last.reached.isEmpty)
    #expect(try store.days(of: "org/tool") == days.merging(["2026-12-19": 5, "2026-12-23": 1]) { $1 })
    #expect(try store.recordedDays(of: "org/tool") == ["2026-12-19", "2026-12-20", "2026-12-21", "2026-12-22", "2026-12-23"])
    #expect(try store.progress(of: "org/tool").map { $0.reached.map(\.date) } == [[date("2026-12-21")], [date("2026-12-21")]])
    #expect(try store.tracks(of: "org/tool", calendar: utc)?.tracks.first?.steps.map(\.downloads) == [11, 2, 1])
}

@MainActor @Test func namesThatChangeHandsTakeTheirHistoryAlong() throws {
    let store = try Store(in: nil)
    func look(_ now: String, _ apps: [(name: String, id: Int, count: Int)]) throws {
        let recorded = try store.record(
            apps.map { .init(project: $0.name, releases: [release($0.id, "v1", asset($0.id, "App.dmg", $0.count))], previous: []) }, last: nil, at: date(now), calendar: utc)
        if let error = recorded.failed.values.first { throw error }
    }
    try look("2026-12-20", [("z/a", 1, 10), ("z/b", 2, 20)])
    try look("2026-12-21", [("z/a", 1, 13), ("z/b", 2, 25)])
    try look("2026-12-22", [("z/b", 1, 14), ("z/a", 2, 27)])
    #expect(try store.days(of: "z/b") == ["2026-12-21": 3, "2026-12-22": 1])
    #expect(try store.days(of: "z/a") == ["2026-12-21": 5, "2026-12-22": 2])
    // z/a moves to an organization, and another project starts under its old name.
    try look("2026-12-23", [("z/a", 9, 7), ("org/a", 2, 28)])
    #expect(try store.days(of: "org/a") == ["2026-12-21": 5, "2026-12-22": 2, "2026-12-23": 1])
    #expect(try store.days(of: "z/a") == [:])
    // GitHub still answers to the old name: shown under both, it's recorded once, where it was.
    try look("2026-12-24", [("org/a", 2, 30), ("z/old", 2, 30)])
    #expect(try store.days(of: "org/a")["2026-12-24"] == 2 && store.days(of: "z/old") == [:])
    // The same, but the one that moved is only shown again later.
    try look("2026-12-25", [("z/b", 5, 50)])
    try look("2026-12-26", [("z/b", 5, 51), ("org/b", 1, 20)])
    try look("2026-12-27", [("z/b", 5, 52), ("org/b", 1, 22)])
    #expect(try store.days(of: "org/b") == ["2026-12-21": 3, "2026-12-22": 1, "2026-12-27": 2])
    #expect(try store.days(of: "z/b") == ["2026-12-26": 1, "2026-12-27": 1])
}

/// GitHub's repository ids come with the user's own, not with added ones.
@MainActor @Test(arguments: [false, true]) func aRepositoryUnderAnothersOldNameLeavesThatOneWhole(_ own: Bool) throws {
    let store = try Store(in: nil, old: ["z/app": ["2026-12-19": 800]])
    func look(_ now: String, _ apps: (name: String, id: Int, count: Int)...) throws -> [Milestone] {
        let found = apps.map { app in
            var release = release(app.id, "v1", asset(app.id, "App.dmg", app.count))
            if own { release.repoID = app.id }
            return Store.Found(project: app.name, releases: [release], previous: [])
        }
        let recorded = try store.record(found, last: nil, at: date(now), calendar: utc, goals: { _ in [100, 1000] })
        if let error = recorded.failed.values.first { throw error }
        return recorded.reached
    }
    _ = try look("2026-12-20", ("z/app", 1, 900), ("z/app2", 2, 12))
    _ = try look("2026-12-21", ("z/app", 1, 1005), ("z/app2", 2, 14))
    // app is now app-old, which isn't shown, and app2 is app.
    _ = try look("2026-12-22", ("z/app", 2, 19))
    #expect(try store.progress(of: "z/app")[0].downloads == 19 && store.progress(of: "z/app")[0].reached.isEmpty)
    #expect(try store.days(of: "z/app") == ["2026-12-21": 2, "2026-12-22": 5])
    #expect(try store.recordedDays(of: "z/app") == ["2026-12-20", "2026-12-21", "2026-12-22"])
    #expect(try look("2026-12-23", ("z/app", 2, 101)).map(\.goal) == [100, 100])
    // Still there to export, and back as it was once app-old is shown.
    #expect(try store.days(of: "z/app (1)") == ["2026-12-19": 800, "2026-12-21": 105])
    _ = try look("2026-12-24", ("z/app", 2, 103), ("z/app-old", 1, 1010))
    #expect(try store.recordedDays(of: "z/app (1)").isEmpty)
    #expect(try store.days(of: "z/app-old") == ["2026-12-19": 800, "2026-12-21": 105, "2026-12-24": 5])
    #expect(try store.recordedDays(of: "z/app-old") == ["2026-12-19", "2026-12-20", "2026-12-21", "2026-12-24"])
    #expect(try store.progress(of: "z/app-old")[0].reached.map(\.date) == [nil, date("2026-12-21")])
    #expect(try store.days(of: "z/app") == ["2026-12-21": 2, "2026-12-22": 5, "2026-12-23": 82, "2026-12-24": 2])
}

@MainActor @Test func aNewRepositoryUnderAnOldNameIsAnother() throws {
    let store = try Store(in: nil)
    func look(_ now: String, id: Int, repository: Int?, _ count: Int, as name: String = "z/app") throws {
        var release = release(id, "nightly", asset(id, "App.dmg", count))
        release.repoID = repository
        try store.look([release], of: name, at: now)
    }
    try look("2026-12-20", id: 1, repository: nil, 500)
    try look("2026-12-21", id: 1, repository: 7, 505)
    // Every release deleted and made again, signed in or not: still the same one.
    try look("2026-12-22", id: 2, repository: 7, 3)
    try look("2026-12-22", id: 3, repository: nil, 4)
    #expect(try store.progress(of: "z/app")[0].downloads == 512)
    try look("2026-12-23", id: 4, repository: 8, 6)
    #expect(try store.progress(of: "z/app")[0].downloads == 6 && store.days(of: "z/app") == [:])
    try look("2026-12-24", id: 5, repository: 7, 9, as: "z/app-old")
    #expect(try store.progress(of: "z/app-old")[0].downloads == 521 && store.progress(of: "z/app (1)").isEmpty)
}

/// Replaced on GitHub while signed out, when its releases come without the repository's id.
@MainActor @Test(arguments: [false, true]) func signingInTellsAReplacedRepositoryFromTheOldOne(_ oldShown: Bool) throws {
    let store = try Store(in: nil, old: ["z/app": ["2026-12-19": 800]])
    func look(_ now: String, _ apps: (name: String, id: Int, repository: Int?, count: Int)...) throws -> [Milestone] {
        let found = apps.map { app in
            var release = release(app.id, "v1", asset(app.id, "App.dmg", app.count), asset(app.id + 10, "App.zip", 1))
            release.repoID = app.repository
            return Store.Found(project: app.name, releases: [release], previous: [Release(tag: "v1", downloads: 1)])
        }
        let recorded = try store.record(found, last: date("2026-12-19"), at: date(now), calendar: utc, goals: { _ in [100, 1000] })
        if let error = recorded.failed.values.first { throw error }
        return recorded.reached
    }
    _ = try look("2026-12-20", ("z/app", 1, 1, 4999))
    _ = try look("2026-12-21", ("z/app", 2, nil, 4))
    _ = try look("2026-12-22", ("z/app", 2, nil, 6))
    for (day, count) in [("2026-12-23", 7), ("2026-12-24", 8)] {
        if oldShown { _ = try look(day, ("z/app-old", 1, 1, 4999), ("z/app", 2, 2, count)) } else { _ = try look(day, ("z/app", 2, 2, count)) }
        let app = try #require(try store.progress(of: "z/app").first)
        #expect(app.downloads == count + 1 && app.reached.isEmpty)
    }
    #expect(try store.days(of: "z/app").filter { $0.key > "2026-12-21" } == ["2026-12-22": 2, "2026-12-23": 1, "2026-12-24": 1])
    #expect(try look("2026-12-25", ("z/app", 2, 2, 150)).map(\.goal).contains(100))
    _ = try look("2026-12-26", ("z/app", 2, 2, 150), ("z/app-old", 1, 1, 4999))
    let old = try #require(try store.progress(of: "z/app-old").first)
    #expect(old.downloads == 5000 && old.reached.map(\.goal) == [100, 1000])
    #expect(try store.days(of: "z/app-old")["2026-12-19"] == 800 && store.days(of: "z/app")["2026-12-19"] == nil)
}

@MainActor @Test func aRepositoryRecordedInTwoPartsIsOneAgain() throws {
    let store = try Store(in: nil)
    func old(_ count: Int) -> GitHubRelease { release(1, "v1", asset(1, "App-1.dmg", count)) }
    func new(_ count: Int) -> GitHubRelease { release(2, "v2", asset(2, "App-2.dmg", count)) }
    try store.look([old(10)], of: "z/a", at: "2026-12-19")
    try store.look([old(14)], of: "z/a", at: "2026-12-20")
    // Renamed, and too few releases counted to know the old ones.
    try store.look([new(5)], of: "z/b", at: "2026-12-21")
    try store.look([new(7)], of: "z/b", at: "2026-12-22")
    try store.look([new(8), old(14)], of: "z/b", at: "2026-12-23")
    #expect(try store.recordedDays(of: "z/a").isEmpty && store.days(of: "z/b") == ["2026-12-20": 4, "2026-12-22": 2, "2026-12-23": 1])
}

@MainActor @Test func aRepositorysMilestonesFollowItsNewName() throws {
    let app = appWithHistory()
    app.apply(.success(["app": [release(1, "v1", asset(1, "App.dmg", 102))]]))
    app.setGoals([250], of: "z/app")
    app.setAnnouncesMilestones(false, of: "z/app")
    app.show("app", false)
    app.show("org/app", true)
    app.apply(.success(["org/app": [release(1, "v1", asset(1, "App.dmg", 103))]]))
    #expect(!app.historyFailed && app.goals(of: "org/app") == [250] && !app.announcesMilestones(of: "org/app"))
    #expect(try app.store.days(of: "org/app") == ["2026-12-20": 40, day(.now): 3])
}

@MainActor @Test func aProjectThatCantBeSavedStopsNoOther() throws {
    let store = try Store(in: nil)
    // GitHub never answers so: a file in two releases.
    let broken = Store.Found(project: "z/broken", releases: [release(1, "v1", asset(1, "a.zip", 1)), release(2, "v2", asset(1, "a.zip", 1))], previous: [])
    for (count, day) in [(5, "2026-12-20"), (8, "2026-12-21")] {
        let good = [("z/a", 11), ("z/z", 12)].map { Store.Found(project: $0.0, releases: [release($0.1, "v1", asset($0.1, "a.zip", count))], previous: []) }
        let recorded = try store.record([good[0], broken, good[1]], last: nil, at: date(day), calendar: utc)
        #expect(Array(recorded.failed.keys) == ["z/broken"])
    }
    #expect(try store.days(of: "z/a") == ["2026-12-21": 3] && store.days(of: "z/z") == ["2026-12-21": 3])
    #expect(try store.recordedDays(of: "z/broken").isEmpty)
}

@MainActor @Test func whatCameWhileAReleaseWasntCountedIsNotTodays() throws {
    let store = try Store(in: nil)
    let v2 = release(2, "v2", asset(2, "App.dmg", 40)), goals = { (_: String) in [500, 1000] }
    func look(_ releases: [GitHubRelease], previous: [Release]? = [], at now: Date) throws -> [Milestone] {
        let recorded = try store.record([.init(project: "z/app", releases: releases, previous: previous)], last: nil, at: now, calendar: utc, goals: goals)
        if let error = recorded.failed.values.first { throw error }
        return recorded.reached
    }
    func v1(_ count: Int) -> GitHubRelease { release(1, "v1", asset(1, "App.dmg", count)) }
    let left = date("2026-09-20"), back = date("2026-12-20")
    _ = try look([v2, v1(100)], at: left - 86400)
    _ = try look([v2, v1(103)], at: left)
    for minutes in [10.0, 20] { _ = try look([v2], at: left + minutes * 60) }
    _ = try look([v2], at: back - 600)
    #expect(try look([v2, v1(1003)], at: back).isEmpty)
    #expect(try store.days(of: "z/app") == ["2026-09-20": 3])
    let progress = try store.progress(of: "z/app")
    #expect(progress[0].downloads == 1043 && progress[0].reached.map(\.goal) == [500, 1000] && progress[0].reached.allSatisfy { $0.date == nil })
    var rows: [ExportRow] = []
    try store.exportRows(of: "z/app", calendar: utc) { if $0.newDownloads > 0 { rows.append($0) } }
    #expect(rows.last?.newDownloads == 900 && rows.last?.source == .reconstructed && rows.last?.previousObservedAt == left)
    let track = try #require(try store.tracks(of: "z/app", calendar: utc)?.tracks.first { $0.tag == "v1" })
    #expect(track.steps.isEmpty && track.tracked == back)
    // From here on it counts as before.
    _ = try look([v2, v1(1005)], at: back + 600)
    #expect(try store.days(of: "z/app")["2026-12-20"] == 2)
    // The whole project unticked for a week, then for a moment.
    _ = try look([v2, v1(1100)], previous: nil, at: back + 7 * 86400)
    #expect(try store.days(of: "z/app")["2026-12-27"] == nil)
    _ = try look([v2, v1(1101)], previous: nil, at: back + 7 * 86400 + 600)
    #expect(try store.days(of: "z/app")["2026-12-27"] == 1)
    // A Mac that was off keeps what came meanwhile on the day it is seen, as ever.
    _ = try look([v2, v1(1111)], at: back + 10 * 86400)
    #expect(try store.days(of: "z/app")["2026-12-30"] == 10)
}

@MainActor @Test func whatCouldntBeSavedAfterUpdatingIsCountedOnceItCan() throws {
    let folder = temporaryFolder(), file = folder.appending(path: Store.file)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data("not a database".utf8).write(to: file)
    let first = appWithHistory(folder: folder)
    let new = release(7, "v1", asset(7, "New.dmg", 20))
    first.show("new", true)
    first.apply(.success(["app": [release(1, "v1", asset(1, "App.dmg", 150))], "new": [new]]))
    #expect(first.historyFailed && first.counts == ["app": 150, "new": 20])
    let app = AppDelegate(defaults: first.defaults, folder: folder)
    app.apply(.success(["app": [release(1, "v1", asset(1, "App.dmg", 151))], "new": [new]]))
    #expect(app.historyFailed)
    try FileManager.default.removeItem(at: file)
    app.apply(.success(["app": [release(1, "v1", asset(1, "App.dmg", 152))], "new": [release(7, "v1", asset(7, "New.dmg", 23))]]))
    #expect(try !app.historyFailed && app.store.days(of: "z/app") == ["2026-12-20": 40, day(.now): 52])
    #expect(try app.store.days(of: "z/new") == [day(.now): 3])
    #expect(app.unsaved.isEmpty)
}

@MainActor @Test(arguments: [false, true]) func anEmptyAnswerLosesNothingThatWaits(_ unavailable: Bool) throws {
    let folder = temporaryFolder(), file = folder.appending(path: Store.file)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    if unavailable { try Data("not a database".utf8).write(to: file) }
    let app = appWithHistory(folder: folder)
    if unavailable {
        app.apply(.success(["app": [release(1, "v1", asset(1, "App.dmg", 150))]]))
        #expect(app.historyFailed)
        try FileManager.default.removeItem(at: file)
    }
    app.apply(.success(["app": []]))
    #expect(!app.historyFailed)
    // Published just before the empty answer, after the last one that wasn't.
    let new = GitHubRelease(id: 2, tagName: "v2", draft: false, publishedAt: .now - 300, assets: [.init(id: 2, name: "App.zip", downloadCount: 3, createdAt: .now - 300)])
    app.apply(.success(["app": [new, release(1, "v1", asset(1, "App.dmg", 152))]]))
    #expect(try app.store.days(of: "z/app") == ["2026-12-20": 40, day(.now): 55])
    #expect(app.unsaved.isEmpty)
}

@MainActor @Test(arguments: [false, true]) func theOldDaysStayWithTheAccountTheyWereMadeBy(_ unavailable: Bool) throws {
    let folder = temporaryFolder(), file = folder.appending(path: Store.file)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    if unavailable { try Data("not a database".utf8).write(to: file) }
    let app = appWithHistory(folder: folder)
    app.adopt("a", login: "other")
    app.show("app", true)
    app.apply(.success(["app": [release(3, "v1", asset(3, "App.dmg", 5))]]))
    if unavailable {
        #expect(app.historyFailed)
        try FileManager.default.removeItem(at: file)
        app.adopt("b", login: "third")
        app.apply(.success([:]))
    }
    #expect(app.store.saved)
    #expect(try app.store.days(of: "z/app") == ["2026-12-20": 40] && app.store.days(of: "other/app") == [:])
    #expect(try app.store.days(of: "cli/cli") == ["2026-12-20": 1])
}
