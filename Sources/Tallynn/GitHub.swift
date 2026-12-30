import Foundation

nonisolated enum Problem: Error, Sendable {
    case notFound  // no GitHub CLI, which Tallynn signs in through
    case signedOut  // the GitHub CLI has no login, or GitHub no longer accepts it
    case failed  // network, GitHub or rate limit
    case missing  // 404: no such repository, or one this login can't read
}

nonisolated struct Repo: Decodable, Equatable, Sendable {
    let name: String
    let fullName: String
    let `private`: Bool
    let fork: Bool
    var id: Int?
}

nonisolated struct GitHubRelease: Decodable, Sendable {
    nonisolated struct Asset: Decodable, Sendable {
        let id: Int
        let name: String
        let downloadCount: Int
        let createdAt: Date?
    }
    let id: Int
    let tagName: String
    let draft: Bool?
    let publishedAt: Date?
    let assets: [Asset]
    /// Its repository's own id, which GitHub only gives with the user's.
    var repoID: Int?
}

nonisolated private struct User: Decodable { let login: String }

nonisolated func decode<T: Decodable>(_ data: Data) throws -> T {
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(T.self, from: data)
}

/// The next page from a GitHub `Link` header, nil on the last page.
nonisolated func nextPage(_ link: String?) -> URL? {
    for part in (link ?? "").split(separator: ",") where part.contains(#"rel="next""#) {
        guard let start = part.firstIndex(of: "<"), let end = part.firstIndex(of: ">"), start < end else { continue }
        return URL(string: String(part[part.index(after: start)..<end]))
    }
    return nil
}

/// No cache: GitHub allows 60 seconds of caching, which would make Refresh show old counts and write private
/// repositories' data to disk.
nonisolated let session: URLSession = {
    let configuration = URLSessionConfiguration.ephemeral
    configuration.urlCache = nil
    configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
    return URLSession(configuration: configuration)
}()

/// Without a token, GitHub answers about public repositories only, 60 requests an hour from this Mac's address.
@concurrent nonisolated func get(_ url: URL, token: String?) async throws(Problem) -> (Data, HTTPURLResponse) {
    var request = URLRequest(url: url)
    if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
    request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
    request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
    guard let (data, response) = try? await session.data(for: request), let http = response as? HTTPURLResponse else {
        throw .failed
    }
    if http.statusCode == 401 { throw .signedOut }
    if http.statusCode == 404 { throw .missing }
    guard http.statusCode == 200 else { throw .failed }
    return (data, http)
}

/// Every page of a list.
@concurrent nonisolated func getAll<T: Decodable & Sendable>(_ url: URL, token: String?) async throws(Problem) -> [T] {
    var items: [T] = [], next: URL? = url
    while let page = next {
        let (data, response) = try await get(page, token: token)
        guard let batch: [T] = try? decode(data) else { throw .failed }
        items += batch
        next = nextPage(response.value(forHTTPHeaderField: "Link"))
    }
    return items
}

@concurrent nonisolated func fetchLogin(token: String) async throws(Problem) -> String {
    let (data, _) = try await get(URL(string: "https://api.github.com/user")!, token: token)
    guard let user: User = try? decode(data) else { throw .failed }
    return user.login
}

/// The user's own public and private repositories, forks left out.
@concurrent nonisolated func fetchRepos(token: String) async throws(Problem) -> [Repo] {
    sourceRepos(
        try await getAll(
            URL(string: "https://api.github.com/user/repos?affiliation=owner&visibility=all&per_page=100")!,
            token: token))
}

/// Any repository this login can read, or any public one when signed out, by "owner/repo", to add one that isn't the
/// user's own.
@concurrent nonisolated func fetchRepo(_ path: String, token: String?) async throws(Problem) -> Repo {
    let (data, _) = try await get(URL(string: "https://api.github.com/repos/\(path)")!, token: token)
    guard let repo: Repo = try? decode(data) else { throw .failed }
    return repo
}

/// A repository's `limit` newest releases, at most 100: one page, so a long history costs one request too.
@concurrent nonisolated func newestReleases(_ fullName: String, limit: Int, token: String?) async throws(Problem) -> [GitHubRelease] {
    let (data, _) = try await get(URL(string: "https://api.github.com/repos/\(fullName)/releases?per_page=\(limit)")!, token: token)
    guard let releases: [GitHubRelease] = try? decode(data) else { throw .failed }
    return published(releases)
}

/// The shown repositories' releases: the user's own while signed in, and added ones. Any failure fails the whole
/// refresh, so a repository that couldn't be read never looks like a drop; a shown one that was renamed or deleted
/// just isn't listed any more. With them, the user's own ones as listed on the way.
@concurrent nonisolated func fetchReleases(
    token: String?, shown: Set<String>, limit: Int
) async -> (result: Result<[String: [GitHubRelease]], Problem>, own: [Repo]?) {
    var own: [Repo]?
    do {
        var releases: [String: [GitHubRelease]] = [:]
        if let token {
            let listed = try await fetchRepos(token: token)
            own = listed
            for repo in listed where shown.contains(repo.name) {
                releases[repo.name] = try await newestReleases(repo.fullName, limit: limit, token: token).map {
                    var release = $0
                    release.repoID = repo.id
                    return release
                }
            }
        }
        for path in shown where isAdded(path) {
            do {
                releases[path] = try await newestReleases(path, limit: limit, token: token)
            } catch .missing {
                continue
            }
        }
        return (.success(releases), own)
    } catch {
        return (.failure(error), own)
    }
}

// Like ClaudioStat with Claude Code, Tallynn never keeps a credential: the GitHub CLI signs in, stores the token in
// its own keychain item, and hands it over on each refresh.

/// Apps opened from Finder get launchd's PATH, /usr/bin:/bin:/usr/sbin:/sbin, so gh is looked for where the user's
/// shell found it last time, then where its installers put it.
nonisolated func ghPath() -> String? {
    let found = UserDefaults.standard.string(forKey: "ghPath").map { [$0] } ?? []
    return (found + ghLocations(home: NSHomeDirectory())).first(where: FileManager.default.isExecutableFile(atPath:))
}

/// Homebrew on Apple silicon, then on Intel, where GitHub's own installer puts it too; MacPorts; Nix; and a download
/// unpacked into the home folder.
nonisolated func ghLocations(home: String) -> [String] {
    [
        "/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "/run/current-system/sw/bin",
        "/nix/var/nix/profiles/default/bin", "\(home)/.nix-profile/bin", "\(home)/.local/bin", "\(home)/bin",
    ]
    .map { $0 + "/gh" }
}

/// gh's path, asking the user's shell when it's nowhere ghPath looks: installed with mise, asdf or conda, or on a PATH
/// set in .zshrc. What the shell answers is remembered, so ghPath knows it from then on.
@concurrent nonisolated func findGH() async -> String? {
    if let path = ghPath() { return path }
    // The user's login shell, opened as Terminal opens it, so .zprofile and .zshrc both run.
    let shell = getpwuid(getuid())?.pointee.pw_shell.map { String(cString: $0) } ?? "/bin/zsh"
    guard let path = printed(shell, ["-l", "-i", "-c", "command -v gh"]).flatMap(shellAnswer),
        FileManager.default.isExecutableFile(atPath: path)
    else { return nil }
    UserDefaults.standard.set(path, forKey: "ghPath")
    return path
}

/// What a tool printed, or nil when it fails, or is still running after `timeout` seconds and is stopped. It prints into
/// a file, not a pipe, and only the tool itself is waited for: something a shell's startup files leave running in the
/// background would hold a pipe open, and keep a read of it waiting until that ends.
nonisolated func printed(_ tool: String, _ arguments: [String], timeout: Double = 20) -> String? {
    let file = FileManager.default.temporaryDirectory.appending(path: "tallynn-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: file) }
    guard FileManager.default.createFile(atPath: file.path, contents: nil),
        let output = try? FileHandle(forWritingTo: file)
    else { return nil }
    defer { try? output.close() }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: tool)
    process.arguments = arguments
    process.standardInput = FileHandle.nullDevice  // as under launchd, so startup files never wait on a terminal
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return nil }
    let stop = DispatchWorkItem { process.terminate() }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: stop)
    process.waitUntilExit()
    stop.cancel()
    guard process.terminationReason == .exit, process.terminationStatus == 0 else { return nil }
    return try? String(contentsOf: file, encoding: .utf8)
}

/// gh's path in what the shell printed. Its startup files can print too, so it's the last line that is a path to gh;
/// `command -v` answers an alias or a function by name, which isn't one.
nonisolated func shellAnswer(_ output: String) -> String? {
    output.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        .last { $0.hasPrefix("/") && $0.hasSuffix("/gh") }
}

/// gh's output, or nil when it can't start or exits with an error.
@concurrent nonisolated func gh(_ path: String, _ arguments: [String]) async -> String? {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    let output = Pipe()
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch { return nil }
    // A gh that never exits, say waiting on the keychain, would leave every later refresh waiting behind it.
    let stop = DispatchWorkItem { process.terminate() }
    DispatchQueue.global().asyncAfter(deadline: .now() + 20, execute: stop)
    // Read before waiting: a full pipe would block gh from exiting.
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    stop.cancel()
    return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
}

/// The GitHub CLI's current token. `auth token` only reads the local login, so being offline isn't mistaken for
/// being signed out.
@concurrent nonisolated func ghToken(_ path: String) async -> String? {
    let token = await gh(path, ["auth", "token", "--hostname", "github.com"])?.trimmingCharacters(in: .whitespacesAndNewlines)
    return token?.isEmpty == false ? token : nil
}

/// What `gh auth login --web` prints without a terminal: "! One-time code (ABCD-1234) copied to clipboard", then
/// "Open this URL to continue in your web browser: https://github.com/login/device".
nonisolated func loginPrompt(_ line: String) -> (code: String?, url: URL?) {
    let code = line.firstMatch(of: /\(([A-Z0-9]{4}-[A-Z0-9]{4})\)/).map { String($0.1) }
    let url = line.firstMatch(of: /https:\/\/\S+/).flatMap { URL(string: String($0.0)) }
    return (code, url)
}

/// Returns once the process has exited, with its status. Cancelling the task stops it.
nonisolated func exitStatus(_ process: Process) async -> Int32 {
    await withTaskCancellationHandler {
        await withCheckedContinuation { done in
            process.terminationHandler = { done.resume(returning: $0.terminationStatus) }
            do { try process.run() } catch { done.resume(returning: -1) }
        }
    } onCancel: {
        process.terminate()
    }
}
