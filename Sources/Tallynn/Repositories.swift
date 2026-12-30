import AppKit
import SwiftUI

/// Settings' Repositories tab: a field that finds one of the user's own or takes anyone's address, and below it the
/// followed ones.
struct RepositoriesView: View {
    let settings: SettingsModel
    @State private var field = NSSearchField()
    @FocusState private var focused: String?
    @AccessibilityFocusState private var spoken: String?

    var body: some View {
        let _ = settings.refreshes
        let signedIn = settings.signedIn, followed = settings.followed, releases = settings.app.shownReleases
        Form {
            Section {
                HStack(spacing: 8) {
                    SearchField(settings: settings, field: field, prompt: tr(signedIn ? "find_repo" : "add_repo"))
                    if signedIn, settings.repos != nil {
                        Button {
                            settings.loadRepos()
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.borderless)
                        .help(tr("reload"))
                        .accessibilityLabel(tr("reload"))
                    }
                }
                if settings.loadFailed {
                    LabeledContent {
                        Button(tr("try_again")) { settings.loadRepos() }
                    } label: {
                        Label(tr("repos_failed"), systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    }
                } else if settings.repos == nil {
                    waiting(tr("loading_repos"))
                } else if signedIn, settings.repos?.contains(where: { !isAdded($0.name) }) == false {
                    Text(tr("no_repos")).foregroundStyle(.secondary)
                }
            } footer: {
                if !signedIn { Text(tr("own_signed_out")).sectionNote() }
            }
            if !settings.adding.trimmingCharacters(in: .whitespaces).isEmpty { Section { found } }
            Section {
                if followed.isEmpty { Text(tr("following_none")).foregroundStyle(.secondary) }
                ForEach(followed, id: \.name) { repo in
                    LabeledContent {
                        HStack(spacing: 10) {
                            if let downloads = releases?[repo.name]?.map(\.downloads).max() { Text(number(downloads)).monospacedDigit() }
                            button("minus.circle", tr("unfollow"), repo, in: followed) { settings.toggle(repo.name, false) }
                        }
                    } label: {
                        name(repo)
                    }
                }
            } header: {
                HStack(spacing: 6) {
                    Text(tr("following"))
                    if !followed.isEmpty { Text(number(followed.count)).foregroundStyle(.secondary) }
                }
            } footer: {
                if !followed.isEmpty { Text(tr("unfollow_note")).sectionNote() }
            }
        }
        .formStyle(.grouped)
        .id(settings.language)
        .frame(width: settingsWidth, height: 560)  // always the same, or the window would jump with every letter
    }

    @ViewBuilder var found: some View {
        let rows = settings.rows, open = rows.filter { !settings.shown.contains($0.name) }
        ForEach(rows, id: \.name) { repo in
            let address = !settings.found.contains { $0.name == repo.name }
            LabeledContent {
                if settings.shown.contains(repo.name) {
                    Image(systemName: "checkmark").foregroundStyle(.secondary).accessibilityLabel(tr("following"))
                } else if address, settings.addingNow {
                    ProgressView().controlSize(.small)
                } else {
                    button("plus.circle.fill", tr("follow"), repo, in: open) { settings.follow(repo) }.foregroundStyle(.tint)
                }
            } label: {
                name(repo)
                if address, settings.addFailed { Text(tr("add_failed")).foregroundStyle(.red) }
            }
            .background {
                if settings.highlighted == repo.name {
                    RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.2)).padding(.horizontal, -6).padding(.vertical, -5)
                }
            }
        }
        if settings.found.count > matchLimit {
            Text(tr("more_matches", ["n": number(settings.found.count - matchLimit)])).font(.callout).foregroundStyle(.secondary)
        }
        if rows.isEmpty, settings.repos != nil { Text(tr(settings.signedIn ? "no_match" : "add_repo")).foregroundStyle(.secondary) }
    }

    /// A row's plus or minus. It goes with the click, so the keyboard's and VoiceOver's place moves to the next one like
    /// it, else back to the field.
    func button(_ symbol: String, _ label: String, _ repo: Repo, in rows: [Repo], _ act: @escaping () -> Void) -> some View {
        let id = symbol + repo.name
        return Button {
            let next = neighbor(of: repo.name, in: rows.map(\.name)).map { symbol + $0 }
            let here = (keyboard: focused == id, voice: spoken == id)
            act()
            if here.keyboard { focused = next }
            if here.voice { spoken = next }
            if next == nil, here.keyboard || here.voice { field.window?.makeFirstResponder(field) }
        } label: {
            Image(systemName: symbol).imageScale(.large)
        }
        .buttonStyle(.borderless)
        .focused($focused, equals: id)
        .accessibilityFocused($spoken, equals: id)
        .help(label)
        .accessibilityLabel("\(label), \(repo.name)")
    }

    /// An added repository's owner is dimmed, so its own name reads first, as in the menu.
    func name(_ repo: Repo) -> some View {
        HStack(spacing: 0) {
            if isAdded(repo.name), let slash = repo.name.firstIndex(of: "/") {
                Text(repo.name[...slash]).foregroundStyle(.secondary)
                Text(repo.name[repo.name.index(after: slash)...])
            } else {
                Text(repo.name)
            }
            if repo.private {
                Image(systemName: "lock.fill")
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 5)
                    .accessibilityLabel(tr("private"))
            }
        }
        .lineLimit(1)
        .truncationMode(.middle)
    }
}

/// The one after it, or before it when it's the last.
nonisolated func neighbor(of name: String, in names: [String]) -> String? {
    guard let index = names.firstIndex(of: name) else { return nil }
    return index + 1 < names.count ? names[index + 1] : index > 0 ? names[index - 1] : nil
}

/// macOS's own search field, with its magnifier and clear button. The arrow keys and Return go to the matches below it.
struct SearchField: NSViewRepresentable {
    let settings: SettingsModel
    let field: NSSearchField
    let prompt: String

    func makeNSView(context: Context) -> NSSearchField {
        field.delegate = context.coordinator
        // The clear button only sends the action.
        field.target = context.coordinator
        field.action = #selector(Coordinator.changed)
        field.sendsSearchStringImmediately = true
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        if field.stringValue != settings.adding { field.stringValue = settings.adding }
        field.placeholderString = prompt
        field.setAccessibilityLabel(prompt)
    }

    func makeCoordinator() -> Coordinator { Coordinator(settings) }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        let settings: SettingsModel
        init(_ settings: SettingsModel) { self.settings = settings }

        @objc func changed(_ field: NSSearchField) { settings.typed(field.stringValue) }

        func controlTextDidChange(_ note: Notification) {
            if let field = note.object as? NSSearchField { changed(field) }
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveDown): settings.highlight(1)
            case #selector(NSResponder.moveUp): settings.highlight(-1)
            case #selector(NSResponder.insertNewline): settings.followTyped()
            default: return false
            }
            return true
        }
    }
}
