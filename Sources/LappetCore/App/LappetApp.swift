import AppKit

/// Entry point, called from `Sources/Lappet/main.swift`.
public enum LappetApp {
    public static func run() {
        // `Lappet --send open:notes` forwards a command to the running app and exits.
        if let index = CommandLine.arguments.firstIndex(of: "--send") {
            let command = CommandLine.arguments.dropFirst(index + 1).first ?? ""
            RemoteCommand.post(command)
            exit(0)
        }

        // Writing to the media helper after it exits must not kill the app.
        signal(SIGPIPE, SIG_IGN)

        MainActor.assumeIsolated {
            let app = NSApplication.shared
            let delegate = AppDelegate()
            app.delegate = delegate
            app.setActivationPolicy(.accessory)
            withExtendedLifetime(delegate) {
                app.run()
            }
        }
    }
}

/// How this process was started.
enum RunMode {
    /// `--demo` or `LAPPET_DEMO=1`: every workspace shows made-up sample data (see `DemoData`).
    /// The calendar, Reminders, the clipboard, the now-playing helper, the location and the network
    /// are not touched, no permission is requested at launch, and notes and settings are not saved.
    static let isDemo = flag("--demo", env: "LAPPET_DEMO")

    /// `--stage` or `LAPPET_STAGE=1`: a plain backdrop behind the notch, for screenshots.
    static let isStage = flag("--stage", env: "LAPPET_STAGE")

    private static func flag(_ argument: String, env: String) -> Bool {
        if CommandLine.arguments.contains(argument) { return true }
        let value = ProcessInfo.processInfo.environment[env]?.lowercased() ?? ""
        return ["1", "true", "yes"].contains(value)
    }
}

enum AppInfo {
    static let name = "Lappet"

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

    /// `~/Library/Application Support/Lappet/<name>`
    static func supportFile(_ name: String) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent(AppInfo.name, isDirectory: true).appendingPathComponent(name)
    }
}

/// Settings storage. Demo mode gets a throwaway store that is wiped at every launch,
/// so it never reads or changes your real settings.
enum AppDefaults {
    static let store: UserDefaults = {
        guard RunMode.isDemo else { return .standard }
        let name = "com.lazarigic.Lappet.demo"
        guard let suite = UserDefaults(suiteName: name) else { return .standard }
        suite.removePersistentDomain(forName: name)
        return suite
    }()
}

/// Commands other tools can send to the running app.
/// See docs/scripting.md for the list.
enum RemoteCommand {
    static let notification = Notification.Name("lappet.command")

    static func post(_ command: String) {
        DistributedNotificationCenter.default().postNotificationName(
            notification, object: command, userInfo: nil, deliverImmediately: true)
        // Give the notification a moment to leave before the process exits.
        Thread.sleep(forTimeInterval: 0.15)
    }
}

// MARK: - Localization

/// Looks up a user-facing string. The English text is the key; translations live in
/// `Resources/<language>.lproj/Localizable.strings`. With arguments the string is a format:
/// `L("Note %lld of %lld", 1, 3)`.
func L(_ key: String, _ arguments: CVarArg...) -> String {
    let format = Bundle.main.localizedString(forKey: key, value: key, table: nil)
    guard !arguments.isEmpty else { return format }
    return String(format: format, locale: AppLocale.current, arguments: arguments)
}

enum AppLocale {
    /// The user's locale, with the language the interface is shown in.
    /// Keeps weekday names in step with the interface while 12/24-hour time follows the system.
    static let current: Locale = {
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        var components = Locale.Components(locale: .current)
        components.languageComponents = Locale.Language.Components(identifier: language)
        return Locale(components: components)
    }()
}

/// Writes the app's small JSON files one at a time, in the order they were asked for, so an
/// older snapshot can never land on top of a newer one.
enum DiskStore {
    private static let queue = DispatchQueue(label: "lappet.disk", qos: .utility)

    static func write<T: Encodable & Sendable>(_ value: T, to url: URL) {
        queue.async {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(value) {
                try? data.write(to: url, options: [.atomic])
            }
        }
    }

    /// Deletes after the writes asked for so far, so an older one cannot bring the file back.
    static func remove(_ url: URL) {
        queue.async { try? FileManager.default.removeItem(at: url) }
    }

    /// Blocks until everything asked for so far is on disk. Called when the app quits.
    static func finish() {
        queue.sync {}
    }
}
