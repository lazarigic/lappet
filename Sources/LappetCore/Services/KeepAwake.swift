import Foundation
import IOKit.pwr_mgt

/// Keeps the Mac from falling asleep on its own, the way `caffeinate -i` does. The screen may still
/// turn off and lock, and closing the lid still puts the Mac to sleep. macOS drops the request by
/// itself when Lappet quits.
@MainActor
final class KeepAwake: ObservableObject {
    @Published private(set) var isOn = false

    /// On battery Lappet lets go at this level, so a forgotten switch does not drain the Mac.
    nonisolated static let lowBattery = 20

    private let demo: Bool
    private var assertion = IOPMAssertionID(0)

    init(demo: Bool = false) {
        self.demo = demo
    }

    func set(_ on: Bool) {
        guard on != isOn else { return }
        // Demo mode shows the switch but leaves the system alone.
        guard !demo else {
            isOn = on
            return
        }
        if on {
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleSystemSleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Lappet: keep this Mac awake" as CFString, &assertion)
            isOn = result == kIOReturnSuccess
        } else {
            IOPMAssertionRelease(assertion)
            assertion = 0
            isOn = false
        }
    }

    func toggle() {
        set(!isOn)
    }

    nonisolated static func shouldLetGo(hasBattery: Bool, onAC: Bool, percent: Int) -> Bool {
        hasBattery && !onAC && percent <= lowBattery
    }
}
