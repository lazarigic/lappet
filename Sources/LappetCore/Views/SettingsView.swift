import ApplicationServices
import Combine
import SwiftUI

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var calendar: CalendarService
    let clipboard: ClipboardStore
    @ObservedObject var hud: SystemHUD
    @ObservedObject var notes: NotesStore
    @ObservedObject var weather: WeatherService
    @ObservedObject var claude: ClaudeSessions
    @State private var cityDraft = ""
    @State private var trusted = AXIsProcessTrusted()
    private let recheck = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    @ViewBuilder private var weatherStatus: some View {
        switch weather.state {
        case .ready:
            if let snap = weather.snapshot {
                HStack {
                    Label("\(snap.place.isEmpty ? L("Forecast") : snap.place): \(WeatherCode.text(snap.code)), \(WeatherCode.degrees(snap.temp))",
                          systemImage: WeatherCode.symbol(snap.code, isDay: snap.isDay))
                    Spacer()
                    Button(L("Refresh")) { weather.refresh() }
                }
            }
        case .locationDenied:
            HStack {
                Text(L("Location access was denied. Enter a city or allow location."))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(L("Allow location…")) { weather.openLocationPrivacySettings() }
            }
        case .locationOff:
            Text(L("Location Services are off on this Mac. Enter a city above."))
                .foregroundStyle(.secondary)
        case .failed(let message):
            HStack {
                Text(message).foregroundStyle(.secondary)
                Spacer()
                Button(L("Try again")) { weather.refresh() }
            }
        case .idle, .locating, .loading:
            Text(L("Loading the forecast…")).foregroundStyle(.secondary)
        }
    }

    var body: some View {
        Form {
            Section(L("General")) {
                Toggle(L("Open Lappet at login"), isOn: Binding(
                    get: { settings.launchAtLogin },
                    set: { settings.setLaunchAtLogin($0) }))
                    .disabled(RunMode.isDemo)
                Picker(L("Open the notch"), selection: $settings.openOnHover) {
                    Text(L("On hover")).tag(true)
                    Text(L("On click")).tag(false)
                }
                Toggle(L("Haptic feedback on the trackpad"), isOn: $settings.haptics)
                Toggle(L("Gestures: swipe left or right to change track, down to open"), isOn: $settings.swipeGestures)
                LabeledContent(L("Keyboard shortcuts")) {
                    Text(verbatim: "⌃⌘1 … ⌃⌘\(settings.tabs.count)")
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Toggle(L("Hide Lappet from screen sharing and recordings"), isOn: $settings.hideFromCapture)
                Toggle(L("Show the keep-awake button"), isOn: $settings.keepAwakeButton)
            } header: {
                Text(L("Screen and sleep"))
            } footer: {
                Text(L("Hidden, the notch panel stays visible to you and asks macOS to leave it out of video calls, recordings and screenshots. Some apps may not respect that, so check before an important call. Keep awake stops the Mac from sleeping on its own; it turns itself off at 20% battery."))
            }

            Section {
                Picker(L("The day starts at"), selection: $settings.dayStart) {
                    ForEach(0..<settings.dayEnd, id: \.self) { Text(verbatim: formatHour($0)).tag($0) }
                }
                Picker(L("The day ends at"), selection: $settings.dayEnd) {
                    ForEach((settings.dayStart + 1)...23, id: \.self) { Text(verbatim: formatHour($0)).tag($0) }
                }
            } header: {
                Text(L("Day on Home"))
            }

            Section {
                Toggle(L("Show the Health workspace"), isOn: $settings.wellbeing)
                if settings.wellbeing {
                    Picker(L("Suggest a break"), selection: $settings.breakReminder) {
                        Text(L("Off")).tag(0)
                        ForEach([30, 45, 60, 90], id: \.self) { Text(L("After %lld min", $0)).tag($0) }
                    }
                }
            } header: {
                Text(L("Health"))
            } footer: {
                Text(L("Five minutes away from the keyboard count as a break. Lappet only looks at how long ago you last touched the Mac, and keeps today's numbers on this Mac."))
            }

            Section {
                Toggle(L("Show the This Mac workspace"), isOn: $settings.macWorkspace)
                if settings.macWorkspace {
                    Toggle(L("Count the time per app"), isOn: $settings.appTime)
                }
            } header: {
                Text(L("This Mac"))
            } footer: {
                Text(L("Lappet notes which app is in front and for how long, never what you do in it. Only today is kept, on this Mac. Turning it off deletes the list."))
            }

            Section {
                Toggle(L("Show Claude Code sessions"), isOn: $settings.claudeSessions)
                if settings.claudeSessions, claude.problem == .notInstalled {
                    Text(L("Claude Code was not found on this Mac"))
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text(verbatim: "Claude Code")
            } footer: {
                Text(L("Adds a Sessions workspace that shows which session waits for you. Lappet runs the command claude agents --json on this Mac and reads only names, folders and status. It does not change your Claude Code settings."))
            }

            Section {
                Toggle(L("Show volume and brightness in the notch"), isOn: $settings.hudEnabled)
                Toggle(L("Hide the system overlay (Lappet handles the keys)"), isOn: $settings.replaceSystemHUD)
                    .disabled(!settings.hudEnabled || RunMode.isDemo)
                if settings.replaceSystemHUD && settings.hudEnabled {
                    if trusted && hud.tapActive {
                        Label(L("Active: Lappet handles the volume and brightness keys"),
                              systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(L("macOS needs the Accessibility permission for this. Click the button, then turn on Lappet in System Settings."))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            Button(L("Allow access…")) { hud.requestAccessibility() }
                        }
                    }
                }
            } header: {
                Text(L("Volume and brightness"))
            } footer: {
                Text(L("Without that permission Lappet still shows the level in the notch, and the system overlay appears as well."))
            }

            Section(L("Live activities beside the notch")) {
                Toggle(L("Now playing (artwork and bars)"), isOn: $settings.mediaActivity)
                Toggle(L("Timers and Pomodoro (time left)"), isOn: $settings.timerActivity)
                Toggle(L("AirPods and headphones (connection and battery)"), isOn: $settings.bluetoothActivity)
                Toggle(L("Charging"), isOn: $settings.chargingActivity)
                Toggle(L("Meeting starts in less than 10 min"), isOn: $settings.meetingActivity)
                if settings.claudeSessions {
                    Toggle(L("Claude Code session waits for you or finishes"), isOn: $settings.sessionActivity)
                }
            }

            Section {
                Toggle(L("Keep a history of copied text"), isOn: $settings.clipboardHistory)
                Button(L("Clear clipboard history")) { clipboard.clear() }
            } header: {
                Text(L("Clipboard"))
            } footer: {
                Text(L("Passwords copied from password managers are not kept."))
            }

            Section {
                switch notes.remindersState {
                case .connected:
                    Label(L("Tasks are kept in the %@ list in Reminders", notes.remindersListName), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                case .denied:
                    Button(L("Allow Reminders access in System Settings")) { notes.openRemindersPrivacySettings() }
                case .unavailable:
                    Text(L("The Reminders list could not be created."))
                        .foregroundStyle(.secondary)
                    Button(L("Try again")) { notes.connectReminders(prompt: true) }
                case .unknown:
                    Button(L("Connect tasks to Reminders")) { notes.connectReminders(prompt: true) }
                }
            } header: {
                Text(L("Tasks on your iPhone"))
            } footer: {
                Text(L("Tasks from the notch are kept in Reminders and reach your iPhone through iCloud (the Reminders app, widgets, Siri). What you add on the phone shows up in the notch."))
            }

            Section {
                Toggle(L("Show the weather in the notch"), isOn: $weather.enabled)
                if weather.enabled {
                    HStack {
                        TextField(L("City"), text: $cityDraft, prompt: Text(L("Empty = this Mac's current location")))
                            .onSubmit { weather.applyCity(cityDraft) }
                        Button(L("Save")) { weather.applyCity(cityDraft) }
                            .disabled(cityDraft.trimmingCharacters(in: .whitespaces) == weather.city)
                    }
                    weatherStatus
                }
            } header: {
                Text(L("Weather"))
            } footer: {
                Text(L("The forecast comes from Open-Meteo (free, no account). Only an approximate location, rounded to about 10 km, is sent."))
            }
            .onAppear { cityDraft = weather.city }

            Section(L("Calendar")) {
                if calendar.authorized {
                    Label(L("Calendar is connected"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Button(calendar.denied ? L("Allow access in System Settings") : L("Connect Calendar")) {
                        calendar.requestAccess()
                    }
                }
            }

            Section {
                HStack {
                    Text(verbatim: "Lappet")
                        .font(.headline)
                    Text(AppInfo.version)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(L("Quit Lappet")) { NSApp.terminate(nil) }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 640)
        .onReceive(recheck) { _ in trusted = AXIsProcessTrusted() }
    }
}
