import AppKit
import EventKit
import SwiftUI

enum CalendarAccess {
    case granted, denied, notDetermined
}

/// Where today's events come from.
///
/// To read another calendar (Google Calendar, an .ics feed, the output of a CLI), write a class that
/// conforms to this protocol and pass it to `CalendarService(source:)` in `Services.make`.
/// `EventKitCalendarSource` below is the reference implementation, `DemoCalendarSource` the smallest one.
@MainActor
protocol CalendarSource: AnyObject {
    var access: CalendarAccess { get }

    /// Asks the user for access, or sends them to the right settings when it was denied.
    func requestAccess(completion: @escaping @MainActor () -> Void)

    /// Events that overlap `start ..< end`, in any order.
    func events(from start: Date, to end: Date) -> [CalendarService.Entry]

    /// Set by `CalendarService`. Call it when the underlying data changes.
    var onChange: (@MainActor () -> Void)? { get set }
}

/// Today's remaining events, for the Home workspace and the "meeting soon" live activity.
@MainActor
final class CalendarService: ObservableObject {
    struct Entry: Identifiable, Equatable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let isAllDay: Bool
        let color: Color
        /// A video-call link; shows the join button when set.
        let joinURL: URL?

        func isNow(_ date: Date) -> Bool { start <= date && end > date }
    }

    @Published private(set) var entries: [Entry] = []
    @Published private(set) var authorized = false
    @Published private(set) var denied = false

    private let source: CalendarSource
    private var timer: Timer?

    init(source: CalendarSource) {
        self.source = source
        refreshStatus()
        source.onChange = { [weak self] in self?.reload() }
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func refreshStatus() {
        let access = source.access
        authorized = access == .granted
        denied = access == .denied
    }

    func requestAccess(completion: (() -> Void)? = nil) {
        source.requestAccess { [weak self] in
            self?.reload()
            completion?()
        }
    }

    func reload() {
        refreshStatus()
        guard authorized else {
            if !entries.isEmpty { entries = [] }
            return
        }
        let now = Date()
        let calendar = Calendar.current
        let dayStart = calendar.startOfDay(for: now)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else { return }
        let next = Self.upcoming(source.events(from: dayStart, to: dayEnd), now: now)
        if next != entries { entries = next }
    }

    /// Drops finished events and puts timed events (earliest first) before all-day ones.
    nonisolated static func upcoming(_ events: [Entry], now: Date, limit: Int = 6) -> [Entry] {
        let sorted = events
            .filter { $0.end > now }
            .sorted { lhs, rhs in
                if lhs.isAllDay != rhs.isAllDay { return !lhs.isAllDay }
                return lhs.start < rhs.start
            }
        return Array(sorted.prefix(limit))
    }
}

// MARK: - Apple Calendar (EventKit)

/// Reads every calendar the Mac's Calendar app shows: iCloud, Google, Exchange and so on.
@MainActor
final class EventKitCalendarSource: CalendarSource {
    var onChange: (@MainActor () -> Void)?

    private let store = EKEventStore()
    private var observer: NSObjectProtocol?

    /// macOS can keep reporting the old status in this process after the user allows access,
    /// so a "yes" from the prompt counts even before authorizationStatus catches up.
    private var grantedByPrompt = false

    init() {
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store,
                                                          queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onChange?() }
        }
    }

    var access: CalendarAccess {
        let status = EKEventStore.authorizationStatus(for: .event)
        if status == .fullAccess || grantedByPrompt { return .granted }
        if status == .denied || status == .restricted { return .denied }
        return .notDetermined
    }

    func requestAccess(completion: @escaping @MainActor () -> Void) {
        if access == .denied {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                NSWorkspace.shared.open(url)
            }
            completion()
            return
        }
        NSApp.activate()
        store.requestFullAccessToEvents { [weak self] granted, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if granted, let self {
                        self.grantedByPrompt = true
                        self.store.reset()
                    }
                    completion()
                }
            }
        }
    }

    func events(from start: Date, to end: Date) -> [CalendarService.Entry] {
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        return store.events(matching: predicate).map { event in
            CalendarService.Entry(
                id: (event.eventIdentifier ?? UUID().uuidString) + "\(event.startDate.timeIntervalSince1970)",
                title: event.title ?? L("Untitled"),
                start: event.startDate,
                end: event.endDate,
                isAllDay: event.isAllDay,
                color: Color(nsColor: event.calendar?.color ?? .systemBlue),
                joinURL: MeetingLinks.first(in: [event.url?.absoluteString, event.location, event.notes]))
        }
    }
}

// MARK: - Video-call links

enum MeetingLinks {
    /// Hosts that count as a video call. Add your own (for example a self-hosted Jitsi) here.
    static let hosts = ["meet.google.com", "zoom.us", "teams.microsoft.com", "teams.live.com", "webex.com"]

    /// The first Google Meet / Zoom / Teams / Webex link found in the given texts
    /// (an event's URL, location and notes).
    static func first(in texts: [String?]) -> URL? {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        for text in texts.compactMap({ $0 }) {
            let range = NSRange(text.startIndex..., in: text)
            for match in detector.matches(in: text, range: range) {
                guard let url = match.url, let host = url.host?.lowercased() else { continue }
                if hosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) {
                    return url
                }
            }
        }
        return nil
    }
}
