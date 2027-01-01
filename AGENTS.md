# AGENTS.md

Guidance for coding agents (and people) changing Lappet. Read this before you edit.

Lappet is a macOS menu bar app: a borderless panel that sits over the MacBook notch and grows into
a panel with up to eight workspaces, switched from a bar below it. Three are optional: Claude Code
sessions, Health and This Mac. Swift 5.10, SwiftUI inside AppKit, macOS 14 or later, no package
dependencies.

## Commands

```bash
swift build                              # compile
swift test                               # unit tests (pure logic and the translation table)
scripts/build.sh                         # build/Lappet.app: app + Now Playing helper + icon, ad-hoc signed
open build/Lappet.app --args --demo      # run with sample data
build/Lappet.app/Contents/MacOS/Lappet --send open:notes   # drive the running app
build/Lappet.app/Contents/MacOS/Lappet --send quit
scripts/release.sh                       # build/release: the zip files and checksums of a release
scripts/capture.sh                       # regenerate docs/*.png and docs/demo.gif (demo mode)
```

Always run the bundle, never `swift run`: the helper, icon, translations and permission texts are
only in the bundle.

### Check your work in demo mode

**Run the app with `--demo` when you verify a change.** Without it, the app asks the person at the
keyboard for Location on first launch, reads their real calendar, clipboard and music, and can
create a Reminders list. Do not launch it without `--demo`, do not run
`scripts/build.sh --install`, and do not reset permissions with `tccutil` unless the user asked for
exactly that.

To see a change:

1. `scripts/build.sh`
2. `open -n build/Lappet.app --args --demo --stage` (the stage is a plain backdrop over every
   screen, so nothing else on the desktop is visible)
3. `build/Lappet.app/Contents/MacOS/Lappet --send open:<workspace>`
4. `screencapture -x -R"$(build/record rect 1000 380)" /tmp/lappet.png` and look at the image
   (`swiftc -O scripts/record.swift -o build/record` builds that tool; it needs Screen Recording
   permission for your terminal)
5. `build/Lappet.app/Contents/MacOS/Lappet --send quit`

Only one copy can own the notch at a time: if Lappet is already running, quit it first and start
it again when you are done.

## Code map

```
Package.swift                 one library target (LappetCore), one executable (Lappet), tests
Sources/Lappet/main.swift     calls LappetApp.run()
Sources/LappetCore/
  App/
    LappetApp.swift           entry point, RunMode (--demo, --stage), AppDefaults, RemoteCommand, L() and AppLocale
    AppDelegate.swift         builds Services, starts them, status bar menu, Settings window
    AppSettings.swift         user settings (UserDefaults-backed, published)
    NotchModel.swift          NotchGeometry, NotchTab (the workspaces), LiveActivity, NotchViewModel (open/close, sizes)
    NotchWindowController.swift  the panel window, pointer tracking, live activity priority,
                              command handler, and `Services` + `Services.make` (where sources are chosen)
    NotchShape.swift          the outline of the notch and the open panel
  Services/
    MediaController.swift     Now Playing through the helper process; demo playlist
    CalendarService.swift     CalendarSource protocol, EventKitCalendarSource, MeetingLinks
    WeatherService.swift      WeatherProvider protocol, OpenMeteoProvider, location handling, WeatherCode
    NotesTimers.swift         NotesStore (notes, tasks, Reminders sync), TimerStore (timers, Pomodoro)
    Stores.swift              TrayStore, ClipboardStore, BatteryMonitor
    SystemHUD.swift           volume/brightness indicator, media key tap, HeadphonesMonitor, HotKeys
    FileConverter.swift       image/video/audio conversion
    ClaudeSessions.swift      the list from `claude agents --json`, what is news, going to a session
    KeepAwake.swift           the keep-awake power assertion
    Wellbeing.swift           breaks, water and quiet minutes, break reminder, breathing
    MacActivity.swift         SystemMonitor (processor, memory, disk), AppUsageStore (time per app)
    HomeTools.swift           LauncherStore, SoundSwitches (mute), ScreenSwitch, DayProgress
  Views/
    NotchRootView.swift       root view, closed-notch live activities, small shared views
    ExpandedView.swift        header (title, weather, battery, pin, settings) and the workspace switch
    DockBar.swift             the bar with the workspaces below the panel, the panel's background
    HomeView.swift            the dashboard: eight cells in two rows
    MirrorWeatherViews.swift  camera mirror and the small weather views
    HealthMacViews.swift      the Health and This Mac workspaces
    TrayViews.swift           tray, drop targets, clipboard
    NotesTimerViews.swift     notes, tasks, timers, Pomodoro
    SessionsView.swift        Claude Code sessions, in the panel and beside the closed notch
    SettingsView.swift        the Settings window
  Demo/
    DemoData.swift            all sample content, DemoCalendarSource
    StageBackdrop.swift       the --stage backdrop
Helper/
  LappetMediaBridge.m         Objective-C library that talks to the private MediaRemote framework
  lappet-media.pl             loads that library into /usr/bin/perl
Resources/
  Info.plist                  bundle info and the permission texts (English)
  en.lproj/                   empty on purpose: English strings are the keys
  Lappet.entitlements         used only for Developer ID builds
  sr-Latn.lproj/              Serbian: Localizable.strings and InfoPlist.strings
scripts/
  build.sh                    assembles and signs the app bundle
  release.sh                  release files: zip, stable-name zip, checksums; optional notarization
  make_button.swift           draws the README download button (docs/download.svg)
  make_icon.swift             draws the icon in code (docs/icon.png is a 512 px copy for the README)
  capture.sh, record.swift    README media from demo mode
Tests/LappetCoreTests/        XCTest
docs/                         README images, building.md (build, demo mode, releases), scripting.md
install.sh                    the one-line installer; downloads and verifies the latest release
```

How the pieces talk: every service is an `ObservableObject` owned by `Services`. Views observe the
services. `NotchWindowController` owns the window, decides which live activity shows
(`recomputeActivity`) and resizes the window from `NotchViewModel`. Nothing else is global except
`AppSettings.shared`.

## Rules of the house

* **Strings.** Every user-facing string goes through `L("English text")`. The English text is the
  key. Add the Serbian value to `Resources/sr-Latn.lproj/Localizable.strings` in the same change;
  `swift test` fails if a key is missing, unused, or has different placeholders, in any
  language folder under `Resources/`. Use `%@` and
  `%lld` placeholders. Numbers alone use `Text(verbatim:)`.
* **Demo mode stays honest.** Any service that reads personal data takes a `demo` flag and uses
  `DemoData` instead. Sample content must be obviously made up. If you add a data source, add its
  demo path in the same change, or screenshots will leak real data.
* **Privacy is documented.** If a change makes the app read something new, ask for a permission,
  or send anything off the Mac, update the Permissions and "What leaves your Mac" sections of the
  README and the texts in `Info.plist` (and `sr-Latn.lproj/InfoPlist.strings`).
* **Settings** go through `AppDefaults.store`, never `UserDefaults.standard`, so demo mode cannot
  touch real settings. A setting that changes the system (a login item, a key tap) must do
  nothing in demo mode, like `setLaunchAtLogin` in `AppSettings.swift`.
* **Files** are written through `DiskStore.write` (in `LappetApp.swift`), which keeps writes in
  order and is flushed when the app quits.
* **Main actor.** Services and view models are `@MainActor`. Callbacks from system frameworks hop
  back with `DispatchQueue.main.async { MainActor.assumeIsolated { … } }`, as the existing code
  does. Pure helpers that tests call are `nonisolated static`.
* **No dependencies** unless the user asks. No absolute paths, names, addresses or coordinates in
  the repository.
* **Text style.** In text people read (README, UI strings, comments), no long dashes; use a comma,
  a colon or two sentences.

## Recipes

### 1. Add a workspace

A workspace is a tab in the open panel. Example: a "Links" workspace.

1. `App/NotchModel.swift`: add a case to `NotchTab` and give it a `title` (through `L`) and an SF
   Symbol in `symbol`. The tab bar, the status bar menu, the `open:<name>` command and the
   ⌃⌘number shortcut all come from `NotchTab.allCases`, filtered by `AppSettings.tabs`, which is
   where a workspace that can be turned off is left out. (`HotKeys` in `SystemHUD.swift` has key
   codes for eight tabs; add more there if you pass eight, and check that the bar still fits.)
2. If it has state, write a service: an `@MainActor final class LinksStore: ObservableObject` in
   `Services/`, with `init(demo: Bool)`. Add it to the `Services` struct and to `Services.make` in
   `NotchWindowController.swift`.
3. Write the view in `Views/`, for example `struct LinksView: View` taking
   `@ObservedObject var links: LinksStore`. Wrap content in `Card { … }` to match the other
   workspaces. The content area is about 816 by 224 points; the panel size is
   `NotchViewModel.expandedBody`.
4. `Views/ExpandedView.swift`: add `case .links: LinksView(links: services.links)` to the switch.
5. Add sample content to `DemoData` and use it when `demo` is true.
6. Add the new strings to the Serbian table. Add the tab to `scripts/capture.sh` if you want a
   screenshot, and describe the workspace in the README.
7. To refresh the data each time the panel opens, add a line to the `vm.$isExpanded` sink in
   `NotchWindowController.bind()`, next to `services.calendar.reload()`.

### 2. Swap the calendar source

Home and the meeting countdown read events through `CalendarSource`
(`Services/CalendarService.swift`):

```swift
@MainActor
protocol CalendarSource: AnyObject {
    var access: CalendarAccess { get }                                  // .granted, .denied, .notDetermined
    func requestAccess(completion: @escaping @MainActor () -> Void)     // ask, or open the right settings
    func events(from start: Date, to end: Date) -> [CalendarService.Entry]
    var onChange: (@MainActor () -> Void)? { get set }                  // call when your data changes
}
```

To read from somewhere else (a Google Calendar API client, an `.ics` feed, a command line tool
that prints JSON):

1. Write `final class MyCalendarSource: CalendarSource`. `events(from:to:)` is called on the main
   thread once a minute and whenever the panel opens, so it must return quickly: fetch in the
   background on your own schedule, keep the latest result in a property, return that property,
   and call `onChange?()` when a fetch finishes.
2. Build each `CalendarService.Entry` with a stable `id`, the times, a color, and `joinURL`
   (use `MeetingLinks.first(in:)` to find a video link in free text; add your own hosts to
   `MeetingLinks.hosts`).
3. If your source needs no permission, return `.granted` from `access` and call `completion()`
   straight away in `requestAccess`, like `DemoCalendarSource` in `Demo/DemoData.swift`, which is
   the smallest working example.
4. In `Services.make`, replace `EventKitCalendarSource()` with your source. Keep
   `DemoCalendarSource()` for demo mode.
5. If the app no longer uses EventKit for events, remove the calendar keys from `Info.plist` and
   update the README permissions table. If your source talks to the network, add it to "What
   leaves your Mac".

`CalendarService.upcoming` does the filtering and sorting and is covered by tests; you do not
need to sort.

### 3. Change the weather provider

Weather goes through `WeatherProvider` (`Services/WeatherService.swift`):

```swift
protocol WeatherProvider: Sendable {
    func forecast(latitude: Double, longitude: Double, place: String,
                  completion: @escaping @Sendable (Result<WeatherService.Snapshot, WeatherError>) -> Void)
}
```

1. Write a `struct MyProvider: WeatherProvider`. The coordinates you receive are already rounded
   to 0.1 degrees; do not ask for more precise ones. Call `completion` once, on any queue.
2. Fill a `WeatherService.Snapshot`. Temperatures are plain numbers in the unit you choose; follow
   `WeatherUnits.current` (Fahrenheit and mph where the region uses them) and set `windUnit` to
   the label to show. `code` values are WMO weather codes, which is what `WeatherCode.symbol` and
   `WeatherCode.text` understand: map your provider's condition names to the nearest WMO code
   (0 clear, 2 partly cloudy, 3 overcast, 45 fog, 61 rain, 71 snow, 95 thunderstorm, and so on).
   `hours` are the next hours from now; `days` start tomorrow, because today is `high` and `low`.
3. Keep the decoding in a `static func snapshot(from data: Data, …)` so it can be tested with a
   fixture, the way `OpenMeteoProvider.snapshot(from:)` is in `Tests/LappetCoreTests/WeatherTests.swift`.
4. In `Services.make`, pass your provider to `WeatherService(provider:demo:)`.
5. If it needs an API key, read it from the environment or from `AppDefaults.store` with a field
   in `SettingsView`. Never commit a key.
6. Update the weather footer string in `SettingsView.swift` (and its Serbian value), the
   "What leaves your Mac" section of the README and `THIRD_PARTY_NOTICES.md`.

Location handling (the prompt, rounding, the typed city) stays in `WeatherService` and does not
change.

### 4. Add a live activity

A live activity is what shows on both sides of the closed notch. Example: a "recording" dot while
some condition is true.

1. `App/NotchModel.swift`: add a case to `LiveActivity`, and its side width in
   `NotchViewModel.activitySide` (points on each side of the notch; existing ones use about 48 to 118).
2. `App/NotchWindowController.swift`, `recomputeActivity()`: add a branch that sets
   `next = .yourCase` when it should show. The `if`/`else if` order is the priority: volume and
   brightness first, then headphones, charging, Claude Code sessions, break reminder, timers, music,
   meeting.
3. In `bind()`, add the publisher that changes your condition to the `Publishers.MergeMany` list,
   so `recomputeActivity()` runs when it changes. For something short-lived, copy `showCharging()`:
   set an end date, recompute, and recompute again when it has passed.
4. `Views/NotchRootView.swift`, `CollapsedActivityView`: add your case to `leading` (left of the
   notch) and `trailing` (right). Keep each side to an icon or a few characters; the height is the
   notch height.
5. Optional: a toggle in `AppSettings` and `SettingsView` ("Live activities beside the notch"),
   and a `preview:<name>` case in `preview(_:)` so it can be seen without the real trigger.
6. Test it: `--send preview:<name>` in demo mode, then a screenshot.

### 5. Connect a workspace to another tool

There are two directions.

**Another tool drives Lappet.** The app listens for commands
(`NotchWindowController.handle(command:)`, sent with `Lappet --send <command>`, which posts the
distributed notification `lappet.command`). To add one, add a `case` to the `switch` there and a
row to the table in `docs/scripting.md`. Example, a command that adds a task from a script:

```swift
case "task":
    // "task:Buy milk"
    services.notes.addTodo(argument)
```

Then `Lappet --send "task:Buy milk"` works from a shell script, a Shortcut ("Run Shell Script"),
a Raycast or Alfred command, or a git hook. Commands arrive from any program running as the user,
so keep them harmless: no deleting, no running what the argument says.

**Lappet shows or changes data in another tool.** Put the integration in a service, not in a view.
The pattern for a command line tool that prints JSON (here, open pull requests from `gh`):

```swift
@MainActor
final class PullRequestStore: ObservableObject {
    struct PullRequest: Decodable, Identifiable, Sendable {
        let number: Int
        let title: String
        let url: URL
        var id: Int { number }
    }

    @Published private(set) var items: [PullRequest] = []
    private let demo: Bool

    init(demo: Bool = false) {
        self.demo = demo
    }

    func refresh() {
        if demo {
            items = DemoData.pullRequests   // add sample items to DemoData
            return
        }
        DispatchQueue.global(qos: .utility).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["gh", "pr", "list", "--author", "@me", "--json", "number,title,url"]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let decoded = (try? JSONDecoder().decode([PullRequest].self, from: data)) ?? []
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self.items = decoded }
            }
        }
    }
}
```

Wire it up like any workspace (recipe 1) and call `refresh()` when the panel opens (step 7 there).
An app started from Finder has a short `PATH`, so a tool installed with Homebrew may need its full
path, or a setting where the user enters it.

For an HTTP API use `URLSession` in the same shape: fetch in the background, decode into a
`Sendable` struct, publish on the main actor, sample data in demo mode. Keep tokens out of the
repository, and write down in the README what the integration sends and where.

To replace where tasks live (for example a task manager instead of Reminders), the calls to change
are in `NotesStore` in `Services/NotesTimers.swift`: `addTodo`, `toggle`, `remove`, `clearDone` and
`reloadReminders` are the only places that touch Reminders, each behind
`remindersState == .connected`. Point those at your tool and keep the local JSON path as the
fallback.

## Things that will surprise you

* **Now Playing is a private API.** `MediaController` starts `/usr/bin/perl` with
  `Helper/lappet-media.pl`, which loads `libLappetMedia.dylib`. The library prints one JSON object
  per line and reads commands (`toggle`, `next`, `prev`, `seek <seconds>`) on stdin. If a macOS
  update breaks it, the fix is in `Helper/LappetMediaBridge.m`; check
  [mediaremote-adapter](https://github.com/ungive/mediaremote-adapter) for how others adapted.
  The same goes for brightness (`DisplayServices` in `SystemHUD.swift`).
* **The open area is two shapes.** The panel and the bar below it count as one for the pointer
  (`NotchWindowController.covers`), so moving between them does not close the panel. Every
  workspace has the same size, so the bar never moves under the pointer.
* **The window is bigger than the shape.** The panel window grows at once and shrinks after the
  closing animation (`syncWindow`). Pointer tracking uses `shapeRect()`, not the window frame.
* **Claude Code sessions.** Status comes only from `claude agents --json`, which is documented.
  The files in `~/.claude` are not a stable format: do not parse them, and do not write there.
* **Keyboard focus.** The panel is non-activating and only becomes key when a text field inside is
  clicked (`prepareKeyFocus`), so typing in Notes does not steal focus from the app below until
  then.
* **Ad-hoc signing forgets permissions.** Each rebuild is a new signature, and macOS asks again.
  See `docs/building.md` for signing with a certificate.
* **Tests cannot see the bundle.** `L()` falls back to the English key outside the app bundle, so
  tests always see English.
