import AppKit
import Foundation
import Testing
@testable import Tallynn

@Test func versionsCompareByNumber() {
    #expect(isNewer("0.10.0", than: "0.9.0"))
    #expect(isNewer("0.2.1", than: "0.2.0"))
    #expect(!isNewer("0.2.0", than: "0.2.0"))
    #expect(!isNewer("0.1.9", than: "0.2.0"))
    #expect(isNewer("0.7.0", than: "0.7.0-widgets-beta.1"))  // the release after its betas
    #expect(!isNewer("0.7.0-widgets-beta.1", than: "0.7.0"))
    #expect(isNewer("0.7.0-widgets-beta.2", than: "0.7.0-widgets-beta.1"))
    #expect(isNewer("0.7.0-widgets-beta.10", than: "0.7.0-widgets-beta.2"))
    #expect(isNewer("0.9.1-beta.1", than: "0.9.0-history-beta.1"))
    #expect(!isNewer("0.6.4", than: "0.7.0-widgets-beta.1"))  // a fix on main isn't offered to the beta
}

@Test func betaFindsTheNewestRelease() {
    let list = #"[{"tag_name": "v0.6.5"}, {"tag_name": "v0.7.0-widgets-beta.10"}, {"tag_name": "v0.7.0-widgets-beta.9"}]"#
    #expect(newestVersion(inReleases: Data(list.utf8)) == "0.7.0-widgets-beta.10")
    #expect(newestVersion(inReleases: Data(#"[{"tag_name": "v0.7.0-widgets-beta.3"}, {"tag_name": "v0.7.0"}]"#.utf8)) == "0.7.0")
    #expect(newestVersion(inReleases: Data(#"{"message": "API rate limit exceeded"}"#.utf8)) == nil)
    #expect(isBeta("0.7.0-widgets-beta.1") && !isBeta("0.7.0"))
}

/// What `version` is offered when GitHub has these two.
@MainActor private func offer(to version: String, _ app: AppDelegate, final: String, beta: String) async -> String? {
    let found = await latestRelease(betas: app.defaults.bool(forKey: "checkBetas")) { url in
        Data((url.path.hasSuffix("/releases") ? #"[{"tag_name": "v\#(beta)"}, {"tag_name": "v\#(final)"}]"# : #"{"version": "\#(final)"}"#).utf8)
    }
    return found.flatMap { isNewer($0.version, than: version) ? $0.version : nil }
}

@MainActor private func betaSwitch(_ app: AppDelegate) -> NSSwitch? {
    _ = NSApplication.shared  // the page shows the app's icon
    func find(_ view: NSView) -> NSSwitch? { view as? NSSwitch ?? view.subviews.lazy.compactMap(find).first }
    return find(app.aboutPage())
}

@MainActor @Test func theBetaSwitchStaysAfterTheFinalVersion() async {
    let app = AppDelegate(defaults: temporaryDefaults(), folder: temporaryFolder())
    rememberBeta("0.9.0-history-beta.1", in: app.defaults)
    #expect(betaSwitch(app)?.state == .on)
    #expect(await offer(to: "0.9.0-history-beta.1", app, final: "0.9.0", beta: "0.9.0-history-beta.2") == "0.9.0")
    // The final version keeps it on, and is offered the next beta.
    rememberBeta("0.9.0", in: app.defaults)
    #expect(betaSwitch(app)?.state == .on)
    #expect(await offer(to: "0.9.0", app, final: "0.9.0", beta: "1.0.0-badges-beta.1") == "1.0.0-badges-beta.1")
    // Turned off, it stays off and in sight, in final versions and betas.
    let off = betaSwitch(app)
    off?.state = .off
    off.map(app.betasToggled)
    for version in ["0.9.0", "0.9.0-history-beta.1"] {
        rememberBeta(version, in: app.defaults)
        #expect(betaSwitch(app)?.state == .off)
        #expect(await offer(to: version, app, final: "0.9.1", beta: "1.0.0-badges-beta.1") == "0.9.1")
    }
}

@MainActor @Test func whoeverNeverRanABetaIsNeverOfferedOne() async {
    let app = AppDelegate(defaults: temporaryDefaults(), folder: temporaryFolder())
    rememberBeta("0.8.3", in: app.defaults)
    #expect(betaSwitch(app) == nil)
    #expect(await offer(to: "0.8.3", app, final: "0.8.3", beta: "0.9.0-history-beta.1") == nil)
    #expect(await offer(to: "0.8.3", app, final: "0.9.0", beta: "1.0.0-badges-beta.1") == "0.9.0")
}

@Test func checkIsDueAfterItsInterval() {
    let now = Date(timeIntervalSince1970: 1_000_000)
    #expect(updateCheckIsDue(last: nil, every: 604800, now: now))
    #expect(updateCheckIsDue(last: now.addingTimeInterval(-8 * 86400), every: 604800, now: now))
    #expect(!updateCheckIsDue(last: now.addingTimeInterval(-86400), every: 604800, now: now))
    #expect(!updateCheckIsDue(last: nil, every: 0, now: now))  // Never
}

@Test func latestVersionAndItsDMG() {
    #expect(latestVersion(from: Data(#"{"version": "0.6.0"}"#.utf8)) == "0.6.0")
    #expect(latestVersion(from: Data("not json".utf8)) == nil)
    #expect(dmgURL("0.6.0") == URL(string: "https://github.com/zolferfigueiredo/tallynn/releases/download/v0.6.0/Tallynn-0.6.0.dmg"))
}

@Test func releaseNotesOfTheVersionsAfterThisOne() {
    let json = Data(
        #"""
        {"version": "0.8.0", "notes": [
          {"version": "0.8.0", "date": "2027-01-10", "en": ["Eight"], "fr": ["Huit"]},
          {"version": "0.7.1", "en": ["Seven one"]},
          {"version": "0.7.0", "date": "2026-12-21", "en": ["Seven"], "fr": ["Sept"]}]}
        """#.utf8)
    #expect(
        releaseNotes(in: json, after: "0.7.0", upTo: "0.8.0", language: "fr") == [
            ReleaseNote(version: "0.8.0", date: "2027-01-10", lines: ["Huit"]),
            ReleaseNote(version: "0.7.1", date: nil, lines: ["Seven one"]),  // English when the language is missing
        ])
    #expect(releaseNotes(in: json, after: "0.6.3", upTo: "0.7.1", language: "en").map(\.version) == ["0.7.1", "0.7.0"])
    // A release from before the notes, or none fetched.
    #expect(releaseNotes(in: Data(#"{"version": "0.8.0"}"#.utf8), after: "0.7.0", upTo: "0.8.0", language: "en").isEmpty)
    #expect(releaseNotes(in: nil, after: "0.7.0", upTo: "0.8.0", language: "en").isEmpty)
}

@MainActor @Test func menuImagesShowOnMacOS27() {
    guard #available(macOS 27, *) else { return }
    let icon = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    icon.image = NSImage(size: NSSize(width: 16, height: 16))
    let parent = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    parent.submenu = NSMenu()
    parent.submenu?.addItem(icon)
    let menu = NSMenu()
    menu.addItem(parent)
    showImages(menu)
    #expect(icon.value(forKey: "preferredImageVisibility") as? Int == 1)
    #expect(parent.value(forKey: "preferredImageVisibility") as? Int == 0)  // no image, left to AppKit
}

@Test func hourlyIsForBetasUntilItIsPicked() {
    let defaults = UserDefaults(suiteName: "hourly-test")!
    defer { defaults.removePersistentDomain(forName: "hourly-test") }
    #expect(offersHourly("1.0.0-beta.1", defaults) && !offersHourly("1.0.0", defaults))
    setUpdateEvery(3600, in: defaults)
    #expect(defaults.integer(forKey: "updateEvery") == 3600 && offersHourly("1.0.0", defaults))
    setUpdateEvery(86400, in: defaults)
    #expect(defaults.integer(forKey: "updateEvery") == 86400 && offersHourly("1.0.0", defaults))
}
