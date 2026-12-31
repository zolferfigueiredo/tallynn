import Foundation
import Testing
@testable import Tallynn

/// Stands in for stats.zolfer.com.
private actor Server {
    var online = true
    var got: [UsageMessage] = []
    func take(_ message: UsageMessage) -> Bool {
        if online { got.append(message) }
        return online
    }
    func set(online: Bool) { self.online = online }
}

private let start = Date(timeIntervalSince1970: 1_798_700_400)  // Thursday, 2026-12-31 07:00 UTC
private let hour = 3600.0, day = 86400.0, week = 7 * day

@MainActor private struct Copy {
    let app = AppDelegate(defaults: temporaryDefaults(), folder: temporaryFolder())
    let server = Server()
    func check(_ version: String = "1.0.0", after time: Double) async {
        await app.reportUsage(version: version, now: start + time) { [server] in await server.take($0) }
    }
    var events: [String] { get async { await server.got.map(\.event) } }
}

@MainActor @Test func theFirstLaunchIsReportedOnceAfterAnHour() async {
    let copy = Copy()
    #expect(copy.app.sendsUsageData)  // on by default
    await copy.check(after: 0)
    await copy.check(after: hour - 1)
    #expect(await copy.events == [])
    #expect(copy.app.defaults.string(forKey: "usageID") == nil)
    await copy.check(after: hour)
    await copy.check(after: 2 * hour)
    #expect(await copy.events == ["installed"])
}

@MainActor @Test func laterLaunchesAreReportedOnceAWeekUnderTheSameID() async {
    let copy = Copy()
    // The rest of that week, over New Year: nothing more.
    for time in [0, hour, day, 3 * day + 16 * hour] { await copy.check(after: time) }
    #expect(await copy.events == ["installed"])
    // Monday at 00:00 UTC starts the next one.
    for time in [3 * day + 17 * hour, 5 * day, week, 2 * week] { await copy.check(after: time) }
    #expect(await copy.events == ["installed", "active", "active"])
    #expect(await Set(copy.server.got.map(\.id)).count == 1)
}

@MainActor @Test func aNewVersionIsReportedOnceAndKeepsTheID() async {
    let copy = Copy()
    for time in [0, hour] { await copy.check(after: time) }
    for time in [2 * hour, 3 * hour] { await copy.check("1.1.0", after: time) }
    let got = await copy.server.got
    #expect(got.map(\.event) == ["installed", "updated"])
    #expect(got.last?.version == "1.1.0" && got.last?.previous == "1.0.0" && got.last?.id == got.first?.id)
    await copy.check("1.1.0", after: week)
    #expect(await copy.events.last == "active")
}

@MainActor @Test func offSendsNothingAndForgetsTheID() async {
    let copy = Copy()
    copy.app.setUsageData(false)
    for time in [0, hour, day] { await copy.check(after: time) }
    await copy.check("1.1.0", after: 2 * day)
    #expect(await copy.events == [])
    #expect(copy.app.defaults.string(forKey: "usageID") == nil)

    copy.app.setUsageData(true)
    for time in [2 * day, 2 * day + hour] { await copy.check(after: time) }
    let first = await copy.server.got.first?.id
    copy.app.setUsageData(false)
    copy.app.setUsageData(true)
    await copy.check(after: 3 * day)
    #expect(await copy.events == ["installed", "installed"])
    #expect(await copy.server.got.last?.id != first)
}

@MainActor @Test func turnedOffWhileSendingStaysForgotten() async {
    let copy = Copy()
    await copy.check(after: 0)
    let app = copy.app
    await app.reportUsage(version: "1.0.0", now: start + hour) { _ in
        await app.setUsageData(false); return true
    }
    #expect(app.defaults.string(forKey: "usageID") == nil && app.defaults.string(forKey: "usageVersion") == nil)
}

@MainActor @Test func offlineItTriesAgainLaterAndLosesNothing() async {
    let copy = Copy()
    await copy.server.set(online: false)
    for time in [0, hour, 2 * hour] { await copy.check(after: time) }
    #expect(copy.app.defaults.string(forKey: "usageVersion") == nil)
    await copy.server.set(online: true)
    await copy.check(after: 3 * hour)
    await copy.server.set(online: false)
    await copy.check("1.1.0", after: 4 * hour)
    await copy.server.set(online: true)
    await copy.check("1.1.0", after: 5 * hour)
    let got = await copy.server.got
    #expect(got.map(\.event) == ["installed", "updated"] && got.last?.previous == "1.0.0")
}

@Test func aMessageHoldsOnlyWhatSettingsSays() {
    let body = UsageMessage(event: "updated", id: "1", version: "1.1.0", previous: "1.0.0").body
    let fields = body.split(separator: "&").map { $0.split(separator: "=")[0] }
    #expect(fields == ["app", "event", "id", "version", "previous", "os", "os_version", "arch"])
    #expect(!body.contains(NSUserName()) && !body.contains(ProcessInfo.processInfo.hostName))
}

@Test func aTestBuildSendsNothing() async {
    guard ProcessInfo.processInfo.environment["STATS_URL"] == nil else { return }
    #expect(await sendUsage(UsageMessage(event: "active", id: UUID().uuidString, version: "0.0.0")) == false)
}

/// Against the real server's code: `STATS_URL=http://127.0.0.1:8029/ swift test --filter theServerKeepsIt`, with
/// the stats project's run.sh running.
@Test(.enabled(if: ProcessInfo.processInfo.environment["STATS_URL"] != nil)) func theServerKeepsIt() async {
    let id = UUID().uuidString.lowercased()
    #expect(await sendUsage(UsageMessage(event: "installed", id: id, version: "0.9.1-beta.2")))
    #expect(await sendUsage(UsageMessage(event: "updated", id: id, version: "0.9.1-beta.3", previous: "0.9.1-beta.2")))
    #expect(await sendUsage(UsageMessage(event: "active", id: id, version: "not a version")) == false)
}
