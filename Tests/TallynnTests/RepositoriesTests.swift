import AppKit
import Testing
@testable import Tallynn

private func own(_ names: String..., hidden: Set<String> = []) -> [Repo] {
    names.map { Repo(name: $0, fullName: "z/\($0)", private: hidden.contains($0), fork: false) }
}

private func added(_ path: String) -> Repo { Repo(name: path, fullName: path, private: false, fork: false) }

@Test func matchesTheTypedName() {
    let repos = [added("acme/portal")] + own("transport", "port-cli", "airport", "portside", "port", "harbor")
    func names(_ typed: String, _ followed: Set<String> = []) -> [String] { matches(typed, in: repos, followed: followed).map(\.name) }
    #expect(names("PORT ") == ["port", "port-cli", "portside", "acme/portal", "airport", "transport"])
    #expect(names("port", ["port-cli"]) == ["port", "portside", "acme/portal", "airport", "transport", "port-cli"])
    #expect(names("https://github.com/z/harbor/releases") == ["harbor"])
    #expect(names("acme/") == ["acme/portal"])
    #expect(names(" ").isEmpty && names("zeppelin").isEmpty)
}

@Test func theNextRowTakesTheFocus() {
    #expect(neighbor(of: "a", in: ["a", "b", "c"]) == "b")
    #expect(neighbor(of: "c", in: ["a", "b", "c"]) == "b")
    #expect(neighbor(of: "a", in: ["a"]) == nil)
}

@MainActor private func signedIn(_ app: AppDelegate, _ repos: [Repo]) -> SettingsModel {
    let settings = SettingsModel(app: app)
    settings.shown = app.shownRepos
    settings.step = .signedIn("z")
    settings.loaded(repos)
    return settings
}

@MainActor private func find<V: NSView>(_ kind: V.Type, in window: NSWindow) -> V? {
    func look(_ view: NSView) -> V? { view as? V ?? view.subviews.lazy.compactMap(look).first }
    return window.contentView.flatMap(look)
}

/// What 0.8.3 and the first beta leave, in their own words. Whoever updates follows the same ones, in the menu's order.
@MainActor @Test(arguments: [false, true]) func anUpdateFollowsTheSameRepositories(fromBeta: Bool) throws {
    let app = appWithHistory(), defaults = app.defaults
    let names = ["App10", "app2", "beta", "cli/cli", "Zeta"], releases = Dictionary(uniqueKeysWithValues: names.map { ($0, [Release(tag: "v1", downloads: 5)]) })
    defaults.set(names, forKey: "shownRepos")
    defaults.set(["cli/cli", "sharkdp/bat"], forKey: "addedRepos")
    defaults.set(repoCounts(releases), forKey: "counts")
    defaults.set(try JSONEncoder().encode(releases), forKey: "releases")
    defaults.set(2, forKey: "countRules")
    if fromBeta {
        defaults.set("z", forKey: "historyLogin")
        defaults.set(true, forKey: "checkBetas")
    }
    let before = menuRows(app.releases).map(\.repo)
    app.token = "invented"
    app.signedOut = false
    let settings = signedIn(app, own("App10", "Zeta", "app2", "beta", "other"))
    #expect(settings.followed.map(\.name) == before && Set(before) == Set(names))
    app.apply(.success(Dictionary(uniqueKeysWithValues: names.map { ($0, [release(1, "v1", asset(1, "App.dmg", 5))]) })))
    #expect(defaults.stringArray(forKey: "shownRepos") == names)
    #expect(app.addedRepos == ["cli/cli", "sharkdp/bat"])
    #expect(menuRows(app.releases).map(\.repo) == before)
}

@MainActor @Test func theLockStaysWhileTheListLoads() {
    let app = appWithHistory()
    app.rememberPrivate(own("app", "secret", hidden: ["app", "secret"]))  // any refresh lists them
    #expect(app.privateRepos == ["app"])
    let settings = SettingsModel(app: app)
    settings.shown = app.shownRepos
    settings.step = .signedIn("z")
    #expect(settings.repos == nil && settings.followed.map(\.private) == [true, false])
    settings.loadFailed = true
    #expect(settings.followed.map(\.private) == [true, false])
    app.rememberPrivate(own("app"))
    #expect(settings.followed.map(\.private) == [false, false])
}

/// Followed before there was a list of added ones: it's in shownRepos only.
@MainActor @Test func oneNoLongerFollowedIsFoundAgain() {
    let app = appWithHistory(), settings = signedIn(app, own("app"))
    #expect(app.defaults.object(forKey: "addedRepos") == nil)
    settings.toggle("cli/cli", false)
    #expect(settings.followed.map(\.name) == ["app"])
    settings.loaded(own("app"))
    settings.typed("cli")
    #expect(settings.rows.map(\.name) == ["cli/cli"] && !settings.shown.contains("cli/cli"))
}

@MainActor @Test func theKeyboardFollowsAMatch() throws {
    _ = NSApplication.shared
    let app = appWithHistory(), settings = signedIn(app, own("app", "port-a", "port-b", "airport", "port-c", "port-d", "port-e"))
    app.busy = true  // following asks for a refresh, which has nothing to ask here
    let window = app.makeSettings(.repositories, settings)
    window.layoutIfNeeded()
    RunLoop.main.run(until: .now + 0.3)
    let field = try #require(find(NSSearchField.self, in: window))
    #expect(window.makeFirstResponder(field))
    let editor = try #require(field.currentEditor() as? NSTextView)
    editor.insertText("port", replacementRange: NSRange(location: 0, length: 0))
    #expect(settings.rows.map(\.name) == ["port-a", "port-b", "port-c", "port-d", "port-e"] && settings.found.count == 6)
    editor.doCommand(by: #selector(NSResponder.insertNewline))  // nothing picked yet
    #expect(settings.shown == ["app", "cli/cli"])
    for _ in 0..<2 { editor.doCommand(by: #selector(NSResponder.moveDown)) }
    #expect(settings.highlighted == "port-b")
    editor.doCommand(by: #selector(NSResponder.insertNewline))
    RunLoop.main.run(until: .now + 0.3)
    #expect(app.shownRepos == ["app", "cli/cli", "port-b"])
    // The row stays where it was, and the cursor in the field.
    #expect(settings.rows.map(\.name)[1] == "port-b" && field.currentEditor() === editor && window.firstResponder === editor)
    for _ in 0..<9 { editor.doCommand(by: #selector(NSResponder.moveUp)) }
    #expect(settings.highlighted == nil)
    window.contentViewController = nil
}

/// As VoiceOver reads and presses them.
@MainActor @Test func everyButtonNamesItsRepository() throws {
    // As VoiceOver tells an app, or SwiftUI names nothing.
    NSApplication.shared.perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true, with: "AXEnhancedUserInterface")
    english()
    let app = appWithHistory(), settings = signedIn(app, own("app", "port-a", "port-b"))
    app.busy = true
    settings.typed("port")
    let window = app.makeSettings(.repositories, settings)
    window.layoutIfNeeded()
    let page = try #require((window.contentViewController as? NSTabViewController)?.tabViewItems[SettingsTab.repositories.rawValue].viewController?.view)
    func buttons() -> [String: AnyObject] {
        RunLoop.main.run(until: .now + 0.3)
        func below(_ element: AnyObject, _ depth: Int) -> [AnyObject] {
            [element] + (depth > 12 ? [] : (element.accessibilityChildren?() ?? []).flatMap { below($0 as AnyObject, depth + 1) })
        }
        let named = below(page, 0).compactMap { element in element.accessibilityLabel?().map { ($0, element) } }
        return Dictionary(named.filter { $0.0.contains("ollow") && $0.0.contains(", ") }) { first, _ in first }
    }
    #expect(buttons().keys.sorted() == ["Follow, port-a", "Follow, port-b", "Stop following, app", "Stop following, cli/cli"])
    #expect(buttons()["Follow, port-b"]?.accessibilityPerformPress?() == true)
    #expect(buttons()["Stop following, app"]?.accessibilityPerformPress?() == true)
    #expect(buttons().keys.sorted() == ["Follow, port-a", "Stop following, cli/cli", "Stop following, port-b"])
    #expect(app.shownRepos == ["cli/cli", "port-b"])
    window.contentViewController = nil
}
