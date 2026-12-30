import AppKit
import SwiftUI
import Testing
@testable import Tallynn

/// Pictures of the real views with invented projects, to look at before a release:
/// `TALLYNN_PREVIEW=.cache/preview swift test --filter pictures`. Nothing is shown on screen.
private let folder = ProcessInfo.processInfo.environment["TALLYNN_PREVIEW"].map { URL(fileURLWithPath: $0) }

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
    app.store = try Store(in: nil, old: ["you/lantern": ["2024-03-02": 3]])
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
    add("lantern", "2.1.0", 40, [("Lantern-#.dmg", 7)])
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

@MainActor private func picture(_ view: NSView, _ name: String, dark: Bool) throws {
    let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    window.contentView = view
    window.layoutIfNeeded()
    RunLoop.main.run(until: .now + 0.4)  // SwiftUI lays charts out a moment later
    let size = view.fittingSize
    window.setContentSize(size)
    window.layoutIfNeeded()
    RunLoop.main.run(until: .now + 0.2)
    let image = try #require(
        NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    image.size = size
    window.effectiveAppearance.performAsCurrentDrawingAppearance { view.cacheDisplay(in: view.bounds, to: image) }
    try #require(folder).createDirectory()
    try #require(image.representation(using: .png, properties: [:])).write(to: #require(folder).appending(path: "\(name)-\(dark ? "dark" : "light").png"))
}

extension URL {
    fileprivate func createDirectory() throws { try FileManager.default.createDirectory(at: self, withIntermediateDirectories: true) }
}

@MainActor private func render(_ view: some View, _ name: String) throws {
    for dark in [false, true] {
        try picture(NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)).environment(\.controlActiveState, .key)), name, dark: dark)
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
    let only = ProcessInfo.processInfo.environment["TALLYNN_ONLY"]
    func picture(_ view: some View, _ name: String) throws {
        if only.map(name.contains) != false { try render(view, name) }
    }
    let prefix = language == "en" ? "" : "\(language)-"
    for separate in [false, true] {
        settings.separateFiles = separate
        app.defaults.set(separate, forKey: "separateFiles")
        let mode = separate ? "separate" : "mix"
        for (period, back, name) in [(Period.week, 0, "week-this"), (.week, 1, "week-last"), (.month, 0, "30-days"), (.weeks, 0, "weeks-first"), (.year, 0, "12-months-first")] {
            try picture(HistoryView(settings: settings, period: period, back: back), "\(prefix)history-\(name)-\(mode)")
        }
        settings.picked = "harbor"
        app.setGoals(AppDelegate.usualGoals + [250], of: "you/harbor")
        if !separate {
            for (project, name) in [("harbor", "clear-leader"), ("lantern", "close"), ("acme/compass", "early"), ("acme/anchor", "not-enough")] {
                settings.picked = project
                try picture(ForecastView(settings: settings), "\(prefix)forecast-\(name)")
            }
            settings.picked = "harbor"
        }
        if !separate { try picture(ExportOptionsView(options: ExportOptions(repos: settings.countedRepos)).frame(width: 440), "\(prefix)export-options") }
        try picture(MilestonesView(settings: settings), "\(prefix)milestones-\(mode)")
        let recorded = try app.store.recordedDays(of: "you/harbor").union(app.store.recordedDays(of: "you/lantern"))
        for (period, name) in [(Period.week, "week-first-ever"), (.weeks, "weeks-last"), (.year, "12-months-last")] {
            let back = try #require(period.pages(recorded: recorded, until: .now).last)
            try picture(HistoryView(settings: settings, period: period, back: back), "\(prefix)history-\(name)-\(mode)")
        }
    }
}
