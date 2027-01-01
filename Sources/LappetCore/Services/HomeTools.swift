import AppKit
import CoreAudio
import UniformTypeIdentifiers

// MARK: - Launcher

/// The apps on Home. Kept as paths in the settings.
@MainActor
final class LauncherStore: ObservableObject {
    struct App: Identifiable {
        let url: URL
        let name: String
        let icon: NSImage
        var id: String { url.path }
    }

    nonisolated static let limit = 8
    private static let key = "launcherApps"
    private static let starters = ["com.apple.iCal", "com.apple.Notes", "com.apple.Music",
                                   "com.apple.MobileSMS", "com.apple.Safari", "com.apple.Terminal"]

    @Published private(set) var apps: [App] = []

    init() {
        let paths = AppDefaults.store.stringArray(forKey: Self.key)
            ?? Self.starters.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0)?.path }
        show(paths)
    }

    nonisolated static func name(_ url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    /// Adds without repeating, up to the limit.
    nonisolated static func merged(_ paths: [String], adding new: [String]) -> [String] {
        var result = paths
        for path in new where !result.contains(path) && result.count < limit { result.append(path) }
        return result
    }

    private func show(_ paths: [String]) {
        apps = paths.filter { FileManager.default.fileExists(atPath: $0) }.map {
            let url = URL(fileURLWithPath: $0)
            return App(url: url, name: Self.name(url), icon: NSWorkspace.shared.icon(forFile: $0))
        }
    }

    private func save(_ paths: [String]) {
        AppDefaults.store.set(paths, forKey: Self.key)
        show(paths)
    }

    func open(_ app: App) {
        NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration())
    }

    func remove(_ app: App) {
        save(apps.map(\.id).filter { $0 != app.id })
    }

    /// Lets you pick apps in the standard file dialog.
    func pick() {
        let dialog = NSOpenPanel()
        dialog.directoryURL = URL(fileURLWithPath: "/Applications")
        dialog.allowedContentTypes = [.application]
        dialog.allowsMultipleSelection = true
        dialog.prompt = L("Add")
        NSApp.activate()
        guard dialog.runModal() == .OK else { return }
        save(Self.merged(apps.map(\.id), adding: dialog.urls.map(\.path)))
    }
}

// MARK: - Sound switches

/// Mutes the microphone and the speakers for the whole Mac, the same switches as in Sound settings.
@MainActor
final class SoundSwitches: ObservableObject {
    /// `nil` when the current device has no mute switch.
    @Published private(set) var microphoneMuted: Bool?
    @Published private(set) var speakersMuted: Bool?

    private let demo: Bool

    init(demo: Bool = false) {
        self.demo = demo
        if demo {
            microphoneMuted = false
            speakersMuted = false
        }
    }

    func refresh() {
        guard !demo else { return }
        microphoneMuted = Self.muted(input: true)
        speakersMuted = Self.muted(input: false)
    }

    func toggleMicrophone() { toggle(input: true) }
    func toggleSpeakers() { toggle(input: false) }

    private func toggle(input: Bool) {
        if demo {
            if input { microphoneMuted?.toggle() } else { speakersMuted?.toggle() }
            return
        }
        refresh()
        guard let muted = input ? microphoneMuted : speakersMuted else { return }
        Self.setMuted(!muted, input: input)
        refresh()
    }

    private static func device(input: Bool) -> AudioObjectID? {
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        return status == noErr && id != kAudioObjectUnknown ? id : nil
    }

    private static func muteAddress(input: Bool) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyMute,
            mScope: input ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain)
    }

    private static func muted(input: Bool) -> Bool? {
        guard let device = device(input: input) else { return nil }
        var address = muteAddress(input: input)
        var settable = DarwinBoolean(false)
        guard AudioObjectHasProperty(device, &address),
              AudioObjectIsPropertySettable(device, &address, &settable) == noErr, settable.boolValue else { return nil }
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value != 0
    }

    private static func setMuted(_ muted: Bool, input: Bool) {
        guard let device = device(input: input) else { return }
        var address = muteAddress(input: input)
        var value: UInt32 = muted ? 1 : 0
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value)
    }
}

// MARK: - The screen

enum ScreenSwitch {
    /// Turns the screen off now, like `pmset displaysleepnow`. Does nothing in demo mode.
    static func turnOff() {
        guard !RunMode.isDemo else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["displaysleepnow"]
        try? process.run()
    }
}

// MARK: - The day

/// How far along the day is, between the hours set in Settings.
struct DayProgress: Equatable {
    enum Part: Equatable { case before, during, after }

    let part: Part
    let fraction: Double
    /// Minutes until the day starts, or ends once it has started.
    let minutesLeft: Int

    init(now: Date, startHour: Int, endHour: Int, calendar: Calendar = .current) {
        let clock = calendar.dateComponents([.hour, .minute], from: now)
        let minute = (clock.hour ?? 0) * 60 + (clock.minute ?? 0)
        let start = startHour * 60
        let end = max(start + 60, endHour * 60)
        if minute < start {
            part = .before
            fraction = 0
            minutesLeft = start - minute
        } else if minute >= end {
            part = .after
            fraction = 1
            minutesLeft = 0
        } else {
            part = .during
            fraction = Double(minute - start) / Double(end - start)
            minutesLeft = end - minute
        }
    }
}

/// "3h 05m", "42m".
func formatSpan(minutes: Int) -> String {
    minutes >= 60 ? L("%lldh %lldm", minutes / 60, minutes % 60) : L("%lldm", minutes)
}
