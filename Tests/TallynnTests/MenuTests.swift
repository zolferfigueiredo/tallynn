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

    let picture = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(row.bounds.width), pixelsHigh: Int(row.bounds.height),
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
