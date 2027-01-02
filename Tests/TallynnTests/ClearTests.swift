import AppKit
import Testing
@testable import Tallynn

/// v1 and v2 of a project with these downloads.
private func both(_ v1: Int, _ v2: Int) -> [GitHubRelease] {
    [release(2, "v2", published: "2026-12-10", asset(2, "New.dmg", v2)), release(1, "v1", asset(1, "Old.dmg", v1))]
}

@MainActor @Test func clearedDaysAreGoneForGood() throws {
    let store = try Store(in: nil, old: ["z/app": ["2026-12-18": 40, "2026-12-21": 2], "z/other": ["2026-12-21": 9]])
    for (index, day) in ["2026-12-20", "2026-12-21", "2026-12-22", "2026-12-23"].enumerated() {
        try store.look(both(100 + 10 * index, 10 + index), at: day)
    }
    try store.notePassed([100], of: "z/app")
    try store.skip("v1", of: "z/app", true)
    let before = try store.progress(of: "z/app").map(\.downloads)

    // Both ends included, and a skipped version's downloads with them.
    #expect(try store.recorded(of: "z/app", from: "2026-12-21", to: "2026-12-22") == (24, 2))
    try store.clear("Z/App", from: date("2026-12-21"), to: date("2026-12-22"), at: date("2026-12-23"), calendar: utc)
    #expect(try store.recorded(of: "z/app", from: "2026-12-21", to: "2026-12-22") == (0, 0))
    #expect(try store.recordedDays(of: "z/app") == ["2026-12-18", "2026-12-20", "2026-12-23"])  // not recorded, rather than 0
    #expect(try store.days(of: "z/other") == ["2026-12-21": 9])
    #expect(try store.progress(of: "z/app").map(\.downloads) == before)
    #expect(try store.skipped() == ["z/app": ["v1"]])

    // GitHub's counts go on from where they were.
    try store.skip("v1", of: "z/app", false)
    try store.look(both(140, 14), at: "2026-12-24")
    #expect(try store.days(of: "z/app") == ["2026-12-18": 40, "2026-12-23": 11, "2026-12-24": 11])
    #expect(try store.progress(of: "z/app").first?.reached.map(\.goal) == [100])
}

@MainActor @Test func aForecastStartsOverAfterTheClearedDays() throws {
    let store = try Store(in: nil)
    for (index, day) in ["2026-12-20", "2026-12-21", "2026-12-22"].enumerated() { try store.look(both(100, 10 + index), at: day) }
    func v2() throws -> Track? { try store.tracks(of: "z/app", calendar: utc)?.tracks.first }
    try store.clear("z/app", from: date("2026-12-21"), to: date("2026-12-21"), at: date("2026-12-22"), calendar: utc)
    #expect(try v2()?.tracked == utc.startOfDay(for: date("2026-12-22")))
    #expect(try v2()?.steps.map(\.downloads) == [1])
    // Up to a day still to come, it starts over now, not then.
    try store.clear("z/app", from: date("2026-12-22"), to: date("2027-02-01"), at: date("2026-12-22"), calendar: utc)
    #expect(try v2()?.tracked == date("2026-12-22"))
    #expect(try v2()?.steps.isEmpty == true)
    try store.look(both(100, 15), at: "2026-12-23")
    #expect(try v2()?.steps.map(\.downloads) == [3])
}

@MainActor @Test func clearingAsksForDaysWithSomethingRecorded() throws {
    let app = appWithHistory()  // 40 downloads of z/app on 20 December
    let options = try #require(ClearOptions(app: app))
    #expect(options.projects.map(\.shown) == ["app", "cli/cli"] && options.project == "z/app")
    #expect(!options.ready)  // today, without a refresh
    options.from = date("2026-12-20")
    #expect(options.ready)
    options.to = date("2026-12-19")
    #expect(!options.ready)
}

@MainActor @Test func theRepositoriesTabListsOnlyTheVersionsCounted() throws {
    let app = appWithHistory()
    app.defaults.set(["app"], forKey: "shownRepos")
    app.defaults.set(1, forKey: "releaseLimit")
    let model = SettingsModel(app: app)
    app.apply(.success(["app": both(100, 10)]))
    #expect(model.versions(of: "app").map(\.tag) == ["v2", "v1"])
    app.apply(.success(["app": [both(0, 11)[0]]]))  // one counted instead of two
    #expect(model.versions(of: "app").map(\.tag) == ["v2"])
    app.clearCounts()  // as another number picked in General does, until the refresh it starts
    #expect(model.versions(of: "app").map(\.tag) == ["v2"])
}

@MainActor @Test func clearAndExportDontBlockTheApp() {
    NSApplication.shared.setActivationPolicy(.prohibited)
    let model = SettingsModel(app: appWithHistory())
    // Never shown, so neither is its sheet: one that closes stops the main run loop, and the whole test run ends there, as passed.
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 300), styleMask: [.titled], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    model.window = window
    for ask in [model.clearHistory, model.exportHistory] {
        let whileBlocked = Timer(timeInterval: 0.5, repeats: false) { _ in MainActor.assumeIsolated { NSApp.abortModal() } }
        RunLoop.main.add(whileBlocked, forMode: .modalPanel)
        ask()
        #expect(whileBlocked.isValid)
        whileBlocked.invalidate()
    }
}
