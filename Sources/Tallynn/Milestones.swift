import SwiftUI

/// Downloads a project, or one of its files across versions, got to.
nonisolated struct Milestone: Equatable {
    let project: String
    /// nil for the whole project.
    let file: String?
    let goal: Int
}

/// "theej reached 1,000 downloads", a line for each project or file, with the highest it got to at once.
nonisolated func milestoneBody(_ reached: [Milestone], in language: Language = .current) -> String {
    let highest = Dictionary(grouping: reached) { [$0.project, $0.file ?? ""] }.values.compactMap { $0.max { $0.goal < $1.goal } }
    return highest.sorted { ($0.project, $0.file ?? "") < ($1.project, $1.file ?? "") }
        .map { tr("milestone_reached", ["name": [$0.project, $0.file].compactMap { $0 }.joined(separator: " · "), "n": number($0.goal, in: language)], in: language) }
        .joined(separator: "\n")
}

/// A milestone typed in Settings: a whole number of downloads, grouped or not. nil for anything else.
nonisolated func milestoneGoal(_ text: String) -> Int? {
    let digits = text.filter { !$0.isWhitespace && !".,'’".contains($0) }
    guard let goal = Int(digits), (1...1_000_000_000).contains(goal) else { return nil }
    return goal
}

extension AppDelegate {
    static let usualGoals = [100, 500, 1000, 5000, 10000]

    func goals(of project: String) -> [Int] { (defaults.dictionary(forKey: "milestones") as? [String: [Int]])?[project] ?? Self.usualGoals }

    /// One already passed is noted at once, so it's never announced.
    func setGoals(_ goals: [Int], of project: String) {
        var all = defaults.dictionary(forKey: "milestones") as? [String: [Int]] ?? [:]
        all[project] = Set(goals).sorted()
        defaults.set(all, forKey: "milestones")
        try? store.notePassed(goals, of: project)
        (settingsWindow?.delegate as? SettingsModel)?.historyChanged()
    }

    /// Projects go on under other names, with the milestones set for each, unless its new name has its own. All leave
    /// their old names first, as two may have swapped them.
    func moveGoals(_ moves: [Store.Move]) {
        guard !moves.isEmpty else { return }
        let goals = defaults.dictionary(forKey: "milestones") as? [String: [Int]] ?? [:], left = Set(moves.map(\.from))
        defaults.set(
            goals.filter { !left.contains($0.key) }.merging(moves.compactMap { move in goals[move.from].map { (move.to, $0) } }) { own, _ in own },
            forKey: "milestones")
        let quiet = Set(defaults.stringArray(forKey: "quietMilestones") ?? [])
        defaults.set(quiet.subtracting(left).union(moves.filter { quiet.contains($0.from) }.map(\.to)).sorted(), forKey: "quietMilestones")
    }

    func announcesMilestones(of project: String) -> Bool { defaults.stringArray(forKey: "quietMilestones")?.contains(project) != true }

    func setAnnouncesMilestones(_ on: Bool, of project: String) {
        let quiet = Set(defaults.stringArray(forKey: "quietMilestones") ?? [])
        defaults.set((on ? quiet.subtracting([project]) : quiet.union([project])).sorted(), forKey: "quietMilestones")
        (settingsWindow?.delegate as? SettingsModel)?.historyChanged()
    }

    /// The ones to tell about: projects in Mix, files in Separate. All are noted either way, so switching repeats none.
    func announced(_ reached: [Milestone]) -> [Milestone] {
        reached.filter { ($0.file != nil) == separateFiles && announcesMilestones(of: $0.project) }
            .map { Milestone(project: shortName($0.project), file: $0.file, goal: $0.goal) }
    }
}

/// Settings' Milestones tab: how far a project, or in Separate each of its files, is from the next one, and when it got
/// to the earlier ones.
struct MilestonesView: View {
    let settings: SettingsModel
    @State private var adding = ""

    var body: some View {
        let _ = settings.refreshes
        let app = settings.app
        Form {
            if let repo = settings.project {
                let project = app.fullName(repo)
                let goals = app.goals(of: project)
                Section {
                    ProjectPicker(settings: settings)
                    Toggle(isOn: Binding(get: { app.announcesMilestones(of: project) }, set: { app.setAnnouncesMilestones($0, of: project) })) {
                        Text(tr("milestone_notify"))
                        if !settings.notifications { Text(tr("notifications_off")) }
                    }
                }
                Section {
                    let progress = (try? app.store.progress(of: project)) ?? []
                    let shown = progress.filter { settings.separateFiles ? $0.file != nil : $0.file == nil }
                    if shown.allSatisfy({ $0.downloads == 0 }) {
                        Text(tr("milestones_empty")).foregroundStyle(.secondary)
                    }
                    ForEach(shown.filter { $0.downloads > 0 }, id: \.file) { MilestoneRow(progress: $0, goals: goals) }
                }
                Section {
                    ForEach(goals, id: \.self) { goal in
                        LabeledContent {
                            Button {
                                app.setGoals(goals.filter { $0 != goal }, of: project)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .help(tr("remove"))
                            .accessibilityLabel(tr("remove"))
                        } label: {
                            Text(number(goal)).monospacedDigit()
                        }
                    }
                    HStack(spacing: 8) {
                        TextField(tr("milestone_add"), text: $adding, prompt: Text(tr("milestone_add")))
                            .textFieldStyle(.roundedBorder)
                            .labelsHidden()
                            .onSubmit { add(to: goals, of: project) }
                        Button(tr("add")) { add(to: goals, of: project) }.disabled(milestoneGoal(adding) == nil)
                    }
                } header: {
                    Text(tr("milestones"))
                } footer: {
                    Text(tr("milestones_note")).sectionNote()
                }
            } else {
                Text(tr("milestones_empty")).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .id(settings.language)  // a new language redraws every row, not only those with new numbers
        .toggleStyle(.switch)
        .frame(width: settingsWidth)
        .frame(maxHeight: 640)
    }

    func add(to goals: [Int], of project: String) {
        guard let goal = milestoneGoal(adding) else { return }
        settings.app.setGoals(goals + [goal], of: project)
        adding = ""
    }
}

/// Picks the project that Forecast and Milestones show.
struct ProjectPicker: View {
    let settings: SettingsModel

    var body: some View {
        Picker(tr("repository"), selection: Binding(get: { settings.project }, set: { settings.picked = $0 })) {
            ForEach(settings.countedRepos, id: \.self) { Text($0).tag(Optional($0)) }
        }
    }
}

struct MilestoneRow: View {
    let progress: Store.Progress
    let goals: [Int]

    var body: some View {
        let next = goals.first { $0 > progress.downloads }
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(progress.file ?? tr("all_files")).lineLimit(1).truncationMode(.middle)
                    if let file = progress.file { Text(FileKind(file).label()).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Text(number(progress.downloads)).font(.headline).monospacedDigit()
            }
            if let next {
                ProgressView(value: Double(progress.downloads), total: Double(next))
                    .accessibilityLabel(tr("milestone_next", ["n": number(next)]))
                HStack {
                    Text(tr("milestone_next", ["n": number(next)]))
                    Spacer()
                    Text(tr("milestone_left", ["n": number(next - progress.downloads)]))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            } else if !goals.isEmpty {
                Text(tr("milestones_all")).font(.caption).foregroundStyle(.secondary)
            }
            ForEach(progress.reached.reversed(), id: \.goal) { reached in
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                    Text(number(reached.goal)).monospacedDigit()
                    Spacer()
                    Text(reached.date.map { $0.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, locale: .app())) } ?? tr("milestone_before")).foregroundStyle(.secondary)
                }
                .font(.caption)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 4)
    }
}
