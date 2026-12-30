import Foundation
import Testing
@testable import Tallynn

/// z/app from the 1st: a version before's day, a release seen on the 2nd, looked at on the 3rd, then only on the 6th.
@MainActor private func sample() throws -> Store {
    let store = try Store(in: nil, old: ["z/app": ["2026-12-01": 40]])
    var last: Date?
    for (day, dmg, zip) in [("2026-12-02", 100, 10), ("2026-12-03", 104, 10), ("2026-12-06", 110, 10), ("2026-12-07", 108, 10)] {
        let files = release(1, "v1.2.0", asset(1, "App, \"final\".dmg", dmg), asset(2, "App.zip", zip))
        try store.record([.init(project: "z/app", releases: [files], previous: [])], last: last, at: date(day), calendar: utc)
        last = date(day)
    }
    return store
}

@MainActor private func export(_ store: Store, _ projects: [String], _ format: ExportFormat, over old: String? = nil) throws -> String {
    let folder = temporaryFolder(), url = folder.appending(path: "out.\(format)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    if let old { try Data(old.utf8).write(to: url) }
    try store.export(projects, as: format, to: url, at: date("2026-12-08"))
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["out.\(format)"])
    return try String(contentsOf: url, encoding: .utf8)
}

@MainActor @Test func csvHasEveryObservation() throws {
    let text = try export(sample(), ["z/app"], .csv)
    #expect(
        text.components(separatedBy: "\r\n") == [
            "repository,release,version,asset,day,download_count,new_downloads,observed_at,previous_observed_at,source",
            "z/app,,,,2026-12-01,,40,,,repository_only",
            "z/app,v1.2.0,1.2.0,\"App, \"\"final\"\".dmg\",2026-12-02,100,0,2026-12-02T12:00:00Z,,observed",
            "z/app,v1.2.0,1.2.0,App.zip,2026-12-02,10,0,2026-12-02T12:00:00Z,,observed",
            "z/app,v1.2.0,1.2.0,\"App, \"\"final\"\".dmg\",2026-12-03,104,4,2026-12-03T12:00:00Z,2026-12-02T12:00:00Z,observed",
            "z/app,v1.2.0,1.2.0,\"App, \"\"final\"\".dmg\",2026-12-06,110,6,2026-12-06T12:00:00Z,2026-12-03T12:00:00Z,reconstructed",
            "z/app,v1.2.0,1.2.0,\"App, \"\"final\"\".dmg\",2026-12-07,108,0,2026-12-07T12:00:00Z,,observed",
            "",
        ])
}

@MainActor @Test func jsonHasTheSameAndSaysWhatTheSourcesMean() throws {
    let text = try export(sample(), ["z/app"], .json, over: "an earlier, much longer file that is replaced as a whole")
    let json = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    #expect(Set(json.keys) == ["exported_at", "sources", "downloads"])
    #expect(json["exported_at"] as? String == "2026-12-08T12:00:00Z")
    #expect(Set(try #require(json["sources"] as? [String: String]).keys) == ["observed", "reconstructed", "repository_only"])
    let rows = try #require(json["downloads"] as? [[String: Any]])
    #expect(rows.count == 6)
    #expect(rows[0]["release"] == nil && rows[0]["new_downloads"] as? Int == 40)
    #expect(rows[1]["asset"] as? String == "App, \"final\".dmg" && rows[1]["download_count"] as? Int == 100)
    #expect(rows[4]["source"] as? String == "reconstructed" && rows[4]["previous_observed_at"] as? String == "2026-12-03T12:00:00Z")
}

@MainActor @Test func onlyTheChosenProjectsAreExported() throws {
    let store = try sample()
    try store.record([.init(project: "z/other", releases: [release(5, "v1", asset(5, "a.zip", 3))], previous: [])], last: nil, at: date("2026-12-02"), calendar: utc)
    #expect(try export(store, ["z/app"], .csv).contains("z/other") == false)
    #expect(try export(store, ["z/app", "z/other"], .csv).components(separatedBy: "\r\n").count == 9)
    #expect(try export(store, ["unknown/one"], .csv).components(separatedBy: "\r\n").count == 2)
    #expect(try JSONSerialization.jsonObject(with: Data(export(store, [], .json).utf8)) is [String: Any])
}

@MainActor @Test func aFailedExportLeavesTheFileThatWasThere() throws {
    let folder = temporaryFolder()
    #expect(throws: (any Error).self) { try sample().export(["z/app"], as: .csv, to: folder.appending(path: "missing/out.csv")) }
    #expect(!FileManager.default.fileExists(atPath: folder.path))
}

@Test func aFieldThatLooksLikeAFormulaStaysText() {
    #expect(csvField("=cmd|'/C'!A0") == "'=cmd|'/C'!A0")
    #expect(csvField("@scope/app@1.0") == "@scope/app@1.0")
    #expect(csvField("a\nb") == "\"a\nb\"" && csvField("a\r\nb") == "\"a\r\nb\"" && csvField("App.dmg") == "App.dmg")
}
