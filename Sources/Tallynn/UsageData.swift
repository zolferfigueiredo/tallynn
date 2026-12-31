import Foundation

/// What Tallynn tells stats.zolfer.com to count the copies in use: that this one was installed, updated or used this week.
/// Settings, the README and the website say this is all that's sent, so change them with it.
nonisolated struct UsageMessage: Equatable {
    let event: String
    let id: String
    let version: String
    var previous: String?

    var body: String {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        #if arch(arm64)
            let arch = "arm64"
        #else
            let arch = "x64"
        #endif
        return "app=tallynn&event=\(event)&id=\(id)&version=\(version)" + (previous.map { "&previous=\($0)" } ?? "")
            + "&os=mac&os_version=\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)&arch=\(arch)"
    }
}

/// A debug build (run.sh, the tests) sends nothing, unless STATS_URL names a server to try it on.
private nonisolated let usageURL: URL? = {
    #if DEBUG
        ProcessInfo.processInfo.environment["STATS_URL"].flatMap { URL(string: $0) }
    #else
        URL(string: "https://stats.zolfer.com/")
    #endif
}()

/// True once the server has it. Offline or refused, it's simply due again at the next hourly check.
@concurrent nonisolated func sendUsage(_ message: UsageMessage) async -> Bool {
    guard let usageURL else { return false }
    var request = URLRequest(url: usageURL, timeoutInterval: 15)
    request.httpMethod = "POST"
    request.httpBody = Data(message.body.utf8)
    let response = try? await URLSession(configuration: .ephemeral).data(for: request).1
    return (response as? HTTPURLResponse)?.statusCode == 204
}

extension AppDelegate {
    var sendsUsageData: Bool { defaults.object(forKey: "usageData") as? Bool ?? true }

    /// Off also forgets the ID, so a copy turned on again can't be told to be the same one.
    func setUsageData(_ on: Bool) {
        defaults.set(on, forKey: "usageData")
        if !on { for key in ["usageID", "usageVersion", "usageWeek"] { defaults.removeObject(forKey: key) } }
        log.notice("usageData = \(on)")
    }

    /// Sends what's due, if anything: `installed` once, `updated` once per version, else `active` once a week (from Monday, UTC).
    func reportUsage(
        version: String = appVersion, now: Date = .now, send: @Sendable (UsageMessage) async -> Bool = sendUsage
    ) async {
        guard sendsUsageData else { return }
        let since = defaults.object(forKey: "usageSince") as? Date ?? now
        defaults.set(since, forKey: "usageSince")
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = .gmt
        let week = calendar.dateInterval(of: .weekOfYear, for: now)?.start
        let reported = defaults.string(forKey: "usageVersion")
        let event: String
        switch reported {
        case nil:
            // An hour to turn it off before anything is sent. Either way round, in case the clock was wrong.
            guard abs(now.timeIntervalSince(since)) >= 3600 else { return }
            event = "installed"
        case version: event = "active"
        default: event = "updated"
        }
        guard event != "active" || defaults.object(forKey: "usageWeek") as? Date != week else { return }
        let id = defaults.string(forKey: "usageID") ?? UUID().uuidString.lowercased()
        defaults.set(id, forKey: "usageID")
        let sent = await send(UsageMessage(event: event, id: id, version: version, previous: event == "updated" ? reported : nil))
        // Turned off while it was being sent: stay forgotten.
        guard sent, defaults.string(forKey: "usageID") == id else { return }
        defaults.set(version, forKey: "usageVersion")
        defaults.set(week, forKey: "usageWeek")
    }
}
