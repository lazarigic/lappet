import SwiftUI

/// Everything at a glance: two rows of four, divided by thin lines.
struct HomeView: View {
    @ObservedObject var vm: NotchViewModel
    let services: Services

    var body: some View {
        VStack(spacing: 11) {
            HStack(spacing: 16) {
                MusicCell(media: services.media).homeCell()
                line
                AgendaCell(calendar: services.calendar, weather: services.weather).homeCell()
                line
                TasksCell(notes: services.notes) { open(.notes) }.homeCell()
                line
                Group {
                    if vm.mirrorOn {
                        MirrorTile(vm: vm)
                    } else {
                        WeatherCell(weather: services.weather)
                    }
                }
                .homeCell()
            }
            Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1)
            HStack(spacing: 16) {
                DayCell().homeCell()
                line
                LauncherCell(launcher: services.launcher, vm: vm).homeCell()
                line
                SwitchesCell(vm: vm, awake: services.awake, sound: services.sound).homeCell()
                line
                TimerCell(timers: services.timers) { open(.timer) }.homeCell()
            }
        }
    }

    private var line: some View {
        Rectangle().fill(Color.white.opacity(0.1)).frame(width: 1)
    }

    private func open(_ tab: NotchTab) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { vm.tab = tab }
    }
}

private extension View {
    func homeCell() -> some View {
        frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// A short message in a cell that has nothing to show, with an optional button.
private struct CellHint: View {
    let symbol: String
    let text: String
    var button: String?
    var action: () -> Void = {}

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white.opacity(0.35))
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .lineLimit(2)
            if let button {
                Button(button, action: action)
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.white.opacity(0.14)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Music

private struct MusicCell: View {
    @ObservedObject var media: MediaController
    @State private var scrubbing: Double?

    var body: some View {
        if media.now.hasContent {
            player
        } else {
            CellHint(symbol: "music.note",
                     text: media.helperFailed ? L("Now Playing is unavailable") : L("Nothing is playing"))
        }
    }

    private var player: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 10) {
                ArtworkView(image: media.artwork, size: 44, corner: 10)
                    .onTapGesture { media.openSourceApp() }
                    .help(media.now.appName.map { L("Open %@", $0) } ?? "")
                VStack(alignment: .leading, spacing: 2) {
                    Text(media.now.title)
                        .font(.system(size: 13, weight: .semibold))
                    Text(media.now.artist.isEmpty ? (media.now.appName ?? " ") : media.now.artist)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            progress
            HStack(spacing: 14) {
                ControlButton(symbol: "backward.fill", size: 13) { media.previousTrack() }
                ControlButton(symbol: media.now.isPlaying ? "pause.fill" : "play.fill", size: 18) {
                    media.togglePlayPause()
                }
                ControlButton(symbol: "forward.fill", size: 13) { media.nextTrack() }
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var progress: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let duration = media.now.duration
            let position = scrubbing ?? media.now.position(at: context.date)
            HStack(spacing: 6) {
                time(position)
                GeometryReader { geo in
                    let fraction = duration > 0 ? min(1, max(0, position / duration)) : 0
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.18))
                        Capsule().fill(media.accent).frame(width: max(4, geo.size.width * fraction))
                    }
                    .frame(height: scrubbing == nil ? 4 : 6)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                guard duration > 0 else { return }
                                scrubbing = min(1, max(0, value.location.x / geo.size.width)) * duration
                            }
                            .onEnded { _ in
                                if let target = scrubbing { media.seek(to: target) }
                                scrubbing = nil
                            })
                }
                time(duration)
            }
            .frame(height: 14)
        }
    }

    private func time(_ seconds: Double) -> some View {
        Text(formatTrackTime(seconds))
            .font(.system(size: 9, weight: .medium, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.5))
            .fixedSize()
    }
}

/// "3:07", "1:02:45".
func formatTrackTime(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds > 0 else { return "0:00" }
    let total = Int(seconds.rounded(.down))
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}

// MARK: - Agenda

/// The next hours of the day, with the meetings in place.
private struct AgendaCell: View {
    @ObservedObject var calendar: CalendarService
    @ObservedObject var weather: WeatherService

    var body: some View {
        if !calendar.authorized {
            CellHint(symbol: "calendar",
                     text: calendar.denied ? L("Calendar access was denied.") : L("Show today's meetings here."),
                     button: calendar.denied ? L("Open Settings") : L("Connect Calendar")) {
                calendar.requestAccess()
            }
        } else if let next = calendar.entries.first {
            TimelineView(.periodic(from: .now, by: 30)) { context in
                VStack(alignment: .leading, spacing: 7) {
                    heading(next, now: context.date)
                    if next.isAllDay {
                        Text(L("No more meetings today"))
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.55))
                    } else {
                        AgendaTimeline(entries: calendar.entries.filter { !$0.isAllDay }, now: context.date)
                    }
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text(L("No more events today"))
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let snap = weather.snapshot, !snap.hours.isEmpty { HourlyStrip(hours: snap.hours) }
                Spacer(minLength: 0)
            }
        }
    }

    private func heading(_ entry: CalendarService.Entry, now: Date) -> some View {
        HStack(spacing: 6) {
            Text(entry.title)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
            Text(status(entry, now: now))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(entry.isNow(now) ? .green : .cyan)
                .fixedSize()
            Spacer(minLength: 0)
            if let url = entry.joinURL {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Image(systemName: "video.fill")
                        .font(.system(size: 9, weight: .semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.green.opacity(0.85)))
                }
                .buttonStyle(.plain)
                .help(L("Join the meeting"))
            }
        }
        .frame(height: 18)
    }

    private func status(_ entry: CalendarService.Entry, now: Date) -> String {
        if entry.isAllDay { return L("All day") }
        if entry.isNow(now) { return L("Now") }
        return formatSpan(minutes: Int((entry.start.timeIntervalSince(now) / 60).rounded(.up)))
    }
}

/// Where a meeting sits on the strip, as fractions of its width.
enum AgendaScale {
    static let before: TimeInterval = 20 * 60
    static let span: TimeInterval = 3.5 * 3600

    static func position(_ date: Date, now: Date) -> Double {
        (date.timeIntervalSince(now) + before) / span
    }

    /// The visible part of an event, or `nil` when it is outside the strip.
    static func range(start: Date, end: Date, now: Date) -> ClosedRange<Double>? {
        let from = max(0, position(start, now: now)), to = min(1, position(end, now: now))
        return from < to ? from...to : nil
    }
}

private struct AgendaTimeline: View {
    let entries: [CalendarService.Entry]
    let now: Date

    private static let hour: DateFormatter = {
        let f = DateFormatter()
        f.locale = AppLocale.current
        f.setLocalizedDateFormatFromTemplate("j")
        return f
    }()

    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.locale = AppLocale.current
        f.dateStyle = .none
        f.timeStyle = .short
        return f
    }()

    private var hours: [Date] {
        let start = Calendar.current.dateInterval(of: .hour, for: now)?.start ?? now
        return (0...4).map { start.addingTimeInterval(Double($0) * 3600) }
            .filter { (0...0.94).contains(AgendaScale.position($0, now: now)) }
    }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack(alignment: .topLeading) {
                ForEach(hours, id: \.self) { date in
                    let x = w * AgendaScale.position(date, now: now)
                    Rectangle().fill(Color.white.opacity(0.14)).frame(width: 1, height: h).offset(x: x)
                    Text(Self.hour.string(from: date))
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.5))
                        .fixedSize()
                        .offset(x: x + 4)
                }
                ForEach(entries) { entry in
                    if let range = AgendaScale.range(start: entry.start, end: entry.end, now: now) {
                        let width = max(6, w * (range.upperBound - range.lowerBound) - 2)
                        Text(width > 44 ? entry.title : "")
                            .font(.system(size: 10, weight: .semibold))
                            .lineLimit(1)
                            .padding(.horizontal, 6)
                            .frame(width: width, height: h - 17, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(entry.color.opacity(0.42)))
                            .offset(x: w * range.lowerBound + 1, y: 17)
                            .help("\(entry.title)\n\(Self.time.string(from: entry.start)) - \(Self.time.string(from: entry.end))")
                    }
                }
                Capsule().fill(Color.red).frame(width: 2.5, height: h)
                    .offset(x: w * AgendaScale.position(now, now: now) - 1)
            }
        }
        .clipped()
    }
}

// MARK: - Tasks

private struct TasksCell: View {
    @ObservedObject var notes: NotesStore
    let openNotes: () -> Void

    var body: some View {
        let open = notes.todos.filter { !$0.done }
        VStack(alignment: .leading, spacing: 5) {
            Button(action: openNotes) {
                HStack(spacing: 6) {
                    Text(L("Tasks")).font(.system(size: 13, weight: .semibold))
                    if !open.isEmpty {
                        Text(verbatim: "\(open.count)")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.indigo))
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .frame(height: 18)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L("Open %@", NotchTab.notes.title))
            if open.isEmpty {
                CellHint(symbol: "checkmark.circle", text: L("Nothing left to do"))
            } else {
                ForEach(open.prefix(3)) { todo in
                    TodoRow(todo: todo, notes: notes)
                        .padding(.horizontal, 8)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.white.opacity(0.07)))
                }
            }
        }
    }
}

// MARK: - Weather

private struct WeatherCell: View {
    @ObservedObject var weather: WeatherService

    var body: some View {
        if let snap = weather.snapshot {
            Button(action: WeatherNow.openWeatherApp) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Image(systemName: WeatherCode.symbol(snap.code, isDay: snap.isDay))
                            .symbolRenderingMode(.multicolor)
                            .font(.system(size: 28))
                            .frame(width: 40)
                        Text(WeatherCode.degrees(snap.temp))
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .fixedSize()
                        Spacer(minLength: 0)
                        VStack(alignment: .leading, spacing: 4) {
                            fact("arrow.up", WeatherCode.degrees(snap.high))
                            fact("arrow.down", WeatherCode.degrees(snap.low))
                            fact("umbrella.fill", "\(snap.rainChance)%")
                        }
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(snap.place.isEmpty ? L("Forecast") : snap.place)
                            .font(.system(size: 13, weight: .semibold))
                        Text(WeatherCode.text(snap.code))
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    .lineLimit(1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(WeatherNow.details(snap) + "\n\n" + L("Click to open the Weather app"))
        } else {
            CellHint(symbol: "cloud.sun", text: weather.enabled ? L("Forecast unavailable") : L("Weather is off"))
        }
    }

    private func fact(_ symbol: String, _ value: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.cyan)
                .frame(width: 12)
            Text(verbatim: value)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .fixedSize()
        }
    }
}

// MARK: - The day

private struct DayCell: View {
    @ObservedObject var settings = AppSettings.shared

    private static let date: DateFormatter = {
        let f = DateFormatter()
        f.locale = AppLocale.current
        f.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return f
    }()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let day = DayProgress(now: RunMode.isDemo ? DemoData.dayTime(context.date) : context.date,
                                  startHour: settings.dayStart, endHour: settings.dayEnd)
            VStack(alignment: .leading, spacing: 0) {
                let date = Self.date.string(from: context.date)
                Text(date.prefix(1).uppercased() + date.dropFirst())
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(title(day))
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.top, 2)
                Spacer(minLength: 6)
                GeometryReader { geo in
                    let x = geo.size.width * day.fraction
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.14)).frame(height: 7)
                        Capsule()
                            .fill(LinearGradient(colors: [.orange, .yellow], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(7, x), height: 7)
                        Circle().fill(.white).frame(width: 13, height: 13)
                            .offset(x: min(max(0, x - 6.5), geo.size.width - 13))
                    }
                    .frame(maxHeight: .infinity)
                }
                .frame(height: 14)
                HStack {
                    Label { Text(verbatim: hour(settings.dayStart)) } icon: { Image(systemName: "sunrise.fill") }
                    Spacer()
                    Label { Text(verbatim: hour(settings.dayEnd)) } icon: { Image(systemName: "house.fill") }
                }
                .labelStyle(TightLabel())
                .font(.system(size: 10, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.55))
                .padding(.top, 5)
            }
        }
        .help(L("Your day runs between the hours set in Settings"))
    }

    private func title(_ day: DayProgress) -> String {
        switch day.part {
        case .before: return L("Starts in %@", formatSpan(minutes: day.minutesLeft))
        case .during: return L("%@ left", formatSpan(minutes: day.minutesLeft))
        case .after: return L("Done for today")
        }
    }

    private func hour(_ value: Int) -> String { formatHour(value) }
}

/// "9:00" or "9 AM", whichever the system uses.
func formatHour(_ hour: Int) -> String {
    let date = Calendar.current.startOfDay(for: Date()).addingTimeInterval(Double(hour) * 3600)
    return date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: AppLocale.current))
}

private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon; configuration.title }
    }
}

// MARK: - Launcher

private struct LauncherCell: View {
    @ObservedObject var launcher: LauncherStore
    @ObservedObject var vm: NotchViewModel
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 4)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(launcher.apps) { app in
                LauncherIcon(app: app) {
                    vm.collapse()
                    launcher.open(app)
                }
                .contextMenu { Button(L("Remove from Home")) { launcher.remove(app) } }
            }
            if launcher.apps.count < LauncherStore.limit {
                Button {
                    vm.collapse()
                    launcher.pick()
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.6))
                        .frame(width: 38, height: 38)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.25), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3])))
                        .frame(height: 46)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L("Add an app"))
            }
        }
        .frame(maxHeight: .infinity)
    }
}

private struct LauncherIcon: View {
    let app: LauncherStore.App
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(nsImage: app.icon)
                .resizable()
                .frame(width: 44, height: 44)
                .scaleEffect(hovering ? 1.1 : 1)
                .frame(height: 46)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
        .help(app.name)
        .accessibilityLabel(app.name)
    }
}

// MARK: - Switches

private struct SwitchesCell: View {
    @ObservedObject var vm: NotchViewModel
    @ObservedObject var awake: KeepAwake
    @ObservedObject var sound: SoundSwitches
    @ObservedObject var settings = AppSettings.shared
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 3)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            SwitchButton(symbol: sound.microphoneMuted == true ? "mic.slash.fill" : "mic.fill", title: L("Mic"),
                         on: sound.microphoneMuted == true, tint: .red,
                         help: sound.microphoneMuted == nil ? L("This microphone has no mute switch")
                            : sound.microphoneMuted == true ? L("Turn the microphone on")
                            : L("Mute the microphone for every app")) { sound.toggleMicrophone() }
                .disabled(sound.microphoneMuted == nil)
            SwitchButton(symbol: sound.speakersMuted == true ? "speaker.slash.fill" : "speaker.wave.2.fill",
                         title: L("Sound"), on: sound.speakersMuted == true, tint: .red,
                         help: sound.speakersMuted == nil ? L("This output has no mute switch")
                            : sound.speakersMuted == true ? L("Turn the sound on") : L("Mute the sound")) {
                sound.toggleSpeakers()
            }
            .disabled(sound.speakersMuted == nil)
            SwitchButton(symbol: "person.crop.square.fill", title: L("Mirror"), on: vm.mirrorOn, tint: .blue,
                         help: L("Mirror: check how you look before a call")) {
                withAnimation(.easeInOut(duration: 0.2)) { vm.mirrorOn.toggle() }
            }
            if settings.keepAwakeButton {
                SwitchButton(symbol: awake.isOn ? "cup.and.saucer.fill" : "cup.and.saucer", title: L("Awake"),
                             on: awake.isOn, tint: .orange,
                             help: awake.isOn ? L("Let this Mac sleep again")
                                : L("Keep this Mac awake (the screen may still turn off)")) { awake.toggle() }
            }
            SwitchButton(symbol: settings.hideFromCapture ? "eye.slash.fill" : "eye.fill", title: L("Private"),
                         on: settings.hideFromCapture, tint: .purple,
                         help: L("Hide Lappet from screen sharing and recordings")) { settings.hideFromCapture.toggle() }
            SwitchButton(symbol: "display", title: L("Screen off"), on: false, tint: .white,
                         help: L("Turn the screen off now")) {
                vm.collapse()
                ScreenSwitch.turnOff()
            }
        }
        .frame(maxHeight: .infinity)
    }
}

private struct SwitchButton: View {
    let symbol: String
    let title: String
    let on: Bool
    let tint: Color
    let help: String
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 50, height: 30)
                    .background(Capsule().fill(on ? tint : Color.white.opacity(hovering ? 0.2 : 0.11)))
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(on ? 0.95 : 0.6))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .opacity(enabled ? 1 : 0.35)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(title)
        .accessibilityValue(on ? L("On") : L("Off"))
    }
}

// MARK: - Timer

private struct TimerCell: View {
    @ObservedObject var timers: TimerStore
    let openTimer: () -> Void

    var body: some View {
        VStack(spacing: 4) {
            HStack(alignment: .center, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(verbatim: "\(timers.draftMinutes)")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(timers.draftMinutes)))
                        .animation(.snappy, value: timers.draftMinutes)
                    Text(L("min"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                }
                Spacer(minLength: 0)
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    if let next = timers.soonest(at: context.date) {
                        Button(action: openTimer) {
                            Text(formatClock(next.remaining))
                                .font(.system(size: 11, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.orange)
                                .padding(.horizontal, 8)
                                .frame(height: 22)
                                .background(Capsule().fill(Color.orange.opacity(0.18)))
                        }
                        .buttonStyle(.plain)
                        .help(next.title)
                    }
                }
                Button { timers.startDraft() } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 13, weight: .bold))
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Color.orange))
                        .foregroundStyle(.black)
                }
                .buttonStyle(.plain)
                .help(L("Start"))
            }
            MinuteDial(timers: timers)
        }
    }
}

/// A ruler of minutes: drag or scroll it under the marker.
private struct MinuteDial: View {
    @ObservedObject var timers: TimerStore
    @State private var startMinutes: Int?
    private let spacing: CGFloat = 10

    var body: some View {
        Canvas { context, size in
            let middle = size.width / 2
            let reach = Int(middle / spacing) + 1
            for minute in (timers.draftMinutes - reach)...(timers.draftMinutes + reach) where (1...180).contains(minute) {
                let x = middle + CGFloat(minute - timers.draftMinutes) * spacing
                let fade = 1 - abs(x - middle) / middle * 0.85
                let major = minute % 5 == 0, current = minute == timers.draftMinutes
                let height: CGFloat = current ? 32 : (major ? 24 : 16)
                let rect = CGRect(x: x - (current ? 1.5 : 1), y: 17 - height / 2, width: current ? 3 : 2, height: height)
                let color: Color = current ? .white : (minute < timers.draftMinutes ? .orange : .white.opacity(0.4))
                context.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(color.opacity(max(0.05, fade))))
                if major {
                    context.draw(Text(verbatim: "\(minute)").font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundColor(.white.opacity(0.65 * max(0.05, fade))), at: CGPoint(x: x, y: size.height - 7))
                }
            }
        }
        .overlay(ScrollCatcher { step in timers.adjustDraft(by: step) })
        .gesture(
            DragGesture(minimumDistance: 1)
                .onChanged { value in
                    let start = startMinutes ?? timers.draftMinutes
                    startMinutes = start
                    let target = start - Int((value.translation.width / spacing).rounded())
                    timers.adjustDraft(by: target - timers.draftMinutes)
                }
                .onEnded { _ in startMinutes = nil })
        .help(L("Drag or scroll to change the minutes"))
        .accessibilityLabel(L("Minutes"))
        .accessibilityValue("\(timers.draftMinutes)")
        .accessibilityAdjustableAction { timers.adjustDraft(by: $0 == .increment ? 1 : -1) }
    }
}
