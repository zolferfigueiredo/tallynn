import AppKit
import SwiftUI
import UniformTypeIdentifiers

nonisolated enum ExportFormat: String, CaseIterable {
    case csv, json

    var type: UTType { self == .csv ? .commaSeparatedText : .json }
}

/// A file's new downloads on a day, or a whole repository's from before files were recorded.
nonisolated struct ExportRow: Encodable, Equatable {
    /// Where the day's number comes from. Nothing estimated is ever exported.
    enum Source: String, Encodable, CaseIterable {
        case observed, reconstructed
        case repositoryOnly = "repository_only"

        var meaning: String {
            switch self {
            case .observed:
                "GitHub's count, and its rise since the refresh before, made the same day or the day before. Without a release, the repository had no new downloads that day. A day without any row wasn't recorded."
            case .reconstructed:
                "GitHub's count, but at least one whole day had no refresh, or the release wasn't counted for a while, so new_downloads may be from any of the days since previous_observed_at."
            case .repositoryOnly: "Recorded by Tallynn 0.8 or earlier, which kept one number a day for the whole repository."
            }
        }
    }

    let repository: String
    var release: String?, version: String?, asset: String?
    let day: String
    var downloadCount: Int?
    let newDownloads: Int
    var observedAt: Date?, previousObservedAt: Date?
    let source: Source

    enum CodingKeys: String, CodingKey, CaseIterable {
        case repository, release, version, asset, day
        case downloadCount = "download_count"
        case newDownloads = "new_downloads"
        case observedAt = "observed_at"
        case previousObservedAt = "previous_observed_at"
        case source
    }

    var csv: String {
        [
            repository, release, version, asset, day, downloadCount.map(String.init), String(newDownloads), observedAt?.formatted(.iso8601),
            previousObservedAt?.formatted(.iso8601), source.rawValue,
        ].map { csvField($0 ?? "") }.joined(separator: ",")
    }
}

/// Quoted when it must be. Repositories, tags and files are named by others, and a spreadsheet would run one that starts
/// like a formula.
nonisolated func csvField(_ text: String) -> String {
    let text = text.unicodeScalars.first.map { "=+-@\t\r\n".unicodeScalars.contains($0) } == true ? "'\(text)" : text
    return text.contains { $0.isNewline || $0 == "," || $0 == "\"" } ? "\"\(text.replacingOccurrences(of: "\"", with: "\"\""))\"" : text
}

nonisolated extension Store {
    /// Writes the projects' recorded days to a file, a row at a time, and puts it in place once it's whole.
    @concurrent func export(_ projects: [String], as format: ExportFormat, to url: URL, at now: Date = .now) async throws {
        let folder = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let part = folder.appending(path: url.lastPathComponent)
        try Data().write(to: part)
        let file = try FileHandle(forWritingTo: part)
        defer { try? file.close() }
        var text = "", first = true
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        func json(_ value: some Encodable) throws -> String { String(decoding: try encoder.encode(value), as: UTF8.self) }

        switch format {
        case .csv: text = ExportRow.CodingKeys.allCases.map(\.rawValue).joined(separator: ",") + "\r\n"
        case .json:
            let sources = Dictionary(uniqueKeysWithValues: ExportRow.Source.allCases.map { ($0.rawValue, $0.meaning) })
            text = "{\"exported_at\":\(try json(now)),\"sources\":\(try json(sources)),\"downloads\":["
        }
        for project in projects {
            try exportRows(of: project) { row in
                switch format {
                case .csv: text += row.csv + "\r\n"
                case .json: text += (first ? "\n" : ",\n") + (try json(row))
                }
                first = false
                if text.utf8.count > 1 << 16 {
                    try file.write(contentsOf: Data(text.utf8))
                    text = ""
                }
            }
        }
        if format == .json { text += "\n]}\n" }
        try file.write(contentsOf: Data(text.utf8))
        try file.close()
        _ = try FileManager.default.replaceItemAt(url, withItemAt: part)
    }
}

/// Export's choices, in the panel that asks where to save.
@Observable final class ExportOptions {
    let projects: [(name: String, shown: String)]
    var format = ExportFormat.csv { didSet { panel?.allowedContentTypes = [format.type] } }
    /// nil for all of them.
    var project: String?
    weak var panel: NSSavePanel?
    var chosen: [String] { project.map { [$0] } ?? projects.map(\.name) }

    init(app: AppDelegate) {
        projects = app.recordedProjects
    }
}

struct ExportOptionsView: View {
    @Bindable var options: ExportOptions

    var body: some View {
        Form {
            Picker(tr("format"), selection: $options.format) {
                ForEach(ExportFormat.allCases, id: \.self) { Text($0.rawValue.uppercased()).tag($0) }
            }
            Picker(tr("repository"), selection: $options.project) {
                Text(tr("all_repositories")).tag(String?.none)
                Divider()
                ForEach(options.projects, id: \.name) { Text($0.shown).tag(Optional($0.name)) }
            }
        }
        .fixedSize()
        .padding(16)
        .frame(maxWidth: .infinity)
    }
}

extension AppDelegate {
    /// Every project with recorded days, by its name in the history and the one to show.
    var recordedProjects: [(name: String, shown: String)] {
        ((try? store.projects()) ?? []).map { ($0, shortName($0)) }.sorted { $0.shown.localizedStandardCompare($1.shown) == .orderedAscending }
    }
}

extension SettingsModel {
    /// Asks what and where to, and writes it.
    func exportHistory() {
        guard let window else { return }
        let options = ExportOptions(app: app), panel = NSSavePanel()
        options.panel = panel
        panel.allowedContentTypes = [options.format.type]
        panel.nameFieldStringValue = "\(tr("export_name")) \(day(.now))"
        let choices = NSHostingView(rootView: ExportOptionsView(options: options))
        choices.frame.size = choices.fittingSize
        panel.accessoryView = choices
        // A sheet for its pickers, as in clearHistory.
        panel.beginSheetModal(for: window) { [self] answer in
            guard answer == .OK, let url = panel.url else { return }
            Task {
                do {
                    try await export(options.chosen, as: options.format, to: url)
                    log.notice("exported as \(options.format.rawValue)")
                } catch {
                    log.error("export: \(String(describing: error))")
                    let alert = NSAlert()
                    alert.messageText = tr("export_failed")
                    alert.informativeText = (error as? StoreError)?.message ?? error.localizedDescription
                    alert.addButton(withTitle: tr("ok"))
                    alert.runModal()
                }
            }
        }
    }

    func export(_ projects: [String], as format: ExportFormat, to url: URL) async throws {
        exporting = true
        defer { exporting = false }
        try await app.store.copy().export(projects, as: format, to: url)
    }
}
