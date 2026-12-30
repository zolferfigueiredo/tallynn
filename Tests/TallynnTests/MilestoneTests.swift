import Foundation
import Testing
@testable import Tallynn

/// Refreshes the app with one project's file counts, and returns what it would have announced about milestones.
@MainActor private func refresh(_ app: AppDelegate, _ releases: GitHubRelease...) -> [String] {
    var news: [String] = []
    app.post = { news += $0.split(separator: "\n").map(String.init).filter { $0.contains("reached") } }
    app.apply(.success(["app": releases]))
    return news
}

private func v1(_ dmg: Int, _ zip: Int = 0) -> GitHubRelease { release(1, "v1", asset(1, "App-1.dmg", dmg), asset(2, "App-1.zip", zip)) }

private func english() { UserDefaults.standard.setVolatileDomain(["language": "en"], forName: UserDefaults.argumentDomain) }

@MainActor @Test func aMilestoneIsAnnouncedOnce() throws {
    english()
    // 0.8.3 left 100 downloads: the first refresh after updating says nothing, though it passes 100 and 500.
    let folder = temporaryFolder(), app = appWithHistory(folder: folder)
    #expect(refresh(app, v1(450, 60)) == [])
    #expect(refresh(app, v1(900, 90)) == [])
    #expect(refresh(app, v1(905, 95)) == ["app reached \(1000.formatted()) downloads"])
    #expect(refresh(app, v1(905, 95)) == [])  // the same counts again
    #expect(refresh(app, v1(700, 95)) == [])  // GitHub lowers a count
    #expect(refresh(app, v1(906, 95)) == [])  // and raises it again
    // Relaunched.
    let again = AppDelegate(defaults: app.defaults, folder: folder)
    #expect(refresh(again, v1(907, 95)) == [])
    // Switched to Separate and back.
    again.defaults.set(true, forKey: "separateFiles")
    #expect(refresh(again, v1(908, 95)) == [])
    #expect(refresh(again, v1(909, 100)) == ["app · App.zip reached 100 downloads"])
    again.defaults.set(false, forKey: "separateFiles")
    #expect(refresh(again, v1(910, 100)) == [])
    #expect(refresh(again, v1(1001, 100)) == [])
    again.defaults.set(true, forKey: "separateFiles")
    #expect(refresh(again, v1(1002, 100)) == [])  // the DMG's 1,000, passed in Mix
}

@MainActor @Test func anotherNumberOfReleasesAnnouncesNothing() throws {
    english()
    let app = appWithHistory()
    #expect(refresh(app, v1(450)) == [])
    // Counting more releases adds old downloads, and passes 500 and 1,000 with them.
    app.clearCounts()  // what setReleaseLimit does before it refreshes
    let old = release(9, "v0", asset(9, "App-0.dmg", 700))
    #expect(refresh(app, v1(451), old) == [])
    #expect(refresh(app, v1(452), old) == [])
    // Counting fewer again takes nothing away.
    app.clearCounts()
    #expect(refresh(app, v1(452)) == [])
    #expect(refresh(app, v1(453)) == [])
    let progress = try app.store.progress(of: "z/app")
    #expect(progress[0].downloads == 1153)
    #expect(progress[0].reached.map(\.goal) == [100, 500, 1000])
    #expect(progress[0].reached.allSatisfy { $0.date == nil })
}

@MainActor @Test func oldReleasesComingBackAnnounceNothing() throws {
    english()
    let app = appWithHistory()
    #expect(refresh(app, v1(90)) == [])
    #expect(refresh(app, v1(90), release(9, "v0", asset(9, "App-0.dmg", 450))) == [])
    #expect(refresh(app, v1(90), release(9, "v0", asset(9, "App-0.dmg", 460))) == [])
    #expect(refresh(app, v1(90, 0), release(9, "v0", asset(9, "App-0.dmg", 410 + 1000))) == ["app reached \(1000.formatted()) downloads"])
}

@MainActor @Test func ownMilestonesPerProject() throws {
    english()
    let app = appWithHistory()
    #expect(refresh(app, v1(120)) == [])
    #expect(app.goals(of: "z/app") == [100, 500, 1000, 5000, 10000])
    app.setGoals([100, 110, 130, 130], of: "z/app")
    #expect(app.goals(of: "z/app") == [100, 110, 130])
    #expect(app.goals(of: "cli/cli") == AppDelegate.usualGoals)
    #expect(refresh(app, v1(125)) == [])  // 110 was passed before it was added
    #expect(refresh(app, v1(131)) == ["app reached 130 downloads"])
    // Taken away and added again.
    app.setGoals([100], of: "z/app")
    app.setGoals([100, 130], of: "z/app")
    #expect(refresh(app, v1(140)) == [])
    let reached = try app.store.progress(of: "z/app")[0].reached
    #expect(reached.map(\.goal) == [100, 110, 130])
    #expect(reached.map { $0.date != nil } == [false, false, true])
    // Quiet for this project, but still noted.
    app.setGoals([100, 130, 150], of: "z/app")
    app.setAnnouncesMilestones(false, of: "z/app")
    #expect(refresh(app, v1(151)) == [])
    app.setAnnouncesMilestones(true, of: "z/app")
    #expect(refresh(app, v1(152)) == [])
    #expect(try app.store.progress(of: "z/app")[0].reached.last?.goal == 150)
}

@MainActor @Test func nothingIsAnnouncedUntilItCanBeSaved() throws {
    english()
    let folder = temporaryFolder(), file = folder.appending(path: Store.file)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data("not a database".utf8).write(to: file)
    let app = appWithHistory(folder: folder)
    #expect(refresh(app, v1(450)) == [])
    #expect(refresh(app, v1(501)) == [])
    try FileManager.default.removeItem(at: file)
    #expect(refresh(app, v1(502)) == ["app reached 500 downloads"])
    #expect(refresh(app, v1(503)) == [])
}

@MainActor @Test func namesThatChangeHandsTakeTheirMilestonesAlong() throws {
    let app = appWithHistory()
    func look(_ apps: [String: Int]) {
        app.defaults.set(Array(apps.keys), forKey: "shownRepos")
        app.apply(.success(Dictionary(uniqueKeysWithValues: apps.map { ($0.key, [release($0.value, "v1", asset($0.value, "App.dmg", 5))]) })))
    }
    look(["o/a": 1, "o/b": 2])
    app.setGoals([111], of: "o/a")
    app.setAnnouncesMilestones(false, of: "o/a")
    app.setGoals([222], of: "o/b")
    look(["o/b": 1, "o/a": 2])
    #expect(app.goals(of: "o/b") == [111] && !app.announcesMilestones(of: "o/b"))
    #expect(app.goals(of: "o/a") == [222] && app.announcesMilestones(of: "o/a"))
    // Another one gets a name whose project isn't shown, and that one's come back with it.
    look(["o/c": 3])
    look(["o/b": 3])
    #expect(app.goals(of: "o/b") == AppDelegate.usualGoals && app.announcesMilestones(of: "o/b"))
    look(["o/b": 3, "o/d": 1])
    #expect(app.goals(of: "o/d") == [111] && !app.announcesMilestones(of: "o/d"))
}

@Test func oneLineEachWithTheHighest() {
    let reached = [
        Milestone(project: "app", file: nil, goal: 100), Milestone(project: "app", file: nil, goal: 500),
        Milestone(project: "app", file: "App.dmg", goal: 100),
    ]
    #expect(milestoneBody(reached, in: .en) == "app reached 500 downloads\napp · App.dmg reached 100 downloads")
    #expect(milestoneBody([], in: .en) == "")
}

@Test func aMilestoneIsAWholeNumber() {
    #expect(milestoneGoal("2500") == 2500)
    #expect(milestoneGoal(" 2,500 ") == 2500 && milestoneGoal("2.500") == 2500 && milestoneGoal("2 500") == 2500)
    for wrong in ["", "0", "-5", "many", "99999999999999999999"] { #expect(milestoneGoal(wrong) == nil) }
}
