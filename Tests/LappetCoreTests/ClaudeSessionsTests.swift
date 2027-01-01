import XCTest
@testable import LappetCore

final class ClaudeSessionsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func reported(_ id: String, _ status: String, waitingFor: String? = nil) -> ClaudeSessions.Reported {
        ClaudeSessions.Reported(sessionId: id, pid: 1, name: id, cwd: "/tmp/\(id)", status: status, waitingFor: waitingFor)
    }

    private func merge(_ old: [ClaudeSessions.Session], _ unseen: Set<String> = [], _ list: [ClaudeSessions.Reported],
                       first: Bool = false, after seconds: TimeInterval = 0)
        -> (sessions: [ClaudeSessions.Session], unseen: Set<String>) {
        ClaudeSessions.merge(old: old, unseen: unseen, reported: list, firstLoad: first, at: now.addingTimeInterval(seconds))
    }

    func testParsesTheDocumentedListAndToleratesUnknownFields() throws {
        let json = """
        [{"pid":12,"cwd":"/Users/sam/code/example-api","kind":"interactive","startedAt":1,"sessionId":"a",
          "name":"Example","status":"waiting","waitingFor":"permission prompt","somethingNew":{"x":1}},
         {"id":"b1","cwd":"/tmp/b","kind":"background","startedAt":1,"state":"working"},
         {"id":"b2","cwd":"/tmp/c","kind":"background","startedAt":1,"state":"blocked","status":"idle"}]
        """
        let list = try XCTUnwrap(ClaudeSessions.parse(Data(json.utf8)))
        XCTAssertEqual(list.map(\.mapped), [.waiting, .working, .waiting])
        let sessions = merge([], [], list, first: true).sessions
        XCTAssertEqual(sessions.first { $0.id == "a" }?.folder, "example-api")
        XCTAssertEqual(sessions.first { $0.id == "b1" }?.name, "b", "no name: the folder stands in")
        XCTAssertNil(ClaudeSessions.parse(Data("error".utf8)))
    }

    func testWaitingIsNewsOnceAndUntilItChanges() {
        var state = merge([], [], [reported("a", "waiting"), reported("b", "idle")], first: true)
        XCTAssertEqual(state.unseen, ["a"])
        // Seen, still waiting: not news again.
        state = merge(state.sessions, [], [reported("a", "waiting"), reported("b", "idle")], after: 5)
        XCTAssertEqual(state.unseen, [])
        // Answered: no longer news even if it was never looked at.
        state = merge(state.sessions, ["a"], [reported("a", "busy"), reported("b", "idle")], after: 10)
        XCTAssertEqual(state.unseen, [])
    }

    func testOnlyALongTurnIsAnnouncedAsFinished() {
        let started = merge([], [], [reported("short", "busy"), reported("long", "busy")]).sessions
        let short = merge(started, [], [reported("short", "idle"), reported("long", "busy")], after: 5)
        XCTAssertEqual(short.sessions.first { $0.id == "short" }?.status, .idle)
        let long = merge(short.sessions, [], [reported("short", "idle"), reported("long", "idle")], after: 60)
        XCTAssertEqual(long.sessions.first?.id, "long")
        XCTAssertEqual(long.sessions.first?.status, .finished)
        XCTAssertEqual(long.unseen, ["long"])
        // It stays finished until it works again or you look.
        XCTAssertEqual(merge(long.sessions, [], [reported("long", "idle")], after: 90).sessions.first?.status, .finished)
        XCTAssertEqual(merge(long.sessions, [], [reported("long", "busy")], after: 90).sessions.first?.status, .working)
    }

    func testAnEndedSessionDisappears() {
        let state = merge([], [], [reported("a", "waiting")], first: true)
        let after = merge(state.sessions, state.unseen, [], after: 5)
        XCTAssertTrue(after.sessions.isEmpty)
        XCTAssertTrue(after.unseen.isEmpty)
    }

    func testWaitingIsAnnouncedBeforeFinishedAndFinishedLeaves() throws {
        func session(_ id: String, _ status: ClaudeSessions.Status) -> ClaudeSessions.Session {
            ClaudeSessions.Session(id: id, name: id, folder: id, status: status, since: now)
        }
        let all = [session("f", .finished), session("w", .waiting), session("w2", .waiting)]
        let first = try XCTUnwrap(ClaudeSessions.announcement(sessions: all, unseen: ["f", "w", "w2"], at: now))
        XCTAssertEqual(first.session.status, .waiting)
        XCTAssertEqual(first.others, 1)
        XCTAssertEqual(ClaudeSessions.announcement(sessions: all, unseen: ["f"], at: now)?.session.id, "f")
        XCTAssertNil(ClaudeSessions.announcement(sessions: all, unseen: ["f"], at: now.addingTimeInterval(13)))
        XCTAssertNil(ClaudeSessions.announcement(sessions: all, unseen: [], at: now))
    }

    func testAgeIsShort() {
        XCTAssertEqual(sessionAge(now, now: now.addingTimeInterval(20)), "just now")
        XCTAssertEqual(sessionAge(now, now: now.addingTimeInterval(4 * 60)), "4 min")
        XCTAssertEqual(sessionAge(now, now: now.addingTimeInterval(95 * 60)), "1 h")
    }

    func testKeepAwakeLetsGoOnLowBatteryOnly() {
        XCTAssertTrue(KeepAwake.shouldLetGo(hasBattery: true, onAC: false, percent: 20))
        XCTAssertFalse(KeepAwake.shouldLetGo(hasBattery: true, onAC: true, percent: 10))
        XCTAssertFalse(KeepAwake.shouldLetGo(hasBattery: true, onAC: false, percent: 21))
        XCTAssertFalse(KeepAwake.shouldLetGo(hasBattery: false, onAC: false, percent: 0))
    }
}
