import SwiftUI

struct ExpandedView: View {
    @ObservedObject var vm: NotchViewModel
    let services: Services
    @ObservedObject var battery: BatteryMonitor
    @ObservedObject var awake: KeepAwake
    @ObservedObject var settings = AppSettings.shared
    let openSettings: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            header
                .frame(height: vm.geometry.notchSize.height)
            Group {
                if vm.dropMode {
                    DropTargetsView(vm: vm, tray: services.tray, converter: services.converter)
                } else {
                    switch vm.tab {
                    case .home:
                        HomeView(vm: vm, services: services)
                    case .tray:
                        TrayView(tray: services.tray, converter: services.converter)
                    case .clipboard:
                        ClipboardView(clipboard: services.clipboard)
                    case .notes:
                        NotesView(notes: services.notes)
                    case .timer:
                        TimerView(timers: services.timers)
                    case .sessions:
                        SessionsView(claude: services.claude)
                    case .health:
                        HealthView(vm: vm, store: services.wellbeing, timers: services.timers)
                    case .mac:
                        MacView(system: services.system, appTime: services.appTime)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 16)
        .foregroundStyle(.white)
    }

    private var header: some View {
        HStack(spacing: 0) {
            Text(vm.dropMode ? L("Drop here") : vm.tab.title)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .lineLimit(1)
                .contentTransition(.opacity)
            Spacer(minLength: vm.geometry.notchSize.width + 24)
            HStack(spacing: 6) {
                if vm.tab != .home || vm.dropMode {
                    WeatherChip(weather: services.weather)
                }
                if battery.hasBattery {
                    HStack(spacing: 4) {
                        Text(verbatim: "\(battery.percent)%")
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.75))
                            .fixedSize()
                        Image(systemName: battery.onAC ? "battery.100percent.bolt" : batterySymbol)
                            .font(.system(size: 13))
                            .foregroundStyle(battery.percent <= 20 && !battery.onAC ? .red : .white.opacity(0.85))
                    }
                }
                // Home has its own switch for this.
                if settings.keepAwakeButton && vm.tab != .home {
                    IconButton(symbol: awake.isOn ? "cup.and.saucer.fill" : "cup.and.saucer",
                               help: awake.isOn ? L("Let this Mac sleep again")
                                   : L("Keep this Mac awake (the screen may still turn off)"),
                               tint: awake.isOn ? .orange : .white.opacity(0.85)) {
                        awake.toggle()
                    }
                }
                IconButton(symbol: vm.holds.contains(.pin) ? "pin.fill" : "pin", help: L("Keep open")) {
                    vm.holds.formSymmetricDifference([.pin])
                }
                IconButton(symbol: "gearshape.fill", help: L("Settings"), action: openSettings)
            }
        }
    }

    private var batterySymbol: String {
        switch battery.percent {
        case 88...: return "battery.100percent"
        case 63..<88: return "battery.75percent"
        case 38..<63: return "battery.50percent"
        case 13..<38: return "battery.25percent"
        default: return "battery.0percent"
        }
    }
}

struct IconButton: View {
    let symbol: String
    var help: String = ""
    var size: CGFloat = 13
    var tint: Color = .white.opacity(0.85)
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.white.opacity(hovering ? 0.12 : 0)))
                .foregroundStyle(tint)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

/// Rounded dark card used for every widget.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(0.07))
            )
    }
}
