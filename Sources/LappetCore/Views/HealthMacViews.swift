import Combine
import SwiftUI

// MARK: - Health

struct HealthView: View {
    @ObservedObject var vm: NotchViewModel
    @ObservedObject var store: WellbeingStore
    let timers: TimerStore

    var body: some View {
        HStack(spacing: 12) {
            Card {
                HStack(spacing: 16) {
                    rings.frame(width: 132, height: 132)
                    VStack(alignment: .leading, spacing: 14) {
                        legend(L("Breaks"), store.today.breaks, WellbeingStore.breakGoal, .mint)
                        legend(L("Water"), store.today.water, WellbeingStore.waterGoal, .cyan)
                        legend(L("Quiet minutes"), store.today.mindful, WellbeingStore.mindfulGoal, .purple)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxHeight: .infinity)
            }
            VStack(spacing: 12) {
                Card { breakCard }
                Card { waterCard }
            }
            .frame(width: 228)
            BreathingCard(vm: vm, store: store)
                .frame(width: 214)
        }
    }

    private var rings: some View {
        ZStack {
            ring(Double(store.today.breaks) / Double(WellbeingStore.breakGoal), .mint, inset: 0)
            ring(Double(store.today.water) / Double(WellbeingStore.waterGoal), .cyan, inset: 18)
            ring(Double(store.today.mindful) / Double(WellbeingStore.mindfulGoal), .purple, inset: 36)
        }
    }

    private func ring(_ fraction: Double, _ color: Color, inset: CGFloat) -> some View {
        ZStack {
            Circle().stroke(color.opacity(0.2), lineWidth: 13)
            Circle().trim(from: 0, to: min(1, fraction))
                .stroke(color, style: StrokeStyle(lineWidth: 13, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(inset + 6.5)
        .animation(.easeOut(duration: 0.3), value: fraction)
    }

    private func legend(_ title: String, _ value: Int, _ goal: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.6))
            Text(verbatim: "\(value)/\(goal)")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
        }
    }

    private var breakCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("Since your last break"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
            HStack {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    Text(formatSpan(minutes: max(0, Int(context.date.timeIntervalSince(store.lastBreak) / 60))))
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
                Spacer(minLength: 0)
                PillButton(title: L("Take 5 min"), tint: .teal) {
                    store.addBreak()
                    timers.start(name: L("Break"), duration: WellbeingStore.breakLength)
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private var waterCard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("Glasses of water"))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white.opacity(0.6))
            HStack(spacing: 10) {
                Image(systemName: "drop.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.cyan)
                Text(verbatim: "\(store.today.water)")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Spacer(minLength: 0)
                round("minus", L("Less")) { store.addWater(-1) }
                round("plus", L("More")) { store.addWater(1) }
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func round(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .frame(width: 32, height: 32)
                .background(Circle().fill(Color.white.opacity(0.13)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private struct BreathingCard: View {
    @ObservedObject var vm: NotchViewModel
    let store: WellbeingStore
    @State private var started: Date?
    private let minute = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Card {
            VStack(spacing: 8) {
                ZStack {
                    Circle().stroke(Color.purple.opacity(0.3), lineWidth: 1.5).frame(width: 118, height: 118)
                    if let started {
                        TimelineView(.animation) { context in
                            let breath = Breathing.phase(at: context.date.timeIntervalSince(started))
                            ZStack {
                                circle(0.4 + 0.6 * breath.fill)
                                Text(breath.inhaling ? L("Breathe in") : L("Breathe out"))
                                    .font(.system(size: 12, weight: .semibold))
                            }
                        }
                    } else {
                        circle(0.55)
                        Image(systemName: "wind").font(.system(size: 20, weight: .semibold))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                PillButton(title: started == nil ? L("Breathe for a minute") : L("Stop"),
                           tint: started == nil ? .purple : Color.white.opacity(0.14), fullWidth: true) {
                    if started == nil {
                        started = Date()
                        vm.holds.insert(.breathing)
                    } else {
                        stop()
                    }
                }
            }
        }
        .onReceive(minute) { now in
            guard let begin = started, now.timeIntervalSince(begin) >= 60 else { return }
            stop()
            store.addMindfulMinute()
        }
        .onDisappear { stop() }
    }

    private func stop() {
        started = nil
        vm.holds.remove(.breathing)
    }

    private func circle(_ scale: Double) -> some View {
        Circle()
            .fill(RadialGradient(colors: [.purple.opacity(0.9), .indigo.opacity(0.55)],
                                 center: .center, startRadius: 4, endRadius: 60))
            .frame(width: 118, height: 118)
            .scaleEffect(scale)
    }
}

// MARK: - This Mac

struct MacView: View {
    @ObservedObject var system: SystemMonitor
    @ObservedObject var appTime: AppUsageStore
    @ObservedObject var settings = AppSettings.shared

    var body: some View {
        HStack(spacing: 12) {
            Card {
                HStack(spacing: 8) {
                    gauge(L("Processor"), system.reading.cpu, nil, .orange)
                    gauge(L("Memory"), system.reading.memory,
                          L("%@ of %@", bytes(system.reading.memoryUsed, .memory), bytes(system.reading.memoryTotal, .memory)), .blue)
                    gauge(L("Disk"), system.reading.disk, L("%@ free", bytes(system.reading.diskFree, .file)), .green)
                }
                .frame(maxHeight: .infinity)
            }
            Card { apps }
                .frame(width: 340)
        }
        .onAppear {
            system.start()
            appTime.isShown = true
        }
        .onDisappear {
            system.stop()
            appTime.isShown = false
        }
    }

    private func gauge(_ title: String, _ value: Double, _ detail: String?, _ color: Color) -> some View {
        VStack(spacing: 8) {
            ZStack {
                Circle().trim(from: 0, to: 0.75)
                    .stroke(Color.white.opacity(0.12), style: StrokeStyle(lineWidth: 9, lineCap: .round))
                Circle().trim(from: 0, to: 0.75 * min(1, max(0.001, value)))
                    .stroke(value > 0.9 ? Color.red : color, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                    .animation(.easeOut(duration: 0.4), value: value)
            }
            .rotationEffect(.degrees(135))
            .overlay {
                Text(verbatim: "\(Int((value * 100).rounded()))%")
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
            .frame(width: 96, height: 96)
            Text(title).font(.system(size: 12, weight: .semibold))
            Text(detail ?? " ")
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
    }

    private func bytes(_ value: Double, _ style: ByteCountFormatStyle.Style) -> String {
        Int64(value).formatted(.byteCount(style: style).locale(AppLocale.current))
    }

    @ViewBuilder private var apps: some View {
        if settings.appTime {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(L("In front today"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                    Spacer()
                    Text(formatSpan(minutes: Int(appTime.total / 60)))
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                }
                if appTime.rows.isEmpty {
                    Text(L("Counting starts now"))
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.45))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                ForEach(appTime.rows) { row in appRow(row) }
                Spacer(minLength: 0)
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "hourglass")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.35))
                Text(L("See how long each app was in front today. The list stays on this Mac."))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .multilineTextAlignment(.center)
                PillButton(title: L("Turn on"), tint: Color.white.opacity(0.16)) { settings.appTime = true }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func appRow(_ row: AppUsageStore.Row) -> some View {
        HStack(spacing: 8) {
            Group {
                if let icon = row.icon {
                    Image(nsImage: icon).resizable()
                } else {
                    Image(systemName: "app.fill").resizable().foregroundStyle(.white.opacity(0.3)).padding(2)
                }
            }
            .frame(width: 20, height: 20)
            Text(row.name)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
                .frame(width: 112, alignment: .leading)
            GeometryReader { geo in
                let most = appTime.rows.first?.seconds ?? 1
                Capsule().fill(Color.orange.opacity(0.85))
                    .frame(width: max(4, geo.size.width * row.seconds / max(1, most)))
                    .frame(maxHeight: .infinity)
            }
            .frame(height: 6)
            Text(formatSpan(minutes: Int(row.seconds / 60)))
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.7))
                .frame(width: 56, alignment: .trailing)
        }
    }
}
