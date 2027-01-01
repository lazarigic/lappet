import AppKit
import ServiceManagement

@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private enum Key {
        static let openOnHover = "openOnHover"
        static let haptics = "haptics"
        static let mediaActivity = "mediaActivity"
        static let chargingActivity = "chargingActivity"
        static let clipboardHistory = "clipboardHistory"
        static let hudEnabled = "hudEnabled"
        static let bluetoothActivity = "bluetoothActivity"
        static let meetingActivity = "meetingActivity"
        static let timerActivity = "timerActivity"
        static let swipeGestures = "swipeGestures"
        static let replaceSystemHUD = "replaceSystemHUD"
        static let claudeSessions = "claudeSessions"
        static let sessionActivity = "sessionActivity"
        static let hideFromCapture = "hideFromCapture"
        static let keepAwakeButton = "keepAwakeButton"
    }

    private let defaults = AppDefaults.store

    @Published var openOnHover: Bool { didSet { defaults.set(openOnHover, forKey: Key.openOnHover) } }
    @Published var haptics: Bool { didSet { defaults.set(haptics, forKey: Key.haptics) } }
    @Published var mediaActivity: Bool { didSet { defaults.set(mediaActivity, forKey: Key.mediaActivity) } }
    @Published var chargingActivity: Bool { didSet { defaults.set(chargingActivity, forKey: Key.chargingActivity) } }
    @Published var clipboardHistory: Bool { didSet { defaults.set(clipboardHistory, forKey: Key.clipboardHistory) } }
    @Published var hudEnabled: Bool { didSet { defaults.set(hudEnabled, forKey: Key.hudEnabled) } }
    @Published var bluetoothActivity: Bool { didSet { defaults.set(bluetoothActivity, forKey: Key.bluetoothActivity) } }
    @Published var meetingActivity: Bool { didSet { defaults.set(meetingActivity, forKey: Key.meetingActivity) } }
    @Published var timerActivity: Bool { didSet { defaults.set(timerActivity, forKey: Key.timerActivity) } }
    @Published var swipeGestures: Bool { didSet { defaults.set(swipeGestures, forKey: Key.swipeGestures) } }
    @Published var replaceSystemHUD: Bool { didSet { defaults.set(replaceSystemHUD, forKey: Key.replaceSystemHUD) } }
    /// The Sessions workspace. Off until you turn it on, because it runs the `claude` command.
    @Published var claudeSessions: Bool { didSet { defaults.set(claudeSessions, forKey: Key.claudeSessions) } }
    @Published var sessionActivity: Bool { didSet { defaults.set(sessionActivity, forKey: Key.sessionActivity) } }
    @Published var hideFromCapture: Bool { didSet { defaults.set(hideFromCapture, forKey: Key.hideFromCapture) } }
    @Published var keepAwakeButton: Bool { didSet { defaults.set(keepAwakeButton, forKey: Key.keepAwakeButton) } }
    @Published private(set) var launchAtLogin: Bool

    private init() {
        defaults.register(defaults: [
            Key.openOnHover: true,
            Key.haptics: true,
            Key.mediaActivity: true,
            Key.chargingActivity: true,
            Key.clipboardHistory: true,
            Key.hudEnabled: true,
            Key.bluetoothActivity: true,
            Key.meetingActivity: true,
            Key.timerActivity: true,
            Key.swipeGestures: true,
            Key.replaceSystemHUD: false,
            Key.claudeSessions: RunMode.isDemo,
            Key.sessionActivity: true,
            Key.hideFromCapture: false,
            Key.keepAwakeButton: true,
        ])
        openOnHover = defaults.bool(forKey: Key.openOnHover)
        haptics = defaults.bool(forKey: Key.haptics)
        mediaActivity = defaults.bool(forKey: Key.mediaActivity)
        chargingActivity = defaults.bool(forKey: Key.chargingActivity)
        clipboardHistory = defaults.bool(forKey: Key.clipboardHistory)
        hudEnabled = defaults.bool(forKey: Key.hudEnabled)
        bluetoothActivity = defaults.bool(forKey: Key.bluetoothActivity)
        meetingActivity = defaults.bool(forKey: Key.meetingActivity)
        timerActivity = defaults.bool(forKey: Key.timerActivity)
        swipeGestures = defaults.bool(forKey: Key.swipeGestures)
        replaceSystemHUD = defaults.bool(forKey: Key.replaceSystemHUD)
        claudeSessions = defaults.bool(forKey: Key.claudeSessions)
        sessionActivity = defaults.bool(forKey: Key.sessionActivity)
        hideFromCapture = defaults.bool(forKey: Key.hideFromCapture)
        keepAwakeButton = defaults.bool(forKey: Key.keepAwakeButton)
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    /// The workspaces that are turned on, in tab order.
    var tabs: [NotchTab] {
        NotchTab.allCases.filter { $0 != .sessions || claudeSessions }
    }

    /// Turned on from Settings; Lappet never adds itself to the login items on its own.
    func setLaunchAtLogin(_ enabled: Bool) {
        guard !RunMode.isDemo else { return }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSLog("Lappet: login item change failed: \(error.localizedDescription)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func haptic(_ pattern: NSHapticFeedbackManager.FeedbackPattern = .alignment) {
        guard haptics else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(pattern, performanceTime: .now)
    }
}
