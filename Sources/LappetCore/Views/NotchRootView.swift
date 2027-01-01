import SwiftUI
import UniformTypeIdentifiers

let notchSpring = Animation.spring(response: 0.42, dampingFraction: 0.8)

struct NotchRootView: View {
    @ObservedObject var vm: NotchViewModel
    let services: Services
    let openSettings: () -> Void

    var body: some View {
        let shape = NotchShape(topRadius: vm.topRadius, bottomRadius: vm.bottomRadius)
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                PanelBackground(shape: shape, open: vm.isExpanded)

                ZStack(alignment: .top) {
                    if vm.isExpanded {
                        ExpandedView(vm: vm, services: services, battery: services.battery,
                                     awake: services.awake,
                                     openSettings: openSettings)
                            .transition(.asymmetric(
                                insertion: .opacity.combined(with: .scale(scale: 0.9, anchor: .top))
                                    .animation(.easeOut(duration: 0.28).delay(0.06)),
                                removal: .opacity.animation(.easeIn(duration: 0.1))))
                    } else if vm.activity != .none {
                        CollapsedActivityView(vm: vm, services: services)
                            .id(vm.activity)
                            .transition(.opacity.animation(.easeInOut(duration: 0.2)))
                    }
                }
                .padding(.horizontal, vm.topRadius)
                .frame(width: vm.shapeSize.width, height: vm.shapeSize.height, alignment: .top)
                .clipShape(shape)
            }
            .frame(width: vm.shapeSize.width, height: vm.shapeSize.height)
            .contentShape(shape)
            .onTapGesture {
                if !vm.isExpanded { vm.toggle(pinned: false) }
            }
            .onDrop(of: [UTType.fileURL], isTargeted: $vm.dropTargeted) { providers in
                loadFileURLs(providers) { urls in
                    services.tray.add(urls)
                    vm.endDropMode(showTray: true)
                }
                return true
            }
            if vm.showsDock {
                DockBar(vm: vm)
                    .padding(.top, NotchViewModel.dockGap)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .offset(y: -18))
                            .animation(.spring(response: 0.4, dampingFraction: 0.8).delay(0.1)),
                        removal: .opacity.animation(.easeIn(duration: 0.08))))
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .animation(notchSpring, value: vm.isExpanded)
        .animation(notchSpring, value: vm.activity)
        .animation(notchSpring, value: vm.geometry)
    }
}

/// Loads file URLs from drag providers and calls back on the main actor.
func loadFileURLs(_ providers: [NSItemProvider], completion: @escaping @MainActor ([URL]) -> Void) {
    final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var urls: [URL] = []
        func append(_ url: URL) { lock.lock(); urls.append(url); lock.unlock() }
        var all: [URL] { lock.lock(); defer { lock.unlock() }; return urls }
    }
    let box = Box()
    let group = DispatchGroup()
    for provider in providers where provider.canLoadObject(ofClass: URL.self) {
        group.enter()
        _ = provider.loadObject(ofClass: URL.self) { url, _ in
            if let url { box.append(url) }
            group.leave()
        }
    }
    group.notify(queue: .main) {
        MainActor.assumeIsolated { completion(box.all) }
    }
}

// MARK: - Collapsed live activity

struct CollapsedActivityView: View {
    @ObservedObject var vm: NotchViewModel
    let services: Services

    var body: some View {
        let height = vm.geometry.notchSize.height
        HStack(spacing: 0) {
            leading
                .frame(width: vm.activitySide, height: height)
            Spacer(minLength: 0)
            trailing
                .frame(width: vm.activitySide, height: height)
        }
    }

    @ViewBuilder private var leading: some View {
        switch vm.activity {
        case .charging:
            Image(systemName: "bolt.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(.green)
        case .media:
            MediaLeading(media: services.media, size: vm.geometry.notchSize.height - 12)
        case .timer:
            Image(systemName: services.timers.pomodoro.isRunning && services.timers.timers.allSatisfy(\.isPaused)
                  ? "brain.head.profile" : "timer")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.orange)
        case .hud:
            HUDLeading(hud: services.hud)
        case .headphones:
            HeadphonesLeading(monitor: services.headphones)
        case .meeting:
            Image(systemName: "video.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.green)
        case .session:
            SessionLeading(claude: services.claude)
        case .breakDue:
            Image(systemName: "figure.walk")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.mint)
        case .none:
            EmptyView()
        }
    }

    @ViewBuilder private var trailing: some View {
        switch vm.activity {
        case .charging:
            ChargingTrailing(battery: services.battery)
        case .media:
            MediaTrailing(media: services.media)
        case .timer:
            TimerTrailing(timers: services.timers)
        case .hud:
            HUDTrailing(hud: services.hud)
        case .headphones:
            HeadphonesTrailing(monitor: services.headphones)
        case .meeting:
            MeetingTrailing(calendar: services.calendar)
        case .session:
            SessionTrailing(claude: services.claude)
        case .breakDue:
            Text(L("Break"))
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.mint)
                .lineLimit(1)
        case .none:
            EmptyView()
        }
    }
}

private struct MediaLeading: View {
    @ObservedObject var media: MediaController
    let size: CGFloat
    var body: some View {
        ArtworkView(image: media.artwork, size: size, corner: 6)
            .onTapGesture { media.openSourceApp() }
    }
}

private struct MediaTrailing: View {
    @ObservedObject var media: MediaController
    var body: some View {
        EqualizerBars(playing: media.now.isPlaying, color: media.accent, maxHeight: 13)
    }
}

private struct ChargingTrailing: View {
    @ObservedObject var battery: BatteryMonitor
    var body: some View {
        Text(verbatim: "\(battery.percent)%")
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.green)
    }
}

private struct TimerTrailing: View {
    @ObservedObject var timers: TimerStore
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let remaining = timers.soonest(at: context.date)?.remaining ?? 0
            Text(formatClock(remaining))
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.orange)
        }
    }
}

private struct HUDLeading: View {
    @ObservedObject var hud: SystemHUD
    var body: some View {
        let event = hud.event
        Image(systemName: hudSymbol(event))
            .font(.system(size: 14, weight: .semibold))
            .contentTransition(.symbolEffect(.replace))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.trailing, 14)
    }
}

private struct HUDTrailing: View {
    @ObservedObject var hud: SystemHUD
    var body: some View {
        let level = hud.event.map { $0.muted ? 0 : $0.level } ?? 0
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.2))
                Capsule().fill(Color.white)
                    .frame(width: max(0, geo.size.width * level))
            }
        }
        .frame(height: 5)
        .padding(.leading, 12)
        .padding(.trailing, 18)
        .animation(.easeOut(duration: 0.12), value: level)
    }
}

func hudSymbol(_ event: SystemHUD.Event?) -> String {
    guard let event else { return "speaker.wave.2.fill" }
    if event.kind == .brightness { return event.level < 0.3 ? "sun.min.fill" : "sun.max.fill" }
    if event.muted || event.level == 0 { return "speaker.slash.fill" }
    if event.level < 0.34 { return "speaker.wave.1.fill" }
    if event.level < 0.67 { return "speaker.wave.2.fill" }
    return "speaker.wave.3.fill"
}

private struct HeadphonesLeading: View {
    @ObservedObject var monitor: HeadphonesMonitor
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: monitor.connected?.symbol ?? "headphones")
                .font(.system(size: 14, weight: .semibold))
            Text(shortDeviceName(monitor.connected?.name ?? ""))
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.leading, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct HeadphonesTrailing: View {
    @ObservedObject var monitor: HeadphonesMonitor
    var body: some View {
        HStack(spacing: 5) {
            if let battery = monitor.connected?.battery {
                Text(verbatim: "\(battery)%")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Image(systemName: battery > 20 ? "battery.75percent" : "battery.25percent")
                    .font(.system(size: 13))
                    .foregroundStyle(battery > 20 ? .green : .red)
            } else {
                Text(L("Connected"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.green)
            }
        }
        .foregroundStyle(.white)
        .padding(.trailing, 12)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// "Sam’s AirPods Pro" → "AirPods Pro".
func shortDeviceName(_ name: String) -> String {
    for separator in ["’s ", "'s "] {
        if let range = name.range(of: separator) { return String(name[range.upperBound...]) }
    }
    return name
}

private struct MeetingTrailing: View {
    @ObservedObject var calendar: CalendarService
    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            let next = calendar.entries.first { !$0.isAllDay && $0.start > context.date }
            let minutes = next.map { Int(ceil($0.start.timeIntervalSince(context.date) / 60)) } ?? 0
            Text(L("%lld min", minutes))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.green)
        }
    }
}

/// 75 → "1:15", 3725 → "1:02:05".
func formatClock(_ seconds: TimeInterval) -> String {
    let total = max(0, Int(seconds.rounded(.up)))
    let h = total / 3600, m = (total % 3600) / 60, s = total % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
}

struct ArtworkView: View {
    let image: NSImage?
    let size: CGFloat
    let corner: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    LinearGradient(colors: [Color(white: 0.25), Color(white: 0.15)], startPoint: .top, endPoint: .bottom)
                    Image(systemName: "music.note")
                        .font(.system(size: size * 0.42, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }
}

struct EqualizerBars: View {
    let playing: Bool
    let color: Color
    var bars = 4
    var maxHeight: CGFloat = 14

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !playing)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<bars, id: \.self) { i in
                    let wave = abs(sin(t * (2.1 + Double(i) * 0.75) + Double(i) * 1.4))
                    let level = playing ? 0.3 + 0.7 * wave : 0.18
                    Capsule()
                        .fill(color)
                        .frame(width: 3, height: max(3, maxHeight * level))
                }
            }
            .frame(height: maxHeight)
        }
    }
}
