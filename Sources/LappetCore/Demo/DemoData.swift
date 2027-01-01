import AppKit
import SwiftUI

/// Sample content for demo mode (`--demo`). Everything here is made up: the names, the places,
/// the meetings and the music do not exist. Edit freely to stage your own screenshots.
enum DemoData {
    // MARK: Music

    struct Track {
        let title: String
        let artist: String
        let album: String
        let duration: Double
        /// Two colors for the generated cover.
        let colors: (NSColor, NSColor)
    }

    static let playerName = "Demo Player"

    static let tracks: [Track] = [
        Track(title: "Paper Lanterns", artist: "The Sample Rate", album: "Placeholder Hearts", duration: 214,
              colors: (NSColor(red: 0.98, green: 0.55, blue: 0.26, alpha: 1), NSColor(red: 0.84, green: 0.20, blue: 0.42, alpha: 1))),
        Track(title: "Lorem Ipsum Boulevard", artist: "Fictional Quartet", album: "Dummy Text", duration: 187,
              colors: (NSColor(red: 0.22, green: 0.72, blue: 0.68, alpha: 1), NSColor(red: 0.13, green: 0.32, blue: 0.62, alpha: 1))),
        Track(title: "Test Pattern Sunrise", artist: "Example Orchestra", album: "Fixtures", duration: 251,
              colors: (NSColor(red: 0.62, green: 0.48, blue: 0.95, alpha: 1), NSColor(red: 0.28, green: 0.18, blue: 0.56, alpha: 1))),
    ]

    /// A cover drawn in code: a diagonal gradient with three rings.
    static func artwork(for track: Track) -> NSImage {
        NSImage(size: NSSize(width: 240, height: 240), flipped: false) { rect in
            NSGradient(starting: track.colors.0, ending: track.colors.1)?.draw(in: rect, angle: -55)
            NSColor.white.withAlphaComponent(0.22).setStroke()
            for (index, inset) in [CGFloat(52), 78, 104].enumerated() {
                let ring = NSBezierPath(ovalIn: rect.insetBy(dx: inset, dy: inset))
                ring.lineWidth = index == 0 ? 6 : 3
                ring.stroke()
            }
            return true
        }
    }

    // MARK: Calendar

    static func events(now: Date = Date()) -> [CalendarService.Entry] {
        [
            CalendarService.Entry(
                id: "demo-1", title: "Design review",
                start: now.addingTimeInterval(-20 * 60), end: now.addingTimeInterval(25 * 60),
                isAllDay: false, color: Color(nsColor: .systemBlue),
                joinURL: URL(string: "https://example.com/demo-call")),
            CalendarService.Entry(
                id: "demo-2", title: "Planning with Sam Example",
                start: now.addingTimeInterval(50 * 60), end: now.addingTimeInterval(110 * 60),
                isAllDay: false, color: Color(nsColor: .systemOrange),
                joinURL: nil),
        ]
    }

    // MARK: Weather

    /// A mild, partly cloudy day in a town that does not exist.
    static func weather(now: Date = Date(), units: WeatherUnits = .current) -> WeatherService.Snapshot {
        func t(_ celsius: Double) -> Double { units.fahrenheit ? celsius * 9 / 5 + 32 : celsius }
        let calendar = Calendar.current
        let hourStart = calendar.dateInterval(of: .hour, for: now)?.start ?? now
        let hourly: [(Double, Int)] = [(21, 2), (22, 2), (22, 1), (23, 1), (22, 2), (21, 3),
                                       (20, 61), (19, 61), (18, 3), (17, 2), (16, 1), (15, 0)]
        let hours = hourly.enumerated().map { index, item in
            let date = hourStart.addingTimeInterval(Double(index) * 3600)
            let hour = calendar.component(.hour, from: date)
            return WeatherService.Hour(id: date, temp: t(item.0), code: item.1,
                                       isDay: (7..<20).contains(hour), rainChance: item.1 == 61 ? 60 : 10)
        }
        let dayStart = calendar.startOfDay(for: now)
        let daily: [(Int, Double, Double, Int)] = [(61, 19, 12, 70), (2, 22, 13, 20), (0, 25, 14, 5)]
        let days = daily.enumerated().map { index, item in
            WeatherService.Day(id: dayStart.addingTimeInterval(Double(index + 1) * 86_400), code: item.0,
                               high: t(item.1), low: t(item.2), rainChance: item.3)
        }
        return WeatherService.Snapshot(
            temp: t(21), feelsLike: t(20), code: 2, isDay: true,
            wind: units.milesPerHour ? 7 : 11, windUnit: units.windLabel,
            high: t(23), low: t(14), rainChance: 30,
            hours: hours, days: days, place: "Sampleville", updated: now)
    }

    // MARK: Clipboard

    static func clipboard(now: Date = Date()) -> [ClipboardStore.Item] {
        let texts: [(String, TimeInterval)] = [
            ("https://example.com/docs/getting-started", 40),
            ("Agenda (sample)\n1. Welcome\n2. Roadmap for the imaginary product\n3. Questions", 6 * 60),
            ("#FF7A59", 19 * 60),
            ("brew install example-tool", 52 * 60),
            ("Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt.", 2 * 3600),
        ]
        return texts.map { ClipboardStore.Item(text: $0.0, date: now.addingTimeInterval(-$0.1)) }
    }

    // MARK: Notes and tasks

    static func notes(now: Date = Date()) -> [NotesStore.Note] {
        [
            NotesStore.Note(text: "Welcome to the demo\n\nEverything you see here is sample data. Type over it, nothing is saved. Start the app without --demo to use your own notes.", updated: now),
            NotesStore.Note(text: "Packing list (sample)\n\nCharger\nNotebook\nUmbrella\nSnacks for the train", updated: now.addingTimeInterval(-3600)),
        ]
    }

    static func todos(now: Date = Date()) -> [NotesStore.Todo] {
        [
            NotesStore.Todo(title: "Water the plants", done: false, created: now.addingTimeInterval(-600)),
            NotesStore.Todo(title: "Reply to Sam Example", done: false, created: now.addingTimeInterval(-1800)),
            NotesStore.Todo(title: "Renew the library card", done: false, created: now.addingTimeInterval(-3600)),
            NotesStore.Todo(title: "Book train tickets", done: true, created: now.addingTimeInterval(-7200)),
        ]
    }

    // MARK: The day

    /// Half past one, so the day on Home is under way whenever the demo runs.
    static func dayTime(_ now: Date) -> Date {
        Calendar.current.date(bySettingHour: 13, minute: 30, second: 0, of: now) ?? now
    }

    // MARK: Timers

    /// What the minute dial shows at first.
    static let draftMinutes = 25

    /// (name, total seconds, seconds left)
    static let timers: [(String, TimeInterval, TimeInterval)] = [
        ("Laundry", 45 * 60, 38 * 60 + 12),
        ("Stretch break", 20 * 60, 11 * 60 + 40),
    ]

    /// Seconds left in the running Pomodoro focus phase.
    static let pomodoroRemaining: TimeInterval = 17 * 60 + 24

    // MARK: Claude Code sessions

    static func claudeSessions(now: Date = Date()) -> [ClaudeSessions.Session] {
        func session(_ name: String, _ folder: String, _ status: ClaudeSessions.Status, minutes: Double,
                     waitingFor: String? = nil) -> ClaudeSessions.Session {
            ClaudeSessions.Session(id: "demo-\(name)", name: name, folder: folder, status: status,
                                   waitingFor: waitingFor, since: now.addingTimeInterval(-minutes * 60))
        }
        return [
            session("Sample shop", "sample-shop", .waiting, minutes: 2, waitingFor: "permission prompt"),
            session("Fix the example API", "example-api", .waiting, minutes: 6, waitingFor: "input needed"),
            session("Demo landing page", "demo-site", .finished, minutes: 1),
            session("Imaginary dashboard", "dashboard", .working, minutes: 14),
            session("Write placeholder tests", "example-api", .working, minutes: 3),
            session("Lorem ipsum docs", "docs", .idle, minutes: 95),
        ]
    }

    // MARK: Health

    static func wellbeing(now: Date = Date()) -> WellbeingStore.Day {
        WellbeingStore.Day(start: now, breaks: 4, water: 5, mindful: 3)
    }

    static let sinceBreak: TimeInterval = 37 * 60

    // MARK: This Mac

    static let system = SystemMonitor.Reading(cpu: 0.24, memoryUsed: 9.6 * 1_073_741_824, memoryTotal: 16 * 1_073_741_824,
                                              diskFree: 212e9, diskTotal: 494e9)

    /// (made-up app, seconds in front today)
    static let appTime: [(String, TimeInterval)] = [
        ("Sample Editor", 2 * 3600 + 14 * 60),
        ("Example Browser", 1 * 3600 + 22 * 60),
        ("Demo Mail", 41 * 60),
        ("Placeholder Chat", 26 * 60),
        ("Imaginary Sketch", 12 * 60),
    ]

    // MARK: Battery

    static let batteryPercent = 82

    // MARK: Tray

    /// Writes a few harmless sample files to a temporary folder and returns them.
    static func trayFiles() -> [URL] {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("LappetDemo", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var urls: [URL] = []

        let photo = folder.appendingPathComponent("Sample photo.png")
        let image = artwork(for: tracks[1])
        if let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]), (try? png.write(to: photo)) != nil {
            urls.append(photo)
        }

        let notes = folder.appendingPathComponent("Meeting notes.txt")
        if (try? Data("Sample meeting notes\n\nNothing in this file is real.\n".utf8).write(to: notes)) != nil {
            urls.append(notes)
        }

        let sheet = folder.appendingPathComponent("Budget draft.csv")
        if (try? Data("Item,Amount\nPencils,12\nPaper,30\nCoffee,48\n".utf8).write(to: sheet)) != nil {
            urls.append(sheet)
        }

        let poster = folder.appendingPathComponent("Sample poster.pdf")
        var box = CGRect(x: 0, y: 0, width: 420, height: 594)
        if let context = CGContext(poster as CFURL, mediaBox: &box, nil) {
            context.beginPDFPage(nil)
            let graphics = NSGraphicsContext(cgContext: context, flipped: false)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = graphics
            NSGradient(starting: tracks[0].colors.0, ending: tracks[0].colors.1)?.draw(in: box, angle: 90)
            let title = NSAttributedString(string: "Sample\nPoster", attributes: [
                .font: NSFont.systemFont(ofSize: 64, weight: .heavy),
                .foregroundColor: NSColor.white,
            ])
            title.draw(at: NSPoint(x: 40, y: 380))
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
            context.closePDF()
            urls.append(poster)
        }
        return urls
    }
}

// MARK: - Calendar source

/// The smallest possible `CalendarSource`: fixed events, always "granted".
@MainActor
final class DemoCalendarSource: CalendarSource {
    var onChange: (@MainActor () -> Void)?
    var access: CalendarAccess { .granted }

    private let launched = Date()

    func requestAccess(completion: @escaping @MainActor () -> Void) {
        completion()
    }

    func events(from start: Date, to end: Date) -> [CalendarService.Entry] {
        DemoData.events(now: launched)
    }
}
