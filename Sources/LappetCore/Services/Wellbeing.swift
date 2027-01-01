import CoreGraphics
import Foundation

/// Time since the last key press, click or pointer movement. Needs no permission and says nothing
/// about what was typed.
enum UserIdle {
    static func seconds() -> TimeInterval {
        guard let any = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any)
    }
}

/// Breaks, water and quiet minutes for today. Everything stays on this Mac.
@MainActor
final class WellbeingStore: ObservableObject {
    struct Day: Codable, Equatable, Sendable {
        var start: Date
        var breaks = 0
        var water = 0
        var mindful = 0
    }

    nonisolated static let breakGoal = 6
    nonisolated static let waterGoal = 8
    nonisolated static let mindfulGoal = 5
    /// Away from the keyboard this long counts as a break.
    nonisolated static let breakLength: TimeInterval = 5 * 60
    /// How long the reminder stays beside the notch.
    nonisolated static let reminderDisplay: TimeInterval = 60

    @Published private(set) var today: Day
    @Published private(set) var lastBreak: Date
    /// Set while the reminder shows beside the closed notch.
    @Published private(set) var reminderUntil: Date?

    private let settings: AppSettings
    private let demo: Bool
    private var away = false
    /// When a break was started with the button, until it is matched with time away.
    private var startedBreak: Date?
    private var lastTick = Date()
    private var remindedFor: Date?
    private var ticker: Timer?
    /// True during a meeting: the reminder waits.
    var isBusy: @MainActor () -> Bool = { false }

    private static var fileURL: URL { AppInfo.supportFile("wellbeing.json") }

    init(settings: AppSettings, demo: Bool = false) {
        self.settings = settings
        self.demo = demo
        let now = Date()
        if demo {
            today = DemoData.wellbeing(now: now)
            lastBreak = now.addingTimeInterval(-DemoData.sinceBreak)
            return
        }
        let saved = (try? Data(contentsOf: Self.fileURL)).flatMap { try? JSONDecoder().decode(Day.self, from: $0) }
        today = Self.current(saved ?? Day(start: now), now: now)
        lastBreak = now
        let timer = Timer(timeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    /// The same day goes on, a new day starts from zero.
    nonisolated static func current(_ day: Day, now: Date, calendar: Calendar = .current) -> Day {
        calendar.isDate(day.start, inSameDayAs: now) ? day : Day(start: now)
    }

    /// Away when nothing was touched for a while, or when the Mac slept between two checks.
    nonisolated static func isAway(idle: TimeInterval, sinceLastCheck: TimeInterval) -> Bool {
        idle >= breakLength || sinceLastCheck >= breakLength
    }

    /// Leaving the keyboard soon after pressing the button is the break that was already counted.
    nonisolated static func isSameBreak(left: Date, started: Date?) -> Bool {
        guard let started else { return false }
        return left.timeIntervalSince(started) < breakLength
    }

    private func tick() {
        let now = Date()
        let rolled = Self.current(today, now: now)
        if rolled != today { today = rolled }
        defer { lastTick = now }
        guard settings.wellbeing else {
            lastBreak = now
            away = false
            return
        }
        let idle = UserIdle.seconds()
        if Self.isAway(idle: idle, sinceLastCheck: now.timeIntervalSince(lastTick)) {
            if !away {
                let left = min(now.addingTimeInterval(-idle), lastTick)
                if !Self.isSameBreak(left: left, started: startedBreak) { change { $0.breaks += 1 } }
                startedBreak = nil
            }
            away = true
            lastBreak = now
            reminderUntil = nil
        } else {
            away = false
            remindIfDue(now)
        }
    }

    private func remindIfDue(_ now: Date) {
        let minutes = settings.breakReminder
        guard minutes > 0, remindedFor != lastBreak, !isBusy(),
              now.timeIntervalSince(lastBreak) >= TimeInterval(minutes * 60) else { return }
        remindedFor = lastBreak
        showReminder(now: now)
    }

    func showReminder(now: Date = Date()) {
        reminderUntil = now.addingTimeInterval(Self.reminderDisplay)
    }

    func dismissReminder() {
        if reminderUntil != nil { reminderUntil = nil }
    }

    // MARK: Changes

    func addBreak() {
        change { $0.breaks += 1 }
        lastBreak = Date()
        startedBreak = lastBreak
        dismissReminder()
    }

    func addWater(_ glasses: Int) {
        change { $0.water = min(30, max(0, $0.water + glasses)) }
    }

    func addMindfulMinute() {
        change { $0.mindful += 1 }
    }

    private func change(_ edit: (inout Day) -> Void) {
        var day = Self.current(today, now: Date())
        edit(&day)
        today = day
        if !demo { DiskStore.write(day, to: Self.fileURL) }
    }
}

/// One slow breath: in for 4 seconds, out for 6. Six breaths make a minute.
enum Breathing {
    static let inhale = 4.0
    static let exhale = 6.0

    /// How full the circle is, from 0 (empty) to 1, and whether you breathe in.
    static func phase(at elapsed: TimeInterval) -> (fill: Double, inhaling: Bool) {
        let t = max(0, elapsed).truncatingRemainder(dividingBy: inhale + exhale)
        if t < inhale { return (ease(t / inhale), true) }
        return (1 - ease((t - inhale) / exhale), false)
    }

    private static func ease(_ x: Double) -> Double { 0.5 - cos(x * .pi) / 2 }
}
