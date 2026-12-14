import SwiftUI
import XCTest
@testable import LappetCore

final class CalendarTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func entry(_ id: String, start: TimeInterval, end: TimeInterval, allDay: Bool = false) -> CalendarService.Entry {
        CalendarService.Entry(id: id, title: id, start: now.addingTimeInterval(start), end: now.addingTimeInterval(end),
                              isAllDay: allDay, color: .blue, joinURL: nil)
    }

    func testUpcomingDropsFinishedAndSortsTimedFirst() {
        let events = [
            entry("allday", start: -3600 * 5, end: 3600 * 19, allDay: true),
            entry("later", start: 3600, end: 7200),
            entry("over", start: -7200, end: -3600),
            entry("running", start: -600, end: 600),
        ]
        XCTAssertEqual(CalendarService.upcoming(events, now: now).map(\.id), ["running", "later", "allday"])
    }

    func testUpcomingRespectsTheLimit() {
        let events = (0..<10).map { entry("e\($0)", start: Double($0) * 600 + 60, end: Double($0) * 600 + 300) }
        XCTAssertEqual(CalendarService.upcoming(events, now: now, limit: 3).map(\.id), ["e0", "e1", "e2"])
    }

    func testMeetingLinkIsFoundInAnyField() {
        let url = MeetingLinks.first(in: [nil, "Room 4", "Agenda attached. Join: https://meet.google.com/abc-defg-hij thanks"])
        XCTAssertEqual(url?.host, "meet.google.com")
        XCTAssertEqual(MeetingLinks.first(in: ["https://example.zoom.us/j/123456"])?.host, "example.zoom.us")
    }

    func testOtherLinksAreNotMeetingLinks() {
        XCTAssertNil(MeetingLinks.first(in: ["https://example.com/agenda", nil]))
        // A host that merely ends with the same letters is not a match.
        XCTAssertNil(MeetingLinks.first(in: ["https://notzoom.us/j/1"]))
    }

    func testDemoEventsAreStillAhead() {
        let events = CalendarService.upcoming(DemoData.events(now: now), now: now)
        XCTAssertEqual(events.count, 2)
        XCTAssertTrue(events[0].isNow(now))
        XCTAssertNotNil(events[0].joinURL)
    }
}
