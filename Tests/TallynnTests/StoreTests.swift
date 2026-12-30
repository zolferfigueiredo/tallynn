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
        try record([Found(project: project, releases: releases, previous: previous)], last: last, at: date(now), calendar: utc)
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
