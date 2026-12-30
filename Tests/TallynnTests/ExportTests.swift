import Foundation
import Testing
@testable import Tallynn

/// z/app from the 1st: a version before's day, a release seen on the 2nd, looked at on the 3rd, then only on the 6th, and
/// on the 8th without anything new.
@MainActor private func sample() throws -> Store {
    let store = try Store(in: nil, old: ["z/app": ["2026-12-01": 40]])
    var last: Date?
    for (day, dmg, zip) in [("2026-12-02", 100, 10), ("2026-12-03", 104, 10), ("2026-12-06", 110, 10), ("2026-12-07", 108, 10), ("2026-12-08", 108, 10)] {
        let files = release(1, "v1.2.0", asset(1, "App, \"final\".dmg", dmg), asset(2, "App.zip", zip))
        try store.record([.init(project: "z/app", releases: [files], previous: [])], last: last, at: date(day), calendar: utc)
        last = date(day)
    }
    return store
}

@MainActor private func export(_ store: Store, _ projects: [String], _ format: ExportFormat, over old: String? = nil) async throws -> String {
    let folder = temporaryFolder(), url = folder.appending(path: "out.\(format)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    if let old { try Data(old.utf8).write(to: url) }
    try await store.export(projects, as: format, to: url, at: date("2026-12-08"))
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["out.\(format)"])
    return try String(contentsOf: url, encoding: .utf8)
}

@MainActor @Test func csvHasEveryObservation() async throws {
    let text = try await export(sample(), ["z/app"], .csv)
    #expect(
        text.components(separatedBy: "\r\n") == [
            "repository,release,version,asset,day,download_count,new_downloads,observed_at,previous_observed_at,source",
            "z/app,,,,2026-12-01,,40,,,repository_only",
            "z/app,,,,2026-12-08,,0,,,observed",
            "z/app,v1.2.0,1.2.0,\"App, \"\"final\"\".dmg\",2026-12-02,100,0,2026-12-02T12:00:00Z,,observed",
            "z/app,v1.2.0,1.2.0,App.zip,2026-12-02,10,0,2026-12-02T12:00:00Z,,observed",
            "z/app,v1.2.0,1.2.0,\"App, \"\"final\"\".dmg\",2026-12-03,104,4,2026-12-03T12:00:00Z,2026-12-02T12:00:00Z,observed",
            "z/app,v1.2.0,1.2.0,\"App, \"\"final\"\".dmg\",2026-12-06,110,6,2026-12-06T12:00:00Z,2026-12-03T12:00:00Z,reconstructed",
            "z/app,v1.2.0,1.2.0,\"App, \"\"final\"\".dmg\",2026-12-07,108,0,2026-12-07T12:00:00Z,,observed",
            "",
        ])
}

@MainActor @Test func jsonHasTheSameAndSaysWhatTheSourcesMean() async throws {
    let text = try await export(sample(), ["z/app"], .json, over: "an earlier, much longer file that is replaced as a whole")
    let json = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    #expect(Set(json.keys) == ["exported_at", "sources", "downloads"])
    #expect(json["exported_at"] as? String == "2026-12-08T12:00:00Z")
    #expect(Set(try #require(json["sources"] as? [String: String]).keys) == ["observed", "reconstructed", "repository_only"])
    let rows = try #require(json["downloads"] as? [[String: Any]])
    #expect(rows.count == 7)
    #expect(rows[0]["release"] == nil && rows[0]["new_downloads"] as? Int == 40)
    #expect(rows[2]["asset"] as? String == "App, \"final\".dmg" && rows[2]["download_count"] as? Int == 100)
    #expect(rows[5]["source"] as? String == "reconstructed" && rows[5]["previous_observed_at"] as? String == "2026-12-03T12:00:00Z")
}

@MainActor @Test func onlyTheChosenProjectsAreExported() async throws {
    let store = try sample()
    try store.record([.init(project: "z/other", releases: [release(5, "v1", asset(5, "a.zip", 3))], previous: [])], last: nil, at: date("2026-12-02"), calendar: utc)
    #expect(try await export(store, ["z/app"], .csv).contains("z/other") == false)
    #expect(try await export(store, ["z/app", "z/other"], .csv).components(separatedBy: "\r\n").count == 10)
    #expect(try await export(store, ["unknown/one"], .csv).components(separatedBy: "\r\n").count == 2)
    #expect(try await JSONSerialization.jsonObject(with: Data(export(store, [], .json).utf8)) is [String: Any])
}

@MainActor @Test func aFailedExportLeavesTheFileThatWasThere() async throws {
    let folder = temporaryFolder()
    await #expect(throws: (any Error).self) { try await sample().export(["z/app"], as: .csv, to: folder.appending(path: "missing/out.csv")) }
    #expect(!FileManager.default.fileExists(atPath: folder.path))
}

@Test func aFieldThatLooksLikeAFormulaStaysText() {
    #expect(csvField("=cmd|'/C'!A0") == "'=cmd|'/C'!A0")
    #expect(csvField("@SUM(1+1)") == "'@SUM(1+1)" && csvField("app@1.0") == "app@1.0")
    #expect(csvField("\t=1+1") == "'\t=1+1" && csvField("\r=1+1") == "\"'\r=1+1\"" && csvField("\r\n=1+1") == "\"'\r\n=1+1\"")
    #expect(csvField("a\nb") == "\"a\nb\"" && csvField("a\r\nb") == "\"a\r\nb\"" && csvField("App.dmg") == "App.dmg")
}

@MainActor @Test func theAppGoesOnWhileItExports() async throws {
    let settings = SettingsModel(app: appWithHistory()), folder = temporaryFolder(), url = folder.appending(path: "out.json")
    settings.app.store = try Store(in: nil, old: ["z/app": Dictionary(uniqueKeysWithValues: (0..<20000).map { ("2026-\($0)", 1) })])
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    var exported = false, turns = 0
    let export = Task {
        defer { exported = true }
        try await settings.export(["z/app"], as: .json, to: url)
    }
    while !exported {
        turns += settings.exporting ? 1 : 0
        // A refresh that comes in between isn't held up, nor in the file.
        if turns == 1 { try settings.app.store.look([release(1, "v1", asset(1, "App.dmg", 1))], at: "2026-12-30") }
        await Task.yield()
    }
    try await export.value
    #expect(turns > 0 && !settings.exporting)
    #expect(try String(contentsOf: url, encoding: .utf8).components(separatedBy: "\n").count == 20003)
    await #expect(throws: (any Error).self) { try await settings.export(["z/app"], as: .csv, to: folder.appending(path: "missing/out.csv")) }
    #expect(!settings.exporting)
}

@MainActor @Test func everyRecordedRepositoryCanBeExported() throws {
    let app = appWithHistory()
    app.apply(.success(["app": [release(1, "v1", asset(1, "App.dmg", 102))]]))
    app.setGoals([5], of: "z/never-counted")
    app.show("app", false)
    app.show("cli/cli", false)
    #expect(ExportOptions(app: app).projects.map(\.shown) == ["app", "cli/cli"])
    app.disconnect(.signedOut)
    #expect(ExportOptions(app: app).chosen == ["z/app", "cli/cli"])
}
