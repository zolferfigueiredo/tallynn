import AppKit
import Testing
@testable import Tallynn

private final class HoveredItem: NSMenuItem {
    override var isHighlighted: Bool { true }
}

/// The TOTAL row as its menu draws it, on that appearance's menu background.
@MainActor private func totalRow(in name: NSAppearance.Name, item: NSMenuItem = NSMenuItem(), enabled: Bool = false) throws -> NSBitmapImageRep {
    let row = CountRow(name: "TOTAL", latest: nil, top: 88_888, column: CountRow.badgeWidth(88_888), indent: 16, bold: true)
    item.isEnabled = enabled
    item.view = row
    let menu = NSMenu()
    menu.autoenablesItems = false
    menu.addItem(item)
    #expect(row.enclosingMenuItem === item)

    let picture = try #require(
        NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(row.bounds.width), pixelsHigh: Int(row.bounds.height),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
    let dark = name == .vibrantDark || name == .darkAqua
    try #require(NSAppearance(named: name)).performAsCurrentDrawingAppearance {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: picture)
        NSColor(white: dark ? 0.18 : 0.93, alpha: 1).setFill()
        row.bounds.fill()
        row.draw(row.bounds)
        NSGraphicsContext.restoreGraphicsState()
    }
    return picture
}

// Menus up to macOS 15 draw in the vibrant appearances, whose colors differ from the plain ones.
@MainActor @Test(arguments: [NSAppearance.Name.vibrantDark, .vibrantLight, .darkAqua, .aqua])
func totalReadsInItsBadge(_ name: NSAppearance.Name) throws {
    let picture = try totalRow(in: name)
    // The badge ends 16 before the row does; its rounded ends are left out.
    let right = picture.pixelsWide - 16, left = right - Int(CountRow.badgeWidth(88_888)), middle = picture.pixelsHigh / 2
    let tones = (left + 7..<right - 7).flatMap { x in
        (middle - 5..<middle + 5).compactMap { picture.colorAt(x: x, y: $0)?.redComponent }
    }
    let contrast = try #require(tones.max()) - (try #require(tones.min()))
    #expect(contrast > 0.3, "the number is \(contrast) from its badge")
}

@MainActor @Test func totalHasNoHoverHighlight() throws {
    let still = try totalRow(in: .darkAqua).tiffRepresentation
    #expect(try totalRow(in: .darkAqua, item: HoveredItem()).tiffRepresentation == still)
    // The same hover does light up a row that is enabled, or the line above would prove nothing.
    let enabled = try totalRow(in: .darkAqua, enabled: true).tiffRepresentation
    #expect(try totalRow(in: .darkAqua, item: HoveredItem(), enabled: true).tiffRepresentation != enabled)
}

@MainActor @Test func separateListsEachReleasesFilesAndMixIsAsBefore() throws {
    let app = appWithHistory()
    let v2 = release(2, "v2", asset(3, "App-2.exe", 4), asset(4, "App-2.dmg", 6), asset(5, "App-2.zip", 0), asset(6, "SHA256SUMS", 9))
    app.apply(.success(["app": [v2, release(1, "v1", asset(1, "App-1.dmg", 102))]]))
    /// The repository's submenu, made only once it opens.
    func rows() throws -> [String] {
        let menu = NSMenu()
        app.menuNeedsUpdate(menu)
        let submenu = try #require(menu.items.first { $0.title == "app" }?.submenu)
        #expect(submenu.items.isEmpty && submenu.delegate === app)
        app.menuNeedsUpdate(submenu)
        return submenu.items.compactMap { $0.view as? CountRow }.map { "\(Int($0.indent)) \($0.name) \($0.top)\($0.badge ? " badge" : "")" }
    }
    let mixed = ["16 v2 10", "16 v1 102 badge"]
    #expect(try rows() == mixed)
    app.defaults.set(true, forKey: "separateFiles")
    #expect(try rows() == ["16 v2 10", "32 App-2.dmg 6", "32 App-2.exe 4", "16 v1 102 badge", "32 App-1.dmg 102"])
    app.defaults.set(false, forKey: "separateFiles")
    #expect(try rows() == mixed)
}

@MainActor @Test func theNewestReleaseAlwaysShowsAndOlderOnesWithoutDownloadsAreHidden() throws {
    let app = appWithHistory()
    func rows() throws -> [String] {
        let menu = NSMenu()
        app.menuNeedsUpdate(menu)
        let submenu = try #require(menu.items.first { $0.title == "app" }?.submenu)
        app.menuNeedsUpdate(submenu)
        return submenu.items.compactMap { $0.view as? CountRow }.map { "\($0.name) \($0.top)\($0.badge ? " badge" : "")" }
    }
    let v4 = release(4, "v4", asset(4, "App-4.dmg", 0)), v2 = release(2, "v2", asset(2, "App-2.dmg", 0))
    app.apply(.success(["app": [v4, release(3, "v3", asset(3, "App-3.dmg", 7)), v2, release(1, "v1", asset(1, "App-1.dmg", 11))]]))
    #expect(try rows() == ["v4 0", "v3 7", "v1 11 badge"])
    app.defaults.set(false, forKey: "hideUndownloaded")
    #expect(try rows() == ["v4 0", "v3 7", "v2 0", "v1 11 badge"])
    // A project's first release, before anyone has downloaded it.
    app.apply(.success(["app": [v2]]))
    #expect(try rows() == ["v2 0"])
}

/// Growing while it opens moves the page up, under the toolbar.
@MainActor @Test(arguments: SettingsTab.allCases) func settingsOpensAtItsPagesSize(tab: SettingsTab) throws {
    let suite = "tallynn-test-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let app = AppDelegate(defaults: defaults, folder: .temporaryDirectory.appending(path: suite))
    defer { try? FileManager.default.removeItem(at: app.folder) }
    let window = app.makeSettings(tab, SettingsModel(app: app))
    let page = try #require((window.contentViewController as? NSTabViewController)?.tabViewItems[tab.rawValue].viewController)
    let size = try #require(window.contentView?.frame.size)
    #expect(size.width == page.preferredContentSize.width)
    #expect(abs(size.height - page.preferredContentSize.height) < 2)  // a page's can end in half a point, a window's can't
}
