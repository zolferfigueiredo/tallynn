import Foundation

/// Downloads by repository name.
typealias Counts = [String: Int]

nonisolated struct Change: Equatable, Sendable {
    let repo: String
    let tag: String
    let old: Int
    let new: Int
}

/// One release's downloads.
nonisolated struct Release: Codable, Equatable, Sendable {
    let tag: String
    let downloads: Int
    var published: Date?
}

/// A project file people download: any asset but checksums, signatures and the metadata updaters fetch
/// (electron-builder's latest-mac.yml and .blockmap, Sparkle's appcast). Left out rather than picked, as plain
/// binaries (tool-v1.2.3-linux-amd64) have no extension to pick them by.
nonisolated func counted(_ name: String) -> Bool {
    let name = name.lowercased()
    let skipped = [
        ".sha1", ".sha256", ".sha512", ".md5", ".sig", ".asc", ".minisig", ".pem", ".crt",
        ".txt", ".md", ".json", ".jsonl", ".yml", ".yaml", ".xml", ".blockmap", ".sbom", ".spdx",
    ]
    return !skipped.contains { name.hasSuffix($0) } && !name.contains("checksum") && !name.contains("sha256sums")
}

/// GitHub lists drafts to those who can push. Only they can download one, and it can carry a published release's tag.
nonisolated func published(_ releases: [GitHubRelease]) -> [GitHubRelease] { releases.filter { $0.draft != true } }

/// Each release's downloads, in GitHub's order (newest first). A release whose assets are all left out stays, with 0.
nonisolated func releaseDownloads(_ releases: [GitHubRelease]) -> [Release] {
    releases.map { release in
        Release(
            tag: release.tagName, downloads: release.assets.filter { counted($0.name) }.reduce(0) { $0 + $1.downloadCount },
            published: release.publishedAt)
    }
}

/// Each repository's downloads, from its releases.
nonisolated func repoCounts(_ releases: [String: [Release]]) -> Counts {
    releases.mapValues { $0.reduce(0) { $0 + $1.downloads } }
}

/// GitHub sometimes answers a repository's releases with an empty list although it has releases, so an empty answer
/// for one that had some keeps those.
// ponytail: a repository whose releases are all deleted keeps its last count; untick and tick it to clear that.
nonisolated func keepingLast(_ fetched: [String: [Release]], previous: [String: [Release]]) -> [String: [Release]] {
    Dictionary(uniqueKeysWithValues: fetched.map { repo, releases in (repo, releases.isEmpty ? previous[repo] ?? [] : releases) })
}

/// Each repository's most downloaded release, added up.
nonisolated func total(_ releases: [String: [Release]]) -> Int {
    releases.values.reduce(0) { $0 + ($1.map(\.downloads).max() ?? 0) }
}

/// Each release whose downloads changed since the last refresh, newest first within each repository. A repository
/// with no last releases is a baseline: just ticked, or the first refresh after signing in. A release that's new
/// starts from 0, and one no longer counted (pushed out by newer ones, or deleted) isn't a change. Neither is one
/// published before `last`, the last refresh: it's back among the newest because a newer one was deleted.
nonisolated func changes(previous: [String: [Release]]?, fresh: [String: [Release]], since last: Date? = nil) -> [Change] {
    fresh.sorted { $0.key < $1.key }.flatMap { repo, releases -> [Change] in
        guard let before = previous?[repo] else { return [] }
        return releases.compactMap { release in
            let known = before.first { $0.tag == release.tag }
            if known == nil, let last, let published = release.published, !isNew(published, since: last) { return nil }
            let old = known?.downloads ?? 0
            return old == release.downloads ? nil : Change(repo: repo, tag: release.tag, old: old, new: release.downloads)
        }
    }
}

/// Whether something GitHub dates `date` came after the refresh at `last`. The 10 minutes cover a Mac's clock that runs
/// ahead, and GitHub's list lagging behind a release just published.
nonisolated func isNew(_ date: Date, since last: Date) -> Bool { date > last - 600 }

/// "tallynn v0.6.1 +2 (18)", one line per release, with that release's downloads.
nonisolated func notificationBody(_ changes: [Change]) -> String {
    changes.map { "\($0.repo) \($0.tag) \(($0.new - $0.old).formatted(.number.sign(strategy: .always()).locale(.app()))) (\(number($0.new)))" }
        .joined(separator: "\n")
}

/// The shown repositories, alphabetically as Finder sorts names, each with its newest release's downloads and its most
/// downloaded release's.
nonisolated func menuRows(_ releases: [String: [Release]]) -> [(repo: String, latest: Int, top: Int)] {
    releases.sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }
        .map { (repo: $0.key, latest: $0.value.first?.downloads ?? 0, top: $0.value.map(\.downloads).max() ?? 0) }
}

/// The repositories that can be shown: no forks, sorted as Finder sorts names.
nonisolated func sourceRepos(_ repos: [Repo]) -> [Repo] {
    repos.filter { !$0.fork }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
}

/// How many matches Settings shows at once. The rest are only counted, so the window's own scroll stays the only one.
nonisolated let matchLimit = 5

/// The repositories with the typed text in their name: that very name first, then those starting with it, and the
/// followed ones last.
nonisolated func matches(_ typed: String, in repos: [Repo], followed: Set<String>) -> [Repo] {
    let text = (repoPath(typed) ?? typed).trimmingCharacters(in: .whitespaces).lowercased()
    guard !text.isEmpty else { return [] }
    func rank(_ repo: Repo) -> Int? {
        let name = (text.contains("/") ? repo.fullName : repo.name).lowercased()
        guard name.contains(text) else { return nil }
        return name == text ? 0 : followed.contains(repo.name) ? 3 : name.hasPrefix(text) ? 1 : 2
    }
    let ranked = repos.compactMap { repo in rank(repo).map { (repo: repo, rank: $0) } }
    return ranked.sorted { $0.rank == $1.rank ? $0.repo.name.localizedStandardCompare($1.repo.name) == .orderedAscending : $0.rank < $1.rank }.map(\.repo)
}

/// Before repositories could be picked, every one with downloads was shown, so an upgrade starts with those ticked.
nonisolated func migratedShownRepos(_ counts: Counts?) -> [String] {
    (counts ?? [:]).filter { $0.value > 0 }.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
}

/// Added repositories are keyed by "owner/repo", the user's own by their name, which has no "/".
nonisolated func isAdded(_ repo: String) -> Bool { repo.contains("/") }

/// "owner/repo", typed so or pasted as a GitHub link (https://github.com/owner/repo/releases, …/repo.git). nil for
/// anything else, so only a repository's path reaches the API.
nonisolated func repoPath(_ input: String) -> String? {
    var path = input.trimmingCharacters(in: .whitespacesAndNewlines)
    for prefix in ["https://", "http://", "www.", "github.com/"] where path.lowercased().hasPrefix(prefix) {
        path.removeFirst(prefix.count)
    }
    let parts = path.split(whereSeparator: { "/?#".contains($0) }).prefix(2).map(String.init)
    guard parts.count == 2 else { return nil }
    let owner = parts[0], repo = parts[1].hasSuffix(".git") ? String(parts[1].dropLast(4)) : parts[1]
    guard owner.wholeMatch(of: /[A-Za-z0-9-]+/) != nil, repo.wholeMatch(of: /[A-Za-z0-9_.-]+/) != nil,
        !repo.allSatisfy({ $0 == "." })
    else { return nil }
    return "\(owner)/\(repo)"
}

/// A release's page on GitHub, with its files. An own repository is keyed by its name, an added one by "owner/repo".
nonisolated func releasePage(repo: String, login: String?, tag: String) -> URL? {
    guard let path = isAdded(repo) ? repo : login.map({ "\($0)/\(repo)" }),
        let tag = tag.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
    else { return nil }
    return URL(string: "https://github.com/\(path)/releases/tag/\(tag)")
}

/// Signing in as `login` turns the user's own repositories, added as "login/x" while signed out, into "x", so each is
/// listed and counted once. A ticked one stays ticked under its own name.
nonisolated func mergingOwn(added: [String], shown: Set<String>, login: String) -> (added: [String], shown: Set<String>) {
    let prefix = login.lowercased() + "/"
    let own = added.filter { $0.lowercased().hasPrefix(prefix) }
    var shown = shown
    for repo in own where shown.remove(repo) != nil { shown.insert(String(repo.dropFirst(prefix.count))) }
    return (added.filter { !own.contains($0) }, shown)
}
