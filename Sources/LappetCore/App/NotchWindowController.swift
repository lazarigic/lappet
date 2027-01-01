import AppKit
import Combine
import SwiftUI

/// Borderless panel that floats above the menu bar, on every Space and over full-screen apps.
/// It takes keyboard focus only when a text field inside is clicked, without activating the app.
final class NotchPanel: NSPanel {
    var allowKey = false

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 200, height: 32),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered,
                   defer: false)
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
    }

    override var canBecomeKey: Bool { allowKey }
    override var canBecomeMain: Bool { false }

    // Never let AppKit push the panel below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Hosting view that turns two-finger swipes on the closed notch into gestures.
final class NotchHostingView<Content: View>: NSHostingView<Content> {
    var onSwipe: ((CGFloat, CGFloat) -> Bool)?
    private var accumulated = CGSize.zero
    private var fired = false

    override func scrollWheel(with event: NSEvent) {
        guard let onSwipe, event.hasPreciseScrollingDeltas else {
            super.scrollWheel(with: event)
            return
        }
        if event.phase == .began {
            accumulated = .zero
            fired = false
        }
        accumulated.width += event.scrollingDeltaX
        accumulated.height += event.scrollingDeltaY
        if !fired && (abs(accumulated.width) > 36 || abs(accumulated.height) > 30) {
            fired = onSwipe(accumulated.width, accumulated.height)
            if fired { return }
        }
        if event.phase == .ended || event.phase == .cancelled { accumulated = .zero }
        super.scrollWheel(with: event)
    }
}

@MainActor
final class NotchWindowController {
    let vm: NotchViewModel
    var onOpenSettings: () -> Void = {}

    private let panel = NotchPanel()
    private let settings: AppSettings
    private let services: Services
    private let hotKeys = HotKeys()

    private var bag = Set<AnyCancellable>()
    private var monitors: [Any] = []
    private var observers: [NSObjectProtocol] = []
    private var pollTimer: Timer?
    private var appliedSize: CGSize = .zero
    private var settleWork: DispatchWorkItem?
    private var dragChangeCount = 0
    private var chargingUntil: Date?
    private var lastPlaying: Date?
    private var meetingTimer: Timer?

    init(settings: AppSettings, services: Services) {
        self.settings = settings
        self.services = services
        self.vm = NotchViewModel(settings: settings)

        let root = NotchRootView(vm: vm, services: services,
                                 openSettings: { [weak self] in self?.openSettings() })
        let host = NotchHostingView(rootView: root)
        host.sizingOptions = []
        host.onSwipe = { [weak self] dx, dy in
            MainActor.assumeIsolated { self?.swipe(dx: dx, dy: dy) ?? false }
        }
        panel.contentView = host
    }

    func show() {
        syncWindow(force: true)
        panel.orderFrontRegardless()
        bind()
        installMonitors()
        hotKeys.onPress = { [weak self] index in
            guard let self, self.settings.tabs.indices.contains(index) else { return }
            self.vm.show(tab: self.settings.tabs[index], toggle: true)
        }
    }

    func toggle(pinned: Bool) {
        vm.toggle(pinned: pinned)
    }

    private func openSettings() {
        vm.collapse()
        onOpenSettings()
    }

    // MARK: Bindings

    private func bind() {
        vm.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.syncWindow(force: false) }
            .store(in: &bag)

        vm.$isExpanded
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] expanded in
                guard let self else { return }
                self.panel.allowKey = expanded
                if expanded {
                    self.services.calendar.reload()
                    self.services.tray.prune()
                    self.services.notes.refreshReminders()
                    self.services.weather.refreshIfStale()
                    self.services.claude.refresh()
                    self.services.sound.refresh()
                    self.services.appTime.refresh()
                } else {
                    if self.vm.tab == .sessions { self.services.claude.markSeen() }
                    self.giveBackKeyboard()
                }
                self.recomputeActivity()
            }
            .store(in: &bag)

        // Going to another workspace means you have seen the list. `vm.tab` is still the old one here.
        vm.$tab
            .dropFirst()
            .sink { [weak self] next in
                guard let self, self.vm.isExpanded, self.vm.tab == .sessions, next != .sessions else { return }
                self.services.claude.markSeen()
            }
            .store(in: &bag)

        let s = services
        Publishers.MergeMany(
            s.media.$now.map { _ in () }.eraseToAnyPublisher(),
            settings.objectWillChange.map { _ in () }.eraseToAnyPublisher(),
            s.timers.$timers.map { _ in () }.eraseToAnyPublisher(),
            s.timers.$pomodoro.map { _ in () }.eraseToAnyPublisher(),
            s.hud.$event.map { _ in () }.eraseToAnyPublisher(),
            s.headphones.$connected.map { _ in () }.eraseToAnyPublisher(),
            s.calendar.$entries.map { _ in () }.eraseToAnyPublisher(),
            s.claude.$unseen.map { _ in () }.eraseToAnyPublisher(),
            s.wellbeing.$reminderUntil.map { _ in () }.eraseToAnyPublisher()
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] in self?.recomputeActivity() }
        .store(in: &bag)

        s.battery.$plugInCount
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.showCharging() }
            .store(in: &bag)

        settings.$claudeSessions
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] enabled in self?.services.claude.update(enabled: enabled) }
            .store(in: &bag)
        settings.$appTime
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] enabled in self?.services.appTime.update(enabled: enabled) }
            .store(in: &bag)
        Publishers.CombineLatest3(settings.$claudeSessions, settings.$wellbeing, settings.$macWorkspace)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                let tabs = self.settings.tabs
                if !tabs.contains(self.vm.tab) { self.vm.tab = .home }
                // Lappet takes only as many shortcuts as there are workspaces.
                self.hotKeys.register(count: tabs.count)
                self.syncWindow(force: false)
            }
            .store(in: &bag)
        // No break reminder in the middle of a meeting.
        services.wellbeing.isBusy = { [weak self] in
            self?.services.calendar.entries.contains { !$0.isAllDay && $0.isNow(Date()) } ?? false
        }

        settings.$hideFromCapture
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] hidden in self?.panel.sharingType = hidden ? .none : .readOnly }
            .store(in: &bag)

        // Turning the button off, or running low on battery, lets the Mac sleep again.
        settings.$keepAwakeButton
            .receive(on: RunLoop.main)
            .sink { [weak self] shown in if !shown { self?.services.awake.set(false) } }
            .store(in: &bag)
        Publishers.CombineLatest3(s.battery.$hasBattery, s.battery.$onAC, s.battery.$percent)
            .receive(on: RunLoop.main)
            .sink { [weak self] hasBattery, onAC, percent in
                if KeepAwake.shouldLetGo(hasBattery: hasBattery, onAC: onAC, percent: percent) {
                    self?.services.awake.set(false)
                }
            }
            .store(in: &bag)

        // A finished timer opens the Timer workspace with Stop / Repeat.
        s.timers.$finished
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] finished in
                guard let self else { return }
                if finished != nil {
                    self.vm.show(tab: .timer, toggle: false)
                } else if self.vm.isPinned && self.vm.tab == .timer {
                    // The alert timed out while nobody looked: fold the notch back.
                    self.vm.collapse()
                }
            }
            .store(in: &bag)

        let meeting = Timer(timeInterval: 20, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.recomputeActivity() }
        }
        RunLoop.main.add(meeting, forMode: .common)
        meetingTimer = meeting

        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.vm.geometry = .current()
                self.syncWindow(force: true)
            }
        })
        observers.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification,
                                            object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.vm.isEditing = true }
        })
        observers.append(center.addObserver(forName: NSWindow.didResignKeyNotification,
                                            object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.vm.isEditing = false }
        })

        // Lets scripts drive the notch: `Lappet --send <command>` posts this distributed notification.
        observers.append(DistributedNotificationCenter.default().addObserver(
            forName: RemoteCommand.notification, object: nil, queue: .main
        ) { [weak self] note in
            let command = note.object as? String ?? ""
            MainActor.assumeIsolated { self?.handle(command: command) }
        })
    }

    /// The whole scripting surface. To add a command, add a case here and a row to docs/scripting.md.
    func handle(command: String) {
        let parts = command.split(separator: ":", maxSplits: 1).map(String.init)
        let verb = parts.first ?? ""
        let argument = parts.count > 1 ? parts[1] : ""
        switch verb {
        case "open":
            // "open" or "open:<home|tray|clipboard|notes|timer|sessions|health|mac>"
            guard let tab = argument.isEmpty ? NotchTab.home : NotchTab(rawValue: argument),
                  settings.tabs.contains(tab) else { break }
            vm.show(tab: tab, toggle: false)
        case "close":
            vm.collapse()
        case "toggle", "":
            vm.toggle(pinned: true)
        case "timer":
            // "timer:<minutes>" or "timer:<minutes>:<name>"
            let fields = argument.split(separator: ":", maxSplits: 1).map(String.init)
            guard let minutes = fields.first.flatMap(Double.init), minutes > 0, minutes <= 24 * 60 else { break }
            let name = fields.count > 1 ? fields[1] : L("%lld min timer", Int(minutes.rounded()))
            services.timers.start(name: name, duration: minutes * 60)
        case "awake":
            // "awake" switches, "awake:on" and "awake:off" set it
            guard settings.keepAwakeButton else { break }
            services.awake.set(argument.isEmpty ? !services.awake.isOn : argument == "on")
        case "connect":
            if argument == "calendar" { services.calendar.requestAccess() }
            if argument == "reminders" { services.notes.connectReminders(prompt: true) }
        case "preview":
            preview(argument)
        case "quit":
            NSApp.terminate(nil)
        default:
            NSLog("Lappet: unknown command \(command)")
        }
    }

    /// Shows a live activity without the real hardware event, to see how it looks.
    private func preview(_ name: String) {
        switch name {
        case "headphones": services.headphones.announce(name: "AirPods Pro", battery: 90)
        case "charging": showCharging()
        case "timer": services.timers.start(name: L("Preview"), duration: 5)
        case "session": services.claude.preview()
        case "break": services.wellbeing.showReminder()
        default: break
        }
    }

    /// When the notch closes while a text field had focus, hand the keyboard back to the app below.
    private func giveBackKeyboard() {
        guard panel.isKeyWindow else { return }
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    // MARK: Gestures

    private func swipe(dx: CGFloat, dy: CGFloat) -> Bool {
        guard settings.swipeGestures, !vm.isExpanded else { return false }
        if abs(dx) > abs(dy) {
            guard services.media.now.hasContent else { return false }
            // Natural scrolling: fingers moving left give a positive delta.
            if dx > 0 { services.media.previousTrack() } else { services.media.nextTrack() }
            settings.haptic()
            return true
        }
        if dy < 0 {
            vm.toggle(pinned: false)
            return true
        }
        return false
    }

    // MARK: Live activities

    private func showCharging() {
        guard settings.chargingActivity else { return }
        chargingUntil = Date().addingTimeInterval(4)
        recomputeActivity()
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.1) { [weak self] in
            MainActor.assumeIsolated { self?.recomputeActivity() }
        }
    }

    private func recomputeActivity() {
        let now = Date()
        let s = services
        var next: LiveActivity = .none

        let info = s.media.now
        let playing = info.isPlaying && info.hasContent
        if playing { lastPlaying = now }
        let recentlyPlaying = lastPlaying.map { now.timeIntervalSince($0) < 4 } ?? false

        if s.hud.event != nil {
            next = .hud
        } else if s.headphones.connected != nil && settings.bluetoothActivity {
            next = .headphones
        } else if let until = chargingUntil, until > now, settings.chargingActivity {
            next = .charging
        } else if settings.claudeSessions && settings.sessionActivity, let news = s.claude.announcement(at: now) {
            next = .session
            // A finished turn leaves again after a moment; a waiting session stays until you look.
            if news.session.status == .finished {
                DispatchQueue.main.asyncAfter(deadline: .now() + ClaudeSessions.finishedDisplay) { [weak self] in
                    MainActor.assumeIsolated { self?.recomputeActivity() }
                }
            }
        } else if settings.wellbeing, let until = s.wellbeing.reminderUntil, until > now {
            next = .breakDue
            DispatchQueue.main.asyncAfter(deadline: .now() + until.timeIntervalSince(now) + 0.1) { [weak self] in
                MainActor.assumeIsolated { self?.recomputeActivity() }
            }
        } else if settings.timerActivity && s.timers.hasRunning {
            next = .timer
        } else if settings.mediaActivity && info.hasContent && (playing || recentlyPlaying) {
            next = .media
            if !playing {
                DispatchQueue.main.asyncAfter(deadline: .now() + 4.1) { [weak self] in
                    MainActor.assumeIsolated { self?.recomputeActivity() }
                }
            }
        } else if settings.meetingActivity && upcomingMeeting(at: now) != nil {
            next = .meeting
        }
        if vm.activity != next { vm.activity = next }
    }

    private func upcomingMeeting(at now: Date) -> CalendarService.Entry? {
        services.calendar.entries.first { entry in
            !entry.isAllDay && entry.start > now && entry.start.timeIntervalSince(now) <= 10 * 60
        }
    }

    // MARK: Window frame

    private func frame(for size: CGSize) -> NSRect {
        let g = vm.geometry
        return NSRect(x: (g.notchMidX - size.width / 2).rounded(),
                      y: g.screenFrame.maxY - size.height,
                      width: size.width,
                      height: size.height)
    }

    /// Grows the window immediately; shrinks it only after the closing animation is done.
    private func syncWindow(force: Bool) {
        let target = vm.windowSize
        guard force || target != appliedSize else { return }
        appliedSize = target
        settleWork?.cancel()
        let current = panel.frame.size
        if force || (target.width >= current.width && target.height >= current.height) {
            panel.setFrame(frame(for: target), display: true)
            return
        }
        let union = CGSize(width: max(current.width, target.width), height: max(current.height, target.height))
        panel.setFrame(frame(for: union), display: true)
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.panel.setFrame(self.frame(for: self.appliedSize), display: true)
            }
        }
        settleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    // MARK: Pointer tracking

    private func shapeRect() -> NSRect {
        let size = vm.shapeSize
        let g = vm.geometry
        return NSRect(x: g.notchMidX - size.width / 2, y: g.screenFrame.maxY - size.height,
                      width: size.width, height: size.height)
    }

    /// The panel and, when it is open, the bar with the workspaces below it.
    private func covers(_ point: NSPoint, margin: CGFloat) -> Bool {
        Self.covers(point, shape: shapeRect(), dock: vm.showsDock ? vm.dockSize : nil, margin: margin)
    }

    nonisolated static func covers(_ point: NSPoint, shape: NSRect, dock: CGSize?, margin: CGFloat) -> Bool {
        if shape.insetBy(dx: -margin, dy: -margin).contains(point) { return true }
        guard let dock else { return false }
        return NSRect(x: shape.midX - dock.width / 2, y: shape.minY - NotchViewModel.dockGap - dock.height,
                      width: dock.width, height: dock.height)
            .insetBy(dx: -margin, dy: -margin).contains(point)
    }

    private func installMonitors() {
        let moveMask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: moveMask, handler: { [weak self] event in
            let dragging = event.type == .leftMouseDragged
            MainActor.assumeIsolated { self?.pointerMoved(dragging: dragging) }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: moveMask, handler: { [weak self] event in
            let dragging = event.type == .leftMouseDragged
            MainActor.assumeIsolated { self?.pointerMoved(dragging: dragging) }
            return event
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseDownElsewhere() }
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseUpElsewhere() }
        }) { monitors.append(m) }
        // A text view needs a key window to take the first click: make the panel key just before it.
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown], handler: { [weak self] event in
            MainActor.assumeIsolated { self?.prepareKeyFocus(for: event) }
            return event
        }) { monitors.append(m) }
        // Esc closes the notch while typing in it.
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.keyDown], handler: { [weak self] event in
            if event.keyCode == 53 {
                MainActor.assumeIsolated { self?.vm.collapse() }
                return nil
            }
            return event
        }) { monitors.append(m) }

        let timer = Timer(timeInterval: 0.12, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        timer.tolerance = 0.04
        RunLoop.main.add(timer, forMode: .common)
        pollTimer = timer
    }

    private func prepareKeyFocus(for event: NSEvent) {
        guard event.window === panel, vm.isExpanded, !panel.isKeyWindow,
              let content = panel.contentView else { return }
        let point = content.convert(event.locationInWindow, from: nil)
        if content.hitTest(point) is NSText {
            panel.makeKey()
        }
    }

    private func pointerMoved(dragging: Bool) {
        let point = NSEvent.mouseLocation
        if dragging && !vm.dropMode {
            let pasteboard = NSPasteboard(name: .drag)
            let types = pasteboard.types ?? []
            if pasteboard.changeCount != dragChangeCount && types.contains(.fileURL)
                && shapeRect().insetBy(dx: -24, dy: -24).contains(point) {
                vm.beginDropMode()
            }
        }
        evaluate(point)
    }

    private func poll() {
        if vm.dropMode && NSEvent.pressedMouseButtons & 1 == 0 {
            vm.endDropMode(showTray: false)
        }
        evaluate(NSEvent.mouseLocation)
    }

    private func evaluate(_ point: NSPoint) {
        vm.pointer(inside: covers(point, margin: vm.isExpanded ? 12 : 6))
    }

    private func mouseDownElsewhere() {
        dragChangeCount = NSPasteboard(name: .drag).changeCount
        // Global monitors only see clicks in other apps, so this click was outside the notch.
        if vm.isExpanded && vm.holds.isEmpty && !vm.dropMode && !covers(NSEvent.mouseLocation, margin: 0) {
            vm.collapse()
        }
    }

    private func mouseUpElsewhere() {
        if vm.dropMode {
            vm.endDropMode(showTray: false)
        }
    }
}

/// Every service the notch shows, created once by the app delegate.
@MainActor
struct Services {
    let media: MediaController
    let calendar: CalendarService
    let tray: TrayStore
    let clipboard: ClipboardStore
    let battery: BatteryMonitor
    let notes: NotesStore
    let timers: TimerStore
    let hud: SystemHUD
    let headphones: HeadphonesMonitor
    let converter: FileConverter
    let weather: WeatherService
    let claude: ClaudeSessions
    let awake: KeepAwake
    let wellbeing: WellbeingStore
    let system: SystemMonitor
    let appTime: AppUsageStore
    let launcher: LauncherStore
    let sound: SoundSwitches

    /// The one place that decides where the data comes from. Swap a source or a provider here.
    /// With `demo` every service that would read personal data gets sample content instead.
    static func make(settings: AppSettings, demo: Bool) -> Services {
        Services(
            media: MediaController(demo: demo),
            calendar: CalendarService(source: demo ? DemoCalendarSource() : EventKitCalendarSource()),
            tray: TrayStore(demo: demo),
            clipboard: ClipboardStore(settings: settings, demo: demo),
            battery: BatteryMonitor(demo: demo),
            notes: NotesStore(demo: demo),
            timers: TimerStore(settings: settings, demo: demo),
            hud: SystemHUD(settings: settings),
            headphones: HeadphonesMonitor(),
            converter: FileConverter(),
            weather: WeatherService(provider: OpenMeteoProvider(), demo: demo),
            claude: ClaudeSessions(settings: settings, demo: demo),
            awake: KeepAwake(demo: demo),
            wellbeing: WellbeingStore(settings: settings, demo: demo),
            system: SystemMonitor(demo: demo),
            appTime: AppUsageStore(demo: demo),
            launcher: LauncherStore(),
            sound: SoundSwitches(demo: demo))
    }
}
