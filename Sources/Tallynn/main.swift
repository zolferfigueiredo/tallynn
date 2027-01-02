import AppKit
import UserNotifications
import os

let log = Logger(subsystem: "com.zolfer.tallynn", category: "app")

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    lazy var item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let defaults: UserDefaults
    /// Where the history file is.
    let folder: URL
    lazy var store = openStore()
    var post = notify
    var historyFailed = false  // the last refresh couldn't be written to it
    var problem: Problem?
    var busy = false
    var again = false  // repositories were ticked during a refresh: one more once it ends
    var timer: Timer?
    var failures = 0  // refreshes failed in a row, for the retry delay
    var checking = false  // an update check or install is running
    /// The GitHub CLI's token, read again on each refresh and kept only in memory. Never logged.
    var token: String?
    /// The GitHub CLI has no login, or isn't there. Not the same as no `token`: at launch, and offline at login,
    /// GitHub hasn't checked the CLI's login yet, and the last counts still show.
    var signedOut = false

    init(defaults: UserDefaults = .standard, folder: URL = .applicationSupportDirectory.appending(path: "Tallynn")) {
        self.defaults = defaults
        self.folder = folder
    }

    /// The counts of the last successful refresh, nil until the first one (no baseline yet). While signed out, only
    /// the added public repositories', so the user's own, maybe private, never show.
    var counts: Counts? {
        let counts = defaults.dictionary(forKey: "counts") as? Counts
        return signedOut ? counts?.filter { isAdded($0.key) } : counts
    }
    var lastRefresh: Date? { defaults.object(forKey: "lastRefresh") as? Date }
    /// Each repository's releases from the last successful refresh, for the per-version submenus.
    var releases: [String: [Release]] {
        (try? JSONDecoder().decode([String: [Release]].self, from: defaults.data(forKey: "releases") ?? Data())) ?? [:]
    }
    /// The releases of the repositories `counts` shows, so signed out, only the added ones'.
    var listedReleases: [String: [Release]]? {
        counts.map { counts in releases.filter { counts[$0.key] != nil } }
    }
    /// Those without the versions skipped in Settings: what the menu, the total and the notifications go by.
    var shownReleases: [String: [Release]]? { listedReleases.map(withoutSkipped) }

    func withoutSkipped(_ releases: [String: [Release]]) -> [String: [Release]] {
        guard let skipped = try? store.skipped(), !skipped.isEmpty else { return releases }
        return Dictionary(
            uniqueKeysWithValues: releases.map { repo, releases in
                let tags = skipped[fullName(repo).lowercased()] ?? []
                return (repo, releases.filter { !tags.contains($0.tag) })
            })
    }

    /// The last counts change with it, so the next refresh has no news of it. Nor of the milestones a version counted
    /// again brings along.
    func skip(_ tag: String, of repo: String, _ on: Bool) {
        let project = fullName(repo)
        do {
            try store.skip(tag, of: project, on)
            try store.notePassed(goals(of: project), of: project)
        } catch {
            log.error("\(project, privacy: .public) \(tag, privacy: .public) not saved as skipped: \(String(describing: error), privacy: .public)")
        }
        log.notice("skipped \(project, privacy: .public) \(tag, privacy: .public) = \(on)")
        render()
        (settingsWindow?.delegate as? SettingsModel)?.historyChanged()
    }
    /// The repositories ticked in Settings. New ones stay hidden until ticked.
    var shownRepos: Set<String> { Set(defaults.stringArray(forKey: "shownRepos") ?? []) }
    /// Public repositories added in Settings, kept once no longer followed, so they can be found again. Followed ones
    /// count too, so one ticked before this list existed is in it.
    var addedRepos: [String] {
        Set(defaults.stringArray(forKey: "addedRepos") ?? []).union(shownRepos.filter(isAdded)).sorted()
    }
    /// The followed ones known to be private, so their lock shows before GitHub has answered, or when it doesn't.
    var privateRepos: Set<String> {
        get { Set(defaults.stringArray(forKey: "privateRepos") ?? []) }
        set { defaults.set(newValue.sorted(), forKey: "privateRepos") }
    }
    /// Something to count: a ticked repository of the user's while signed in, or an added public one.
    var counting: Bool { shownRepos.contains { token != nil || isAdded($0) } }
    /// Separate instead of Mix: each file on its own wherever a release or its history shows.
    var separateFiles: Bool { defaults.bool(forKey: "separateFiles") }
    /// Whether a repository's submenu leaves out releases nobody has downloaded. Never its newest, which starts with 0.
    var hidesUndownloaded: Bool { defaults.object(forKey: "hideUndownloaded") as? Bool ?? true }
    /// How many of each repository's newest releases are counted.
    var releaseLimit: Int { defaults.integer(forKey: "releaseLimit") }
    var places: (menuBar: Bool, list: Bool) {
        (defaults.bool(forKey: "totalInMenuBar"), defaults.bool(forKey: "totalInList"))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        defaults.register(defaults: [
            "interval": 10, "totalInMenuBar": true, "totalInList": false, "updateEvery": isBeta(appVersion) ? 86400 : 604800,
            "notifications": true, "releaseLimit": 50,
        ])
        rememberBeta(in: defaults)
        if defaults.object(forKey: "shownRepos") == nil {
            defaults.set(migratedShownRepos(defaults.dictionary(forKey: "counts") as? Counts), forKey: "shownRepos")
        }
        // 0.4.5 counts every project file, not just .dmg, .exe and .zip: a quiet baseline, so the jump isn't announced.
        if defaults.integer(forKey: "countRules") < 2 {
            clearCounts()
            defaults.set(2, forKey: "countRules")
        }
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        NSApp.mainMenu = editMenu()
        UNUserNotificationCenter.current().delegate = self
        render()
        Task {
            await connect()
            render()
            reschedule()
            if !counting, problem != .failed { token == nil ? showSettings() : showRepositories() }
            autoCheck()  // needs the sign-in, so after connecting
        }
        Task { await reportUsage() }
        let updates = Timer(timeInterval: 600, target: self, selector: #selector(checkWhatIsDue), userInfo: nil, repeats: true)
        updates.tolerance = 60
        RunLoop.main.add(updates, forMode: .common)
        Task { showUpdateComplete() }  // after launch finishes, not in the middle of it
    }

    /// Refresh now, then every interval.
    func reschedule() {
        timer?.invalidate()
        tick()
        let timer = Timer(
            timeInterval: TimeInterval(defaults.integer(forKey: "interval") * 60), target: self,
            selector: #selector(tick), userInfo: nil, repeats: true)
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Counting more or fewer releases moves every count at once, so the next refresh is a quiet baseline.
    func setReleaseLimit(_ limit: Int) {
        defaults.set(limit, forKey: "releaseLimit")
        log.notice("releaseLimit = \(limit)")
        clearCounts()
        render()
        tick()
    }

    func setInterval(_ minutes: Int) {
        defaults.set(minutes, forKey: "interval")
        log.notice("interval = \(minutes) minutes")
        reschedule()
    }

    @objc func tick() {
        guard !busy else { again = true; return }
        busy = true
        Task {
            await connect()
            let token = token, limit = releaseLimit
            // Until GitHub has checked the CLI's login, a refresh would count the added repositories only, and the
            // user's own would drop out of the last counts.
            if counting, token != nil || signedOut {
                let (result, own) = await fetchReleases(token: token, shown: shownRepos, limit: limit)
                // Signed in or out, another account signed in, or another number of releases picked while it asked:
                // the answer is stale.
                if token == self.token, limit == releaseLimit {
                    if let own { rememberPrivate(own) }
                    apply(result)
                }
            }
            busy = false
            render()
            retryIfFailed()
            if again {
                again = false
                tick()
            }
        }
    }

    /// A failed refresh is tried again after 30 seconds, then 1, 2, 4… minutes, up to the refresh rate. At login or on
    /// waking the network is often not up yet, and the next try would otherwise wait a whole interval.
    func retryIfFailed() {
        guard problem == .failed else { return failures = 0 }
        timer?.fireDate = .now + retryDelay(failures, interval: TimeInterval(defaults.integer(forKey: "interval") * 60))
        failures += 1
    }

    /// Follows the GitHub CLI's login, which can also change in Terminal (`gh auth login`, `gh auth switch`).
    func connect() async {
        guard let path = await findGH() else { return disconnect(.notFound) }
        guard let current = await ghToken(path) else { return disconnect(.signedOut) }
        guard current != token else { return }
        do {
            adopt(current, login: try await fetchLogin(token: current))
        } catch {
            if error == .signedOut { return disconnect(.signedOut) }
            problem = .failed
        }
    }

    func rememberPrivate(_ own: [Repo]) {
        let shown = shownRepos
        privateRepos = Set(own.filter { $0.private && shown.contains($0.name) }.map(\.name)).union(privateRepos.filter(isAdded))
    }

    func apply(_ result: Result<[String: [GitHubRelease]], Problem>) {
        switch result {
        case .success(let fetched):
            // Unticked while it asked: not saved back.
            let shown = shownRepos
            let fetched = fetched.filter { shown.contains($0.key) }
            let listed = keepingLast(fetched.mapValues(releaseDownloads), previous: self.releases), releases = withoutSkipped(listed)
            let fresh = repoCounts(releases)
            let found = changes(previous: shownReleases, fresh: releases, since: lastRefresh)
            let reached = recordHistory(fetched)  // before the last counts are replaced, which it compares with
            defaults.set(fresh, forKey: "counts")
            defaults.set(try? JSONEncoder().encode(listed), forKey: "releases")
            defaults.set(Date.now, forKey: "lastRefresh")
            if token != nil { problem = nil }  // signed out, the menu keeps offering to sign in
            let news = [milestoneBody(reached), notificationBody(found)].filter { !$0.isEmpty }
            if !news.isEmpty { post(news.joined(separator: "\n")) }
            log.notice("counts: \(fresh.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "), privacy: .public), total \(total(releases)), changes \(found.count)")
        case .failure(.signedOut):
            log.notice("GitHub no longer accepts the GitHub CLI's token")
            disconnect(.signedOut)
        case .failure(let failure):
            problem = failure
            log.notice("refresh failed: \(String(describing: failure), privacy: .public)")
        }
    }

    func adopt(_ token: String, login: String) {
        // The days that versions before 0.9 kept name the user's repositories without an owner: this one, whenever they
        // get into the history file.
        if defaults.object(forKey: "historyLogin") == nil { defaults.set(defaults.string(forKey: "login") ?? login, forKey: "historyLogin") }
        // Another account's picks and counts mean nothing here; its first refresh is then a baseline.
        if let previous = defaults.string(forKey: "login"), previous != login {
            defaults.set([String](), forKey: "shownRepos")
            clearCounts()
        }
        let merged = mergingOwn(added: addedRepos, shown: shownRepos, login: login)
        defaults.set(merged.added, forKey: "addedRepos")
        defaults.set(merged.shown.sorted(), forKey: "shownRepos")
        defaults.set(login, forKey: "login")
        self.token = token
        signedOut = false
        problem = nil
        log.notice("signed in as \(login, privacy: .public)")
        (settingsWindow?.delegate as? SettingsModel)?.signedIn(login)
    }

    /// No GitHub CLI or no login. Counts go, so signing in again starts from a baseline; the picks stay.
    func disconnect(_ reason: Problem) {
        if token != nil { clearCounts() }
        token = nil
        signedOut = true
        problem = reason
        (settingsWindow?.delegate as? SettingsModel)?.start()
    }

    func clearCounts() {
        for key in ["counts", "releases", "lastRefresh"] { defaults.removeObject(forKey: key) }
    }

    /// Ticked or unticked in Settings. Ticking refreshes, and the silent baseline keeps that from notifying.
    func show(_ repo: String, _ on: Bool) {
        if !on { defaults.set(addedRepos, forKey: "addedRepos") }  // or one that is only in shownRepos couldn't be found again
        var shown = shownRepos
        if on { shown.insert(repo) } else { shown.remove(repo) }
        defaults.set(shown.sorted(), forKey: "shownRepos")
        guard !on else { return tick() }
        if var counts = defaults.dictionary(forKey: "counts") as? Counts {
            counts[repo] = nil
            defaults.set(counts, forKey: "counts")
        }
        var releases = releases
        releases[repo] = nil
        defaults.set(try? JSONEncoder().encode(releases), forKey: "releases")
        render()
    }

    func render() {
        guard let button = item.button else { return }
        button.image = menuBarIcon
        let title = places.menuBar ? shownReleases.map { number(total($0)) } : nil
        button.title = title ?? ""
        button.imagePosition = title == nil ? .imageOnly : .imageLeading
    }
}

nonisolated func retryDelay(_ failures: Int, interval: TimeInterval) -> TimeInterval {
    min(30 * Double(1 << min(failures, 7)), interval)
}

/// A menu bar app has no menu bar of its own, so text fields get ⌘X, ⌘C, ⌘V, ⌘A and ⌘Z from this hidden Edit menu,
/// and ⌘W and ⌘Q close the window in front. Quitting would take the download count out of the menu bar.
/// Never shown, so its titles aren't translated.
func editMenu() -> NSMenu {
    let edit = NSMenu(title: "Edit")
    edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
    edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
    edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
    edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
    edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
    edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
    let item = NSMenuItem()
    item.submenu = edit
    let main = NSMenu()
    main.addItem(item)
    let keys = NSMenu()
    for key in ["w", "q"] { keys.addItem(withTitle: "", action: #selector(NSWindow.performClose(_:)), keyEquivalent: key) }
    main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = keys
    return main
}

/// The Tallinn silhouette run.sh and build.sh draw into the bundle, or a stand-in when run without one.
let menuBarIcon: NSImage? = {
    let image =
        Bundle.main.image(forResource: "MenuBar")
        ?? NSImage(systemSymbolName: "arrow.down.circle", accessibilityDescription: "Tallynn")
    image?.isTemplate = true
    return image
}()

// One copy at a time: the one just opened (a build) takes over from any other.
for other in NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "") where other != .current {
    other.terminate()
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
