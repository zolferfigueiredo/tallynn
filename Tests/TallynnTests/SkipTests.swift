import Foundation
import Testing
@testable import Tallynn

/// v1 and v2 of z/app with these downloads, each release with a file of its own name.
private func both(_ v1: Int, _ v2: Int) -> [GitHubRelease] {
    [release(2, "v2", published: "2026-12-10", asset(2, "New.dmg", v2)), release(1, "v1", asset(1, "Old.dmg", v1))]
}

@MainActor @Test func aSkippedVersionIsInNoNumberUntilItCountsAgain() throws {
    let store = try Store(in: nil)
    try store.look(both(100, 10), at: "2026-12-20")
    try store.look(both(104, 11), at: "2026-12-21")
    try store.skip("v1", of: "Z/App", true)  // GitHub's names ignore case
    try store.look(both(109, 13), at: "2026-12-22")

    func exported(_ store: Store) throws -> [String] {
        var rows: [String] = []
        try store.exportRows(of: "z/app", calendar: utc) { rows.append("\($0.day) \($0.release ?? "-") \($0.newDownloads)") }
        return rows
    }
    #expect(try store.skipped() == ["z/app": ["v1"]])
    #expect(try store.days(of: "z/app") == ["2026-12-21": 1, "2026-12-22": 2])
    #expect(try store.series(of: "z/app") == ["New.dmg"])
    #expect(try store.tracks(of: "z/app", calendar: utc)?.tracks.map(\.tag) == ["v2"])
    #expect(try store.files(of: "z/app").keys.sorted() == ["v2"])
    #expect(try store.progress(of: "z/app").map(\.downloads) == [13, 13])  // the project's and its one file's
    #expect(try exported(store).allSatisfy { !$0.contains("v1") })
    #expect(try exported(store.copy()) == exported(store))  // an export reads a copy
    #expect(try store.versions(of: "z/app") == [.init(tag: "v2", downloads: 13, skipped: false), .init(tag: "v1", downloads: 109, skipped: true)])

    try store.skip("v1", of: "z/app", false)
    #expect(try store.days(of: "z/app") == ["2026-12-21": 5, "2026-12-22": 7])  // also what came while it was skipped
    #expect(try store.tracks(of: "z/app", calendar: utc)?.tracks.last?.steps.map(\.downloads) == [4, 5])
    #expect(try store.progress(of: "z/app").first?.downloads == 122)
    #expect(try exported(store).contains("2026-12-22 v1 5"))
}

@MainActor @Test func aSkippedVersionReachesNoMilestone() throws {
    let store = try Store(in: nil)
    func look(_ v1: Int, _ v2: Int, _ day: String) throws -> [Int] {
        try store.record([.init(project: "z/app", releases: both(v1, v2), previous: [])], last: nil, at: date(day), calendar: utc, goals: { _ in [100, 200] })
            .reached.filter { $0.file == nil }.map(\.goal)
    }
    #expect(try look(10, 80, "2026-12-20") == [])
    try store.skip("v1", of: "z/app", true)
    #expect(try look(90, 85, "2026-12-21") == [])  // 175 with it
    #expect(try look(150, 101, "2026-12-22") == [100])
    // Counted again, 251 in all: passed without news.
    try store.skip("v1", of: "z/app", false)
    try store.notePassed([100, 200], of: "z/app")
    #expect(try look(151, 102, "2026-12-23") == [])
    #expect(try store.progress(of: "z/app").first?.reached.map(\.goal) == [100, 200])
}

@MainActor @Test func aSkippedVersionStaysSkipped() throws {
    let folder = temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    var store = try Store(in: folder)
    try store.look(both(100, 10), at: "2026-12-20")
    try store.skip("v1", of: "z/app", true)
    store = try Store(in: folder)  // a relaunch
    #expect(try store.skipped() == ["z/app": ["v1"]])
    // Deleted and made again, so with a new id.
    try store.look([both(0, 11)[0], release(3, "v1", asset(3, "Old.dmg", 7, created: "2026-12-21"))], at: "2026-12-21")
    #expect(try store.days(of: "z/app") == ["2026-12-21": 1])
    // The repository goes on under another name.
    try store.look([both(0, 12)[0], release(3, "v1", asset(3, "Old.dmg", 9))], of: "z/other", at: "2026-12-22")
    #expect(try store.skipped() == ["z/other": ["v1"]])
}

@MainActor @Test func theMenuAndTheTotalLeaveSkippedVersionsOut() throws {
    let app = appWithHistory()
    app.defaults.set(["app"], forKey: "shownRepos")
    let model = SettingsModel(app: app)
    app.apply(.success(["app": both(100, 10)]))
    #expect(total(app.shownReleases ?? [:]) == 100)
    model.skip("v1", of: "app", true)
    #expect(app.shownReleases?["app"]?.map(\.tag) == ["v2"] && total(app.shownReleases ?? [:]) == 10)
    app.apply(.success(["app": both(105, 12)]))
    #expect(app.shownReleases?["app"]?.map(\.downloads) == [12])
    #expect(app.releases["app"]?.map(\.downloads) == [12, 105])  // the next refresh compares with it once it counts again
    model.skip("v2", of: "app", true)
    #expect(app.shownReleases?["app"] == [] && model.versions(of: "app").allSatisfy(\.skipped))
    model.skip("v1", of: "app", false)
    #expect(app.shownReleases?["app"]?.map(\.downloads) == [105])
}
