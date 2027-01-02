import AppKit
import SwiftUI

/// One window with General (signing in, Language, Refresh rate, Total), Repositories, History, Forecast, Milestones and
/// About tabs, in the toolbar like System Settings.
var settingsWindow: NSWindow?

enum SettingsTab: Int, CaseIterable {
    case general, repositories, history, forecast, milestones, about

    var key: String { ["general", "repositories", "history", "forecast", "milestones", "about_tab"][rawValue] }
    var symbol: String { ["gearshape", "shippingbox", "chart.bar.xaxis", "chart.line.uptrend.xyaxis", "flag", "info.circle"][rawValue] }
}

/// Every tab's width, so switching tabs only changes the height.
let settingsWidth: CGFloat = 480

extension AppDelegate {
    @objc func showSettings() { openSettings(.general) }
    @objc func showRepositories() { openSettings(.repositories) }
    @objc func showAbout() { openSettings(.about) }

    func openSettings(_ tab: SettingsTab) {
        // Opening it again mid sign-in must not cancel that sign-in.
        if let window = settingsWindow, window.isVisible {
            (window.contentViewController as? NSTabViewController)?.selectedTabViewItemIndex = tab.rawValue
            return window.openInFront()
        }
        let settings = SettingsModel(app: self)
        let window = makeSettings(tab, settings)
        window.delegate = settings
        settings.window = window
        settings.start()
        window.center()
        window.openInFront()
        // Or AppKit leaves the cursor in a tab's first field. In Repositories it belongs there.
        if tab != .repositories { window.makeFirstResponder(nil) }
        settingsWindow = window
    }

    func makeSettings(_ tab: SettingsTab, _ settings: SettingsModel) -> NSWindow {
        let general = NSHostingController(rootView: SettingsView(settings: settings))
        general.sizingOptions = .preferredContentSize  // the window takes the page's size
        let repositories = NSHostingController(rootView: RepositoriesView(settings: settings))
        repositories.sizingOptions = .preferredContentSize
        let history = NSHostingController(rootView: HistoryView(settings: settings))
        history.sizingOptions = .preferredContentSize
        let forecast = NSHostingController(rootView: ForecastView(settings: settings))
        forecast.sizingOptions = .preferredContentSize
        let milestones = NSHostingController(rootView: MilestonesView(settings: settings))
        milestones.sizingOptions = .preferredContentSize
        let about = NSViewController()
        about.view = aboutPage()
        about.preferredContentSize = NSSize(width: settingsWidth, height: about.view.fittingSize.height)
        let tabs = NSTabViewController()
        tabs.tabStyle = .toolbar
        for (tab, page) in zip(SettingsTab.allCases, [general as NSViewController, repositories, history, forecast, milestones, about]) {
            page.title = tr(tab.key)
            let item = NSTabViewItem(viewController: page)
            item.image = NSImage(systemSymbolName: tab.symbol, accessibilityDescription: page.title)
            tabs.addTabViewItem(item)
        }
        tabs.selectedTabViewItemIndex = tab.rawValue
        let window = NSWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        // Or the tabs grow it from 500 points as it opens, twice, and a taller page ends up under the toolbar.
        if let page = tabs.tabViewItems[tab.rawValue].viewController { window.setContentSize(page.preferredContentSize) }
        return window
    }

    /// The tab names and the About page are AppKit, built once, so a new language rebuilds them. The General
    /// page is SwiftUI and follows on its own.
    func relabelSettings() {
        guard let window = settingsWindow, let tabs = window.contentViewController as? NSTabViewController else { return }
        for (item, tab) in zip(tabs.tabViewItems, SettingsTab.allCases) {
            item.label = tr(tab.key)
            item.viewController?.title = tr(tab.key)
        }
        let about = tabs.tabViewItems[SettingsTab.about.rawValue].viewController
        about?.view = aboutPage()
        about?.preferredContentSize = NSSize(width: settingsWidth, height: about?.view.fittingSize.height ?? 0)
        window.title = tabs.tabViewItems[tabs.selectedTabViewItemIndex].label
    }
}

@Observable final class SettingsModel: NSObject, NSWindowDelegate {
    enum Step { case notFound, signedOut, signingIn(code: String?), signedIn(String) }

    let app: AppDelegate
    var step = Step.signedOut
    var failure: String?
    var repos: [Repo]?  // nil while loading
    var loadFailed = false
    var shown: Set<String> = []
    var totalInMenuBar = true
    var totalInList = false
    var interval = 10
    var releaseLimit = 50
    var separateFiles = false
    var hidesUndownloaded = true
    var notifications = true
    var usageData = true
    /// What's typed in Repositories' field.
    private(set) var adding = ""
    /// Its matches in the order they had as it was typed, so a row doesn't jump from under the pointer once followed.
    private(set) var found: [Repo] = []
    /// The match the arrow keys are on.
    private(set) var highlighted: String?
    var addFailed = false
    var addingNow = false
    var language = Language.current
    var refreshes = 0  // read by what shows the history, to read it again
    var exporting = false
    var picked: String?  // the project Forecast and Milestones show, once one is picked
    var opened: Set<String> = []  // the repositories whose versions Repositories shows
    @ObservationIgnored weak var window: NSWindow?
    @ObservationIgnored var signingIn: Task<Void, Never>?

    init(app: AppDelegate) {
        self.app = app
    }

    func start() {
        shown = app.shownRepos
        loadTotal()
        interval = app.defaults.integer(forKey: "interval")
        releaseLimit = app.releaseLimit
        separateFiles = app.separateFiles
        hidesUndownloaded = app.hidesUndownloaded
        notifications = app.defaults.bool(forKey: "notifications")
        usageData = app.sendsUsageData
        historyChanged()
        if app.token != nil { return signedIn(app.defaults.string(forKey: "login") ?? "GitHub") }
        guard signingIn == nil else { return }
        step = ghPath() == nil ? .notFound : .signedOut
        loadRepos()
    }

    /// After installing gh: looks for it everywhere, the user's shell included, and takes its login if it has one.
    func retry() {
        Task {
            await app.connect()
            app.render()
            start()
        }
    }

    func historyChanged() { refreshes += 1 }

    var countedRepos: [String] { (app.shownReleases ?? [:]).keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending } }

    /// The one picked, while it's still counted, else the first.
    var project: String? { picked.flatMap { countedRepos.contains($0) ? $0 : nil } ?? countedRepos.first }

    /// Those counted now, skipped ones too. Until a refresh has said which, the newest, as many as are counted.
    func versions(of repo: String) -> [Store.Version] {
        let recorded = (try? app.store.versions(of: app.fullName(repo))) ?? []
        guard let listed = app.releases[repo] else { return Array(recorded.prefix(app.releaseLimit)) }
        let tags = Set(listed.map(\.tag))
        return recorded.filter { tags.contains($0.tag) }
    }

    func skip(_ tag: String, of repo: String, _ on: Bool) {
        app.skip(tag, of: repo, on)
        historyChanged()
    }

    func loadTotal() { (totalInMenuBar, totalInList) = app.places }

    /// The menu is rebuilt on every open, so only this window needs telling.
    func setLanguage(_ language: Language) {
        self.language = language
        app.defaults.set(language.rawValue, forKey: "language")
        log.notice("language = \(language.rawValue, privacy: .public)")
        app.relabelSettings()
        app.render()
    }

    func signedIn(_ login: String) {
        step = .signedIn(login)
        shown = app.shownRepos
        loadRepos()
    }

    /// Runs the GitHub CLI's browser sign-in, as ClaudioStat runs Claude Code's. gh copies its one-time code to the
    /// clipboard and names the page; Tallynn opens it and waits for gh to finish.
    func signIn() {
        guard signingIn == nil, let path = ghPath() else { return start() }
        failure = nil
        step = .signingIn(code: nil)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = ["auth", "login", "--web", "--hostname", "github.com", "--git-protocol", "https"]
        let prompt = Pipe()
        process.standardOutput = prompt
        process.standardError = prompt
        process.standardInput = FileHandle.nullDevice
        signingIn = Task {
            let reading = Task {
                var opened = false
                for try await line in prompt.fileHandleForReading.bytes.lines {
                    let found = loginPrompt(line)
                    if let code = found.code { step = .signingIn(code: code) }
                    if let url = found.url, !opened {
                        opened = true
                        NSWorkspace.shared.open(url)
                    }
                }
            }
            let status = await exitStatus(process)
            reading.cancel()
            signingIn = nil
            guard !Task.isCancelled else { return start() }
            if status == 0 {
                await app.connect()
                app.render()
                app.reschedule()
                window?.orderFrontRegardless()  // back in front of the browser
            } else {
                failure = tr("sign_in_failed")
            }
            start()
        }
    }

    func cancel() { signingIn?.cancel() }

    func openGitHubAgain() { NSWorkspace.shared.open(URL(string: "https://github.com/login/device")!) }

    var signedIn: Bool { if case .signedIn = step { true } else { false } }

    /// The added repositories, and the user's own while signed in.
    func loadRepos() {
        loadFailed = false
        guard let token = app.token else { return loaded([]) }
        repos = nil
        Task {
            do {
                let own = try await fetchRepos(token: token)
                app.rememberPrivate(own)
                loaded(own)
            } catch Problem.signedOut {
                app.disconnect(.signedOut)
            } catch {
                loadFailed = true
            }
        }
    }

    func loaded(_ own: [Repo]) {
        repos = app.addedRepos.map { Repo(name: $0, fullName: $0, private: app.privateRepos.contains($0), fork: false) } + own
        search()
    }

    /// In the menu's order. Signed out, the added ones only, as only they are counted.
    var followed: [Repo] {
        shown.filter { signedIn || isAdded($0) }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { name in
            repos?.first { $0.name == name } ?? Repo(name: name, fullName: name, private: app.privateRepos.contains(name), fork: false)
        }
    }

    func typed(_ text: String) {
        guard text != adding else { return }  // the field can tell twice
        (adding, addFailed, highlighted) = (text, false, nil)
        search()
    }

    func search() { found = matches(adding, in: repos ?? [], followed: shown) }

    /// The matches on show, and the typed address unless it's one of them.
    var rows: [Repo] {
        let path = repoPath(adding).flatMap { path in found.contains { $0.fullName.lowercased() == path.lowercased() } ? nil : path }
        return found.prefix(matchLimit) + (path.map { [Repo(name: $0, fullName: $0, private: false, fork: false)] } ?? [])
    }

    /// The arrow keys, with the cursor still in the field. Up from the first match is back to the text alone.
    func highlight(_ step: Int) {
        let rows = rows, index = (rows.firstIndex { $0.name == highlighted } ?? -1) + step
        guard index < rows.count else { return }
        highlighted = index < 0 ? nil : rows[index].name
        if index >= 0 { say(rows[index], shown.contains(rows[index].name) ? "following" : "follow") }
    }

    /// Return: the match the arrow keys are on, else the one typed in full, else the only one.
    func followTyped() {
        let rows = rows, text = (repoPath(adding) ?? adding.trimmingCharacters(in: .whitespaces)).lowercased()
        let whole = rows.first { $0.name.lowercased() == text || $0.fullName.lowercased() == text }
        if let repo = rows.first(where: { $0.name == highlighted }) ?? whole ?? (rows.count == 1 ? rows[0] : nil) { follow(repo) }
    }

    func follow(_ repo: Repo) {
        guard !shown.contains(repo.name) else { return }
        guard !isAdded(repo.name) || app.addedRepos.contains(repo.name) else { return add() }
        toggle(repo.name, true)
    }

    /// For VoiceOver, whose cursor is in the field meanwhile.
    func say(_ repo: Repo, _ state: String) {
        AccessibilityNotification.Announcement([repo.name, repo.private ? tr("private") : nil, tr(state)].compactMap { $0 }.joined(separator: ", ")).post()
    }

    /// Any public repository, keyed by "owner/repo". One already listed (the user's own, or added before) is just
    /// followed.
    func add() {
        guard !addingNow, let path = repoPath(adding) else { return }
        let asked = adding
        addFailed = false
        addingNow = true
        let token = app.token
        Task {
            defer { addingNow = false }
            do {
                let found = try await fetchRepo(path, token: token)
                // One of the user's own goes by its name, also while the list that would say so isn't there.
                let own = token != nil && !found.fork && found.fullName.lowercased() == "\(app.defaults.string(forKey: "login") ?? "")/\(found.name)".lowercased()
                if let listed = repos?.first(where: { $0.fullName.lowercased() == found.fullName.lowercased() }) {
                    toggle(listed.name, true)
                } else {
                    let repo = Repo(name: own ? found.name : found.fullName, fullName: found.fullName, private: found.private, fork: false)
                    if !own { app.defaults.set(app.addedRepos + [repo.name], forKey: "addedRepos") }
                    if repo.private { app.privateRepos.insert(repo.name) }
                    repos?.insert(repo, at: 0)
                    toggle(repo.name, true)
                }
                if adding == asked { typed("") }
            } catch Problem.signedOut {
                app.disconnect(.signedOut)
            } catch {
                addFailed = adding == asked
                if addFailed { AccessibilityNotification.Announcement(tr("add_failed")).post() }
            }
        }
    }

    /// The menu is made again each time it opens, so there's nothing to redraw.
    func setHidesUndownloaded(_ on: Bool) {
        hidesUndownloaded = on
        app.defaults.set(on, forKey: "hideUndownloaded")
        log.notice("hideUndownloaded = \(on)")
    }

    func setNotifications(_ on: Bool) {
        notifications = on
        app.defaults.set(on, forKey: "notifications")
        log.notice("notifications = \(on)")
    }

    func setUsageData(_ on: Bool) {
        usageData = on
        app.setUsageData(on)
    }

    func setInterval(_ minutes: Int) {
        interval = minutes
        app.setInterval(minutes)
    }

    func setReleaseLimit(_ limit: Int) {
        releaseLimit = limit
        app.setReleaseLimit(limit)
    }

    func setSeparateFiles(_ on: Bool) {
        separateFiles = on
        app.defaults.set(on, forKey: "separateFiles")
        log.notice("separateFiles = \(on)")
    }

    func toggle(_ repo: String, _ on: Bool) {
        if on { shown.insert(repo) } else { shown.remove(repo) }
        if on {
            let listed = repos?.first { $0.name == repo } ?? Repo(name: repo, fullName: repo, private: app.privateRepos.contains(repo), fork: false)
            if listed.private { app.privateRepos.insert(repo) }
            say(listed, "following")
        }
        app.show(repo, on)
    }

    /// Like removing a profile in ClaudioStat, which signs Claude Code out too: asked first.
    func signOut() {
        guard case .signedIn(let login) = step, let path = ghPath() else { return }
        let alert = NSAlert()
        alert.messageText = tr("sign_out_title")
        alert.informativeText = tr("sign_out_text")
        alert.addButton(withTitle: tr("sign_out"))
        alert.addButton(withTitle: tr("cancel"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task {
            _ = await gh(path, ["auth", "logout", "--hostname", "github.com", "--user", login])
            app.disconnect(.signedOut)
            app.tick()  // the added public repositories count on
        }
    }

    // Not kept once closed: its SwiftUI views hold about 28 MB. AppKit keeps the last key window alive, so its
    // content is dropped too. After this call, as AppKit is still closing it.
    func windowWillClose(_ notification: Notification) {
        cancel()
        DispatchQueue.main.async { [window] in
            window?.contentViewController = nil
            if settingsWindow === window { settingsWindow = nil }
        }
    }
}

extension View {
    /// A note under a section, in line with the text above it. A grouped Form sets a footer at the right, and before
    /// macOS 26 larger and starting at the box's edge.
    func sectionNote() -> some View {
        let inset: CGFloat = if #available(macOS 26, *) { 0 } else { 10 }
        return font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, inset)
    }
}

struct SettingsView: View {
    let settings: SettingsModel

    var body: some View {
        // Read here so a new language redraws every string below.
        let _ = settings.language
        Form {
            Section("GitHub") { account }
            // Next, in every step: someone who can't read the rest can still find their language.
            Section(tr("app")) {
                Picker(tr("language"), selection: Binding(get: { settings.language }, set: { settings.setLanguage($0) })) {
                    ForEach(Language.allCases, id: \.self) { Text("\($0.flag) \($0.name)").tag($0) }
                }
                Picker(tr("every"), selection: Binding(get: { settings.interval }, set: { settings.setInterval($0) })) {
                    ForEach([5, 10, 30, 60], id: \.self) { Text($0 == 60 ? tr("hour") : tr("minutes", ["n": $0])).tag($0) }
                }
                // 100 at most: GitHub's largest page, so each repository stays one request.
                Picker(tr("releases_counted"), selection: Binding(get: { settings.releaseLimit }, set: { settings.setReleaseLimit($0) })) {
                    ForEach([10, 25, 50, 100], id: \.self) { Text(number($0)).tag($0) }
                }
                Picker(selection: Binding(get: { settings.separateFiles }, set: { settings.setSeparateFiles($0) })) {
                    Text(tr("mix")).tag(false)
                    Text(tr("separate")).tag(true)
                } label: {
                    Text(tr("files"))
                    Text(tr("files_note"))
                }
                Toggle(isOn: Binding(get: { settings.hidesUndownloaded }, set: { settings.setHidesUndownloaded($0) })) {
                    Text(tr("hide_undownloaded"))
                    Text(tr("hide_undownloaded_note"))
                }
                Toggle(tr("notifications"), isOn: Binding(get: { settings.notifications }, set: { settings.setNotifications($0) }))
                Toggle(isOn: Binding(get: { settings.usageData }, set: { settings.setUsageData($0) })) {
                    Text(tr("usage_data"))
                    Text(tr("usage_data_note"))
                }
            }
            // Where the total shows. Both can be off.
            Section(tr("total")) {
                Toggle(tr("menu_bar"), isOn: Binding(get: { settings.totalInMenuBar }, set: { settings.app.setTotal("totalInMenuBar", $0) }))
                Toggle(tr("list"), isOn: Binding(get: { settings.totalInList }, set: { settings.app.setTotal("totalInList", $0) }))
            }
        }
        .formStyle(.grouped)
        .toggleStyle(.switch)
        .frame(width: settingsWidth)
        .frame(maxHeight: 640)
    }

    @ViewBuilder var account: some View {
        switch settings.step {
        case .notFound:
            Text(tr("no_gh_text"))
            HStack {
                Spacer()
                Button(tr("try_again")) { settings.retry() }
                Button(tr("get_gh")) { NSWorkspace.shared.open(URL(string: "https://cli.github.com/")!) }
                    .keyboardShortcut(.defaultAction)
            }
        case .signedOut:
            LabeledContent {
                Button(tr("sign_in_github")) { settings.signIn() }.keyboardShortcut(.defaultAction)
            } label: {
                Text(tr("signed_out_text"))
                if let failure = settings.failure { Text(failure).foregroundStyle(.red) }
            }
        case .signingIn(let code):
            if let code {
                VStack(spacing: 6) {
                    Text(tr("paste_code"))
                    Text(code)
                        .font(.system(size: 30, weight: .semibold, design: .monospaced))
                        .textSelection(.enabled)
                    Text(tr("on_clipboard")).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            LabeledContent {
                HStack {
                    Button(tr("cancel")) { settings.cancel() }.keyboardShortcut(.cancelAction)
                    if code != nil { Button(tr("open_again")) { settings.openGitHubAgain() } }
                }
            } label: {
                waiting(tr("waiting"))
            }
        case .signedIn(let login):
            LabeledContent {
                Button(tr("sign_out")) { settings.signOut() }
            } label: {
                Label(tr("signed_in_as", ["login": login]), systemImage: "person.crop.circle.fill")
            }
        }
    }
}

func waiting(_ text: String) -> some View {
    HStack(spacing: 8) {
        ProgressView().controlSize(.small)
        Text(text).foregroundStyle(.secondary)
    }
}

extension NSWindow {
    /// macOS can refuse to activate a menu bar app while another app is in use, and then leaves its window behind that
    /// app's. Ordered front regardless, it is seen anyway.
    func openInFront() {
        NSApp.activate()
        makeKeyAndOrderFront(nil)
        orderFrontRegardless()
    }
}
