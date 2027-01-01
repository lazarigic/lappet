import XCTest
@testable import LappetCore

final class DashboardTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }

    private func at(_ hour: Int, _ minute: Int = 0, day: Int = 5) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
    }

    func testDayProgress() {
        let morning = DayProgress(now: at(7, 30), startHour: 9, endHour: 17, calendar: calendar)
        XCTAssertEqual(morning.part, .before)
        XCTAssertEqual(morning.minutesLeft, 90)
        let noon = DayProgress(now: at(13), startHour: 9, endHour: 17, calendar: calendar)
        XCTAssertEqual(noon.part, .during)
        XCTAssertEqual(noon.fraction, 0.5, accuracy: 0.001)
        XCTAssertEqual(noon.minutesLeft, 240)
        let evening = DayProgress(now: at(17), startHour: 9, endHour: 17, calendar: calendar)
        XCTAssertEqual(evening.part, .after)
        XCTAssertEqual(evening.fraction, 1)
    }

    func testDayProgressSurvivesAnEndBeforeTheStart() {
        let day = DayProgress(now: at(12, 30), startHour: 12, endHour: 8, calendar: calendar)
        XCTAssertEqual(day.part, .during)
        XCTAssertEqual(day.minutesLeft, 30)
    }

    func testAgendaShowsOnlyWhatFitsTheStrip() throws {
        let now = at(12)
        XCTAssertNil(AgendaScale.range(start: at(9), end: at(10), now: now))
        XCTAssertNil(AgendaScale.range(start: at(18), end: at(19), now: now))
        let running = try XCTUnwrap(AgendaScale.range(start: at(10), end: at(13), now: now))
        XCTAssertEqual(running.lowerBound, 0)
        XCTAssertLessThan(running.upperBound, 1)
        let late = try XCTUnwrap(AgendaScale.range(start: at(15), end: at(20), now: now))
        XCTAssertEqual(late.upperBound, 1)
    }

    func testWellbeingStartsOverOnANewDay() {
        let day = WellbeingStore.Day(start: at(9), breaks: 3, water: 4, mindful: 1)
        XCTAssertEqual(WellbeingStore.current(day, now: at(22), calendar: calendar), day)
        let next = WellbeingStore.current(day, now: at(0, 1, day: 6), calendar: calendar)
        XCTAssertEqual(next.breaks + next.water + next.mindful, 0)
    }

    func testAwayAfterIdlingOrSleeping() {
        XCTAssertFalse(WellbeingStore.isAway(idle: 60, sinceLastCheck: 15))
        XCTAssertTrue(WellbeingStore.isAway(idle: 5 * 60, sinceLastCheck: 15))
        XCTAssertTrue(WellbeingStore.isAway(idle: 2, sinceLastCheck: 20 * 60))
    }

    func testBreathing() {
        XCTAssertEqual(Breathing.phase(at: 0).fill, 0, accuracy: 0.001)
        XCTAssertTrue(Breathing.phase(at: 2).inhaling)
        XCTAssertEqual(Breathing.phase(at: 4).fill, 1, accuracy: 0.001)
        XCTAssertFalse(Breathing.phase(at: 7).inhaling)
        XCTAssertEqual(Breathing.phase(at: 20).fill, 0, accuracy: 0.001)
    }

    func testAppTimeCountsOnlyWhileSomeoneIsThere() {
        var today = AppUsageStore.Today(start: at(9))
        func add(_ app: String?, idle: TimeInterval = 0, now: Date? = nil) {
            today = AppUsageStore.adding(10, to: app, in: today, idle: idle, now: now ?? at(10), calendar: calendar)
        }
        add("a"); add("a"); add("b")
        add("a", idle: 600)
        add(nil)
        add("com.apple.loginwindow")
        XCTAssertEqual(today.seconds, ["a": 20, "b": 10])
        add("b", now: at(0, 5, day: 6))
        XCTAssertEqual(today.seconds, ["b": 10])
    }

    func testProcessorLoad() {
        XCTAssertEqual(SystemMonitor.load(from: (100, 1000), to: (150, 1200)), 0.25, accuracy: 0.001)
        XCTAssertEqual(SystemMonitor.load(from: (100, 1000), to: (100, 1000)), 0)
        // The system counters wrap around.
        XCTAssertEqual(SystemMonitor.load(from: (100, 1000), to: (5, 20)), 0)
    }

    func testLauncherKeepsOneOfEachUpToTheLimit() {
        XCTAssertEqual(LauncherStore.merged(["/a", "/b"], adding: ["/b", "/c"]), ["/a", "/b", "/c"])
        XCTAssertEqual(LauncherStore.merged([], adding: (0..<20).map { "/\($0)" }).count, LauncherStore.limit)
    }

    func testSpans() {
        XCTAssertEqual(formatSpan(minutes: 42), "42m")
        XCTAssertEqual(formatSpan(minutes: 210), "3h 30m")
        XCTAssertEqual(formatTrackTime(187), "3:07")
        XCTAssertEqual(formatTrackTime(.nan), "0:00")
    }

    /// The pointer can travel from the panel to the bar below it without closing the panel.
    func testThePanelStaysOpenOnTheWayToTheBar() {
        let shape = NSRect(x: 100, y: 700, width: 900, height: 280), dock = CGSize(width: 440, height: 46)
        func inside(_ x: CGFloat, _ y: CGFloat, dock: CGSize? = dock, margin: CGFloat = 12) -> Bool {
            NotchWindowController.covers(NSPoint(x: x, y: y), shape: shape, dock: dock, margin: margin)
        }
        for y in stride(from: 800, through: 640, by: -1) { XCTAssertTrue(inside(550, CGFloat(y)), "gap at \(y)") }
        XCTAssertFalse(inside(550, 620))
        XCTAssertFalse(inside(200, 660))
        XCTAssertFalse(inside(550, 660, dock: nil))
        XCTAssertFalse(inside(550, 696, margin: 0))
    }

    func testABreakStartedWithTheButtonCountsOnce() {
        XCTAssertFalse(WellbeingStore.isSameBreak(left: at(12), started: nil))
        XCTAssertTrue(WellbeingStore.isSameBreak(left: at(12, 1), started: at(12)))
        XCTAssertFalse(WellbeingStore.isSameBreak(left: at(13), started: at(12)))
    }

    func testDeletingWinsOverAnEarlierWrite() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("lappet-\(UUID().uuidString).json")
        for _ in 0..<50 { DiskStore.write([Int](repeating: 1, count: 2000), to: url) }
        DiskStore.remove(url)
        DiskStore.finish()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    /// The pin and a breathing minute survive the pointer coming and going; without them the panel closes.
    @MainActor
    func testHoldsKeepThePanelOpen() {
        let vm = NotchViewModel(settings: .shared)
        func leave() {
            vm.pointer(inside: true)
            vm.pointer(inside: false)
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        }
        vm.expand()
        vm.holds = [.pin, .breathing]
        leave()
        XCTAssertTrue(vm.isExpanded)
        vm.holds.remove(.breathing)
        leave()
        XCTAssertTrue(vm.isExpanded)
        vm.holds.remove(.pin)
        leave()
        XCTAssertFalse(vm.isExpanded)
    }
}
