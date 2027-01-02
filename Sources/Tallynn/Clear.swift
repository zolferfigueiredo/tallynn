import AppKit
import SwiftUI

/// What "Clear data…" asks. Both days start as today, so a hasty click takes little.
@Observable final class ClearOptions {
    let projects: [(name: String, shown: String)]
    var project: String { didSet { button?.isEnabled = ready } }
    var from = Date.now { didSet { button?.isEnabled = ready } }
    var to = Date.now { didSet { button?.isEnabled = ready } }
    @ObservationIgnored weak var button: NSButton?
    private let store: Store

    /// nil without anything recorded.
    init?(app: AppDelegate) {
        projects = app.recordedProjects
        guard let first = projects.first else { return nil }
        project = first.name
        store = app.store
    }

    var inOrder: Bool { day(from) <= day(to) }
    var found: (downloads: Int, days: Int) { (try? store.recorded(of: project, from: day(from), to: day(to))) ?? (0, 0) }
    var ready: Bool { inOrder && found.days > 0 }

    var text: String {
        guard inOrder else { return tr("clear_order") }
        let found = found
        return found.days == 0 ? tr("clear_none") : tr("clear_found", ["n": number(found.downloads), "days": number(found.days)])
    }
}

struct ClearOptionsView: View {
    @Bindable var options: ClearOptions

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Form {
                Picker(tr("repository"), selection: $options.project) {
                    ForEach(options.projects, id: \.name) { Text($0.shown).tag($0.name) }
                }
                DatePicker(tr("clear_from"), selection: $options.from, displayedComponents: .date)
                DatePicker(tr("clear_to"), selection: $options.to, displayedComponents: .date)
            }
            // The alert doesn't grow with it.
            Text(options.text)
                .font(.callout)
                .foregroundStyle(options.inOrder ? AnyShapeStyle(.secondary) : AnyShapeStyle(.red))
                .lineLimit(3, reservesSpace: true)
        }
        .environment(\.locale, .app())
        .environment(\.calendar, .days)
        .padding(.leading, inset)
        .frame(width: 296, alignment: .leading)
    }

    /// From macOS 26 on, an alert's title starts this far to the right of what is below it. Before, all of it is centered.
    var inset: CGFloat { if #available(macOS 26, *) { 6 } else { 0 } }
}

extension SettingsModel {
    func clearAlert(_ options: ClearOptions) -> NSAlert {
        let alert = NSAlert(), clear = alert.addButton(withTitle: tr("clear")), cancel = alert.addButton(withTitle: tr("cancel"))
        alert.messageText = tr("clear_title")
        clear.hasDestructiveAction = true
        clear.keyEquivalent = ""  // or Return, which also ends typing a date, would clear
        cancel.keyEquivalent = "\u{1b}"
        options.button = clear
        clear.isEnabled = options.ready
        let choices = NSHostingView(rootView: ClearOptionsView(options: options))
        choices.frame.size = choices.fittingSize
        alert.accessoryView = choices
        return alert
    }

    /// Asks which project and days, and takes them out of the history.
    func clearHistory() {
        guard let window, let options = ClearOptions(app: app) else { return }
        // A sheet, as in a window that is modal for the whole app AppKit drops what is picked in a SwiftUI picker.
        clearAlert(options).beginSheetModal(for: window) { [self] answer in
            guard answer == .alertFirstButtonReturn, options.ready else { return }
            do {
                try app.store.clear(options.project, from: options.from, to: options.to)
                log.notice("cleared \(options.project, privacy: .public) from \(day(options.from), privacy: .public) to \(day(options.to), privacy: .public)")
            } catch {
                log.error("\(options.project, privacy: .public) not cleared: \(String(describing: error), privacy: .public)")
                app.historyFailed = true
            }
            historyChanged()
        }
    }
}
