import AppKit
import SwiftUI
import Testing
@testable import Tallynn

/// Pictures of the real views with invented projects, to look at before a release:
/// `TALLYNN_PREVIEW=.cache/preview swift test --filter pictures`. Nothing is shown on screen.
private let folder = ProcessInfo.processInfo.environment["TALLYNN_PREVIEW"].map { URL(fileURLWithPath: $0) }

private func wanted(_ name: String) -> Bool {
    ProcessInfo.processInfo.environment["TALLYNN_ONLY"]?.split(separator: ",").contains { name.contains($0) } != false
}

/// The same numbers on every run.
struct Dice: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return state ^ (state >> 31)
    }
    /// How many of `mean` expected events happen.
    mutating func poisson(_ mean: Double) -> Int {
        var count = 0, product = Double.random(in: 0..<1, using: &self)
        let limit = exp(-mean)
        while product > limit { count += 1; product *= Double.random(in: 0..<1, using: &self) }
        return count
    }
}

/// An app with four invented projects and two years of history, in memory.
@MainActor private func sampleApp() throws -> AppDelegate {
    let defaults = temporaryDefaults()
    defaults.set("you", forKey: "login")
    defaults.set(["harbor", "lantern", "acme/compass", "acme/anchor"], forKey: "shownRepos")
    let app = AppDelegate(defaults: defaults, folder: temporaryFolder())
    app.store = try Store(in: temporaryFolder(), old: ["you/lantern": ["2024-03-02": 3]])
    var dice = Dice(state: 7)
    let now = Date.now, day = 86400.0

    struct File { let id: Int, name: String, daily: Double; var count = 0 }
    struct Version { let id: Int, tag: String, project: String, born: Date, ticked: Date; var files: [File] }
    var versions: [Version] = []
    func add(_ project: String, _ tag: String, _ age: Double, _ files: [(String, Double)], ticked: Double = .infinity) {
        let id = versions.count + 1
        versions.append(
            Version(
                id: id, tag: "v" + tag, project: project, born: now - age * day, ticked: ticked.isFinite ? now - ticked * day : .distantPast,
                files: files.enumerated().map { File(id: id * 100 + $0.offset, name: $0.element.0.replacingOccurrences(of: "#", with: tag), daily: $0.element.1) }))
    }
    let harbor = [
        ("Harbor-#.dmg", 9.0), ("Harbor-#-x64-setup.exe", 7), ("Harbor-#-x64.zip", 3), ("Harbor-#-amd64.deb", 2), ("Harbor-#-x86_64.AppImage", 2),
        ("Harbor-#-x86_64.rpm", 0.8), ("Harbor-#-arm64-linux.tar.gz", 0.5),
    ]
    add("harbor", "1.0.0", 700, harbor.map { ($0.0, $0.1 * 0.05) })
    add("harbor", "1.1.0", 300, harbor.map { ($0.0, $0.1 * 0.1) })
    add("harbor", "1.2.0", 20, harbor)
    add("harbor", "1.3.0", 3, harbor.map { ($0.0, $0.1 * 2.4) })
    add("lantern", "2.0.0", 400, [("Lantern-#.dmg", 0)])
    add("lantern", "2.1.0", 40, [("Lantern-#.dmg", 12)])
    add("lantern", "2.2.0", 9, [("Lantern-#.dmg", 8)])
    add("acme/compass", "0.9.0", 0.3, [("compass-#-macos.zip", 30)])

    add("acme/anchor", "4.0.0", 90, [("anchor-#.pkg", 3)], ticked: 0.2)

    var looks = (0..<760).reversed().map { now - Double($0 + 2) * day }.filter { !(20...33).contains((now - $0.timeIntervalSince1970).timeIntervalSince1970 / day) }
    looks += (0..<48).reversed().map { now - Double($0) * 3600 }
    looks = Array(looks.sorted().filter { !(3.4...4.4).contains(now.timeIntervalSince($0) / day) })
    var last: Date?
    for look in looks {
        for v in versions.indices where versions[v].born < look {
            let age = look.timeIntervalSince(versions[v].born) / day
            let span = min(look.timeIntervalSince(last ?? look), look.timeIntervalSince(versions[v].born)) / day
            for f in versions[v].files.indices { versions[v].files[f].count += dice.poisson(versions[v].files[f].daily * span * (0.4 + exp(-age / 6))) }
        }
        let found = Dictionary(grouping: versions.filter { max($0.born, $0.ticked) < look }, by: \.project).map { project, versions in
            Store.Found(
                project: app.fullName(project),
                releases: versions.sorted { $0.born > $1.born }.map { version in
                    GitHubRelease(
                        id: version.id, tagName: version.tag, draft: false, publishedAt: version.born,
                        assets: version.files.map { .init(id: $0.id, name: $0.name, downloadCount: $0.count, createdAt: version.born) })
                }, previous: [])
        }
        try app.store.record(found, last: last, at: look, goals: app.goals)
        last = look
    }
    let releases = Dictionary(grouping: versions, by: \.project).mapValues { versions in
        versions.sorted { $0.born > $1.born }.map { Release(tag: $0.tag, downloads: $0.files.reduce(0) { $0 + $1.count }, published: $0.born) }
    }
    defaults.set(repoCounts(releases), forKey: "counts")
    defaults.set(try JSONEncoder().encode(releases), forKey: "releases")
    defaults.set(now, forKey: "lastRefresh")
    return app
}

@MainActor private func draw(_ view: NSView, _ name: String, dark: Bool) throws {
    let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    window.contentView = view
    window.layoutIfNeeded()
    RunLoop.main.run(until: .now + 0.4)  // SwiftUI lays charts out a moment later
    let size = view.fittingSize == .zero ? view.frame.size : view.fittingSize
    window.setContentSize(size)
    window.layoutIfNeeded()
    RunLoop.main.run(until: .now + 0.2)
    try save(view, name, dark: dark)
}

@MainActor private func save(_ view: NSView, _ name: String, dark: Bool) throws {
    let size = view.bounds.size
    let image = try #require(
        NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    image.size = size
    view.effectiveAppearance.performAsCurrentDrawingAppearance { view.cacheDisplay(in: view.bounds, to: image) }
    try #require(folder).createDirectory()
    try #require(image.representation(using: .png, properties: [:])).write(to: #require(folder).appending(path: "\(name)-\(dark ? "dark" : "light").png"))
}

/// The menu with one project's submenu beside it. Its rows are the app's own; macOS draws the panel and the plain
/// items, which can't be done off the screen, so those are only sketched here.
@MainActor private func menuSheet(_ app: AppDelegate) throws -> NSView {
    let menu = NSMenu()
    app.menuNeedsUpdate(menu)
    let sub = try #require(menu.items.first { $0.title == "harbor" }?.submenu)
    app.menuNeedsUpdate(sub)
    let sheet = NSView()
    var x: CGFloat = 16, height: CGFloat = 0
    for menu in [menu, sub] {
        let width = max(220, menu.items.compactMap { $0.view?.frame.width }.max() ?? 0)
        let rows = menu.items.map { item -> (NSView, CGFloat) in
            if let view = item.view { return (view, view.frame.height) }
            if item.isSeparatorItem {
                let line = NSBox()
                line.boxType = .separator
                return (line, 11)
            }
            let label = NSTextField(labelWithString: "\(item.state == .on ? "✓ " : "    ")\(item.title)\(item.submenu == nil ? "" : "  ›")")
            label.font = .menuFont(ofSize: 0)
            label.textColor = item.isEnabled ? .labelColor : .disabledControlTextColor
            return (label, 22)
        }
        let box = NSBox(frame: NSRect(x: x, y: 0, width: width, height: rows.reduce(12) { $0 + $1.1 }))
        box.boxType = .custom
        box.cornerRadius = 10
        box.contentViewMargins = .zero
        box.borderColor = .separatorColor
        box.fillColor = .windowBackgroundColor
        var y = box.frame.height - 6
        for (row, height) in rows {
            y -= height
            let place = NSView(frame: NSRect(x: 0, y: y, width: width, height: height))  // a menu item puts its view back at 0
            row.frame = NSRect(x: row is NSBox ? 14 : 0, y: row is NSBox ? 5 : 0, width: row is NSBox ? width - 28 : width, height: row is NSBox ? 1 : height)
            place.addSubview(row)
            box.addSubview(place)
        }
        sheet.addSubview(box)
        x += width + 12
        height = max(height, box.frame.height)
    }
    sheet.frame = NSRect(x: 0, y: 0, width: x + 4, height: height + 32)
    for box in sheet.subviews { box.frame.origin.y = sheet.frame.height - 16 - box.frame.height }
    let back = NSBox(frame: sheet.bounds)
    back.boxType = .custom
    back.borderWidth = 0
    back.fillColor = .underPageBackgroundColor
    sheet.addSubview(back, positioned: .below, relativeTo: nil)
    return sheet
}

extension URL {
    fileprivate func createDirectory() throws { try FileManager.default.createDirectory(at: self, withIntermediateDirectories: true) }
}

@MainActor private func render(_ view: some View, _ name: String) throws {
    for dark in [false, true] {
        try draw(NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)).environment(\.controlActiveState, .key)), name, dark: dark)
    }
}

@MainActor @Test(.enabled(if: folder != nil)) func pictures() throws {
    NSApplication.shared.setActivationPolicy(.prohibited)
    let language = ProcessInfo.processInfo.environment["TALLYNN_LANGUAGE"] ?? "en"
    // The argument domain is never written to disk.
    UserDefaults.standard.setVolatileDomain(["language": language], forName: UserDefaults.argumentDomain)
    let app = try sampleApp()
    let settings = SettingsModel(app: app)
    settings.notifications = true
    func picture(_ view: some View, _ name: String) throws {
        if wanted(name) { try render(view, name) }
    }
    let prefix = language == "en" ? "" : "\(language)-"
    settings.loadTotal()
    settings.step = .signedIn("you")
    settings.shown = app.shownRepos
    settings.repos = app.shownRepos.sorted().map { Repo(name: $0, fullName: $0, private: $0 == "lantern", fork: false) }
    if wanted("settings") {
        for tab in SettingsTab.allCases {
            let window = app.makeSettings(tab, settings)
            window.layoutIfNeeded()
            RunLoop.main.run(until: .now + 0.4)
            let toolbar = try #require(window.toolbar)
            print("TOOLBAR", language, tab, toolbar.items.count, toolbar.visibleItems?.count ?? -1, window.frame.size)
            for dark in [false, true] {
                NSApplication.shared.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                window.layoutIfNeeded()
                RunLoop.main.run(until: .now + 0.2)
                try save(#require(window.contentView?.superview), "\(prefix)settings-\(tab)", dark: dark)
            }
            window.contentViewController = nil
            NSApplication.shared.appearance = nil
        }
    }
    for separate in [false, true] {
        settings.separateFiles = separate
        app.defaults.set(separate, forKey: "separateFiles")
        let mode = separate ? "separate" : "mix"
        if wanted("menu") {
            for dark in [false, true] { try draw(menuSheet(app), "\(prefix)menu-\(mode)", dark: dark) }
        }
        for (period, back, name) in [(Period.week, 0, "week-this"), (.week, 1, "week-last"), (.month, 0, "30-days"), (.weeks, 0, "weeks-first"), (.year, 0, "12-months-first")] {
            try picture(HistoryView(settings: settings, period: period, back: back), "\(prefix)history-\(name)-\(mode)")
        }
        if !separate {
            let counts = app.defaults.object(forKey: "counts")
            app.defaults.set(["harbor": 1], forKey: "counts")  // short enough to show the button below
            for exporting in [false, true] {
                settings.exporting = exporting
                try picture(HistoryView(settings: settings), "\(prefix)export-button-\(exporting ? "working" : "idle")")
            }
            settings.exporting = false
            app.defaults.set(counts, forKey: "counts")
        }
        settings.picked = "harbor"
        app.setGoals(AppDelegate.usualGoals + [250], of: "you/harbor")
        if !separate {
            for (project, name) in [("harbor", "clear-leader"), ("lantern", "close"), ("acme/compass", "early"), ("acme/anchor", "not-enough")] {
                settings.picked = project
                try picture(ForecastView(settings: settings), "\(prefix)forecast-\(name)")
            }
            let store = app.store
            app.store = try Store(in: nil)
            let quiet = Store.Found(project: "acme/anchor", releases: [release(1, "v4.0.0", asset(1, "anchor-4.0.0.pkg", 12))], previous: [])
            for hour in (0..<60).reversed() { try app.store.record([quiet], last: nil, at: .now - Double(hour) * 3600) }
            settings.picked = "acme/anchor"
            try picture(ForecastView(settings: settings), "\(prefix)forecast-quiet")
            app.skip("v4.0.0", of: "acme/anchor", true)
            try picture(ForecastView(settings: settings), "\(prefix)forecast-skipped")
            app.store = store
            settings.picked = "harbor"
        }
        if !separate { try picture(ExportOptionsView(options: ExportOptions(app: app)).frame(width: 440), "\(prefix)export-options") }
        try picture(MilestonesView(settings: settings), "\(prefix)milestones-\(mode)")
        let recorded = try app.store.recordedDays(of: "you/harbor").union(app.store.recordedDays(of: "you/lantern"))
        for (period, name) in [(Period.week, "week-first-ever"), (.weeks, "weeks-last"), (.year, "12-months-last")] {
            let back = try #require(period.pages(recorded: recorded, until: .now).last)
            try picture(HistoryView(settings: settings, period: period, back: back), "\(prefix)history-\(name)-\(mode)")
        }
    }
}

@MainActor @Test(.enabled(if: folder != nil)) func repositoryPictures() throws {
    NSApplication.shared.setActivationPolicy(.prohibited)
    let own =
        "airport-map almanac atlas beacon boathouse breakwater buoy chart-tools cove dockyard driftwood estuary export-kit ferry foghorn gangway harbor harvest import-kit jetty keel lagoon lantern lighthouse logbook marina mooring narwhal oarlock passport pier port-cli portal portside quay reef report-tool rudder sextant skiff support-bot tide-tables transport trawler wharf"
        .split(separator: " ").map(String.init)
    let hidden: Set<String> = ["harvest", "portal", "passport", "lantern", "reef"]
    let extra = ["beacon", "chart-tools", "dockyard", "ferry", "foghorn", "jetty", "keel", "lighthouse", "logbook", "marina", "pier", "quay", "reef", "sextant", "skiff", "wharf"]
    func shoot(
        _ name: String, _ tab: SettingsTab = .repositories, _ followed: [String] = ["harbor", "lantern", "acme/anchor", "acme/compass"], typed: String = "",
        signedOut: Bool = false, end: Bool = false, language: String = "en", _ change: (SettingsModel) -> Void = { _ in }
    ) throws {
        guard wanted(name) else { return }
        UserDefaults.standard.setVolatileDomain(["language": language], forName: UserDefaults.argumentDomain)
        let defaults = temporaryDefaults()
        defaults.set("you", forKey: "login")
        defaults.set(followed, forKey: "shownRepos")
        defaults.set(true, forKey: "totalInMenuBar")
        defaults.register(defaults: ["interval": 10, "releaseLimit": 50, "notifications": true])
        let app = AppDelegate(defaults: defaults, folder: temporaryFolder())
        app.store = try Store(in: nil)
        var dice = Dice(state: 3)
        let fixed = ["harbor": 355, "lantern": 1_258, "acme/anchor": 125, "acme/compass": 10]
        let releases = Dictionary(uniqueKeysWithValues: followed.map { ($0, [Release(tag: "v1", downloads: fixed[$0] ?? Int.random(in: 3...48_000, using: &dice), published: .now)]) })
        defaults.set(repoCounts(releases), forKey: "counts")
        defaults.set(try JSONEncoder().encode(releases), forKey: "releases")
        app.signedOut = signedOut
        let settings = SettingsModel(app: app)
        settings.interval = 10
        settings.loadTotal()
        settings.step = signedOut ? .signedOut : .signedIn("you")
        settings.shown = Set(followed)
        settings.loaded(signedOut ? [] : own.map { Repo(name: $0, fullName: "you/\($0)", private: hidden.contains($0), fork: false) })
        settings.typed(typed)
        change(settings)
        let window = app.makeSettings(tab, settings)
        for dark in [false, true] {
            NSApplication.shared.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.layoutIfNeeded()
            RunLoop.main.run(until: .now + 0.4)
            func find(_ view: NSView) -> NSScrollView? { view as? NSScrollView ?? view.subviews.lazy.compactMap(find).first }
            let scroll = try #require(find(window.contentView!)), page = try #require(scroll.documentView)
            if end { scroll.contentView.scroll(to: NSPoint(x: 0, y: page.frame.height - scroll.contentView.bounds.height)); RunLoop.main.run(until: .now + 0.2) }
            let toolbar = try #require(window.toolbar)
            if !dark { print("PICTURE", name, "window", window.frame.size, "page", page.frame.height, "room", scroll.contentView.bounds.height, "tabs", toolbar.visibleItems?.count ?? -1, "of", toolbar.items.count) }
            try save(#require(window.contentView?.superview), name, dark: dark)
        }
        window.contentViewController = nil
        NSApplication.shared.appearance = nil
    }
    /// harbor's versions open, the first one skipped.
    func versions(_ settings: SettingsModel) {
        let app = settings.app, found = [("v1.3.0", 214, "2026-12-30"), ("v1.2.0", 337, "2026-12-12"), ("v1.1.0", 334, "2026-03-08"), ("v1.0.0", 355, "2025-02-01")]
        let releases = found.enumerated().map { release(10 - $0.offset, $0.element.0, published: $0.element.2, asset(10 - $0.offset, "Harbor.dmg", $0.element.1)) }
        var last = app.releases
        last["harbor"] = releaseDownloads(releases)
        app.defaults.set(try? JSONEncoder().encode(last), forKey: "releases")
        _ = try? app.store.record([.init(project: "you/harbor", releases: releases, previous: [])], last: nil, at: .now)
        for (index, repo) in ["lantern", "acme/anchor", "acme/compass"].enumerated() {
            let found = Store.Found(project: app.fullName(repo), releases: [release(20 + index, "v1", asset(20 + index, "App.dmg", 1))], previous: [])
            _ = try? app.store.record([found], last: nil, at: .now)
        }
        settings.opened = ["harbor"]
        settings.skip("v1.0.0", of: "harbor", true)
    }
    try shoot("following-4")
    try shoot("versions-open") { versions($0) }
    try shoot("following-1", .repositories, ["harbor"])
    try shoot("following-none", .repositories, [])
    let many = ["harbor", "lantern", "acme/anchor", "acme/compass"] + extra
    try shoot("following-20", .repositories, many)
    try shoot("following-20-end", .repositories, many, end: true)
    try shoot("typing-many", typed: "port")
    try shoot("typing-picked", typed: "port") { for _ in 0..<2 { $0.highlight(1) } }
    try shoot("typing-few", typed: "har")
    try shoot("typing-no-match", typed: "zeppelin")
    try shoot("link", typed: "https://github.com/sharkdp/bat")
    try shoot("link-adding", typed: "https://github.com/sharkdp/bat") { $0.addingNow = true }
    try shoot("link-not-found", typed: "sharkdp/batt") { $0.addFailed = true }
    try shoot("signed-out", signedOut: true)
    try shoot("loading") {
        $0.app.privateRepos = hidden
        $0.repos = nil
    }
    try shoot("failed") {
        $0.app.privateRepos = hidden
        ($0.repos, $0.loadFailed) = (nil, true)
    }
    try shoot("no-repositories", .repositories, []) { $0.repos = [] }
    try shoot("general", .general)
    try shoot("general-signed-out", .general, signedOut: true)
    try shoot("general-signing-in", .general, signedOut: true) { $0.step = .signingIn(code: "7F3A-91CD") }
    for language in Language.allCases.map(\.rawValue) where language != "en" {
        try shoot("\(language)-following-4", language: language)
        try shoot("\(language)-versions", language: language) { versions($0) }
        try shoot("\(language)-typing-many", typed: "port", language: language)
        try shoot("\(language)-typing-no-match", typed: "zeppelin", language: language)
        try shoot("\(language)-signed-out", signedOut: true, language: language)
        try shoot("\(language)-general", .general, language: language)
        try shoot("\(language)-general-signed-out", .general, signedOut: true, language: language)
    }
}

@MainActor @Test(.enabled(if: folder != nil)) func clearPictures() throws {
    NSApplication.shared.setActivationPolicy(.prohibited)
    let app = try sampleApp(), settings = SettingsModel(app: app)
    func shoot(_ name: String, language: String = "en", from: Double, to: Double = 0) throws {
        guard wanted(name) else { return }
        UserDefaults.standard.setVolatileDomain(["language": language], forName: UserDefaults.argumentDomain)
        let options = try #require(ClearOptions(app: app))
        options.project = "you/harbor"
        (options.from, options.to) = (.now - from * 86400, .now - to * 86400)
        for dark in [false, true] {
            NSApplication.shared.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let alert = settings.clearAlert(options)
            alert.layout()
            RunLoop.main.run(until: .now + 0.2)
            try save(#require(alert.window.contentView?.superview), name, dark: dark)
        }
        NSApplication.shared.appearance = nil
    }
    try shoot("clear-found", from: 12)
    try shoot("clear-order", from: 0, to: 3)
    try shoot("clear-none", from: 4000, to: 3990)
    for language in Language.allCases.map(\.rawValue) where language != "en" { try shoot("\(language)-clear", language: language, from: 12) }
}
