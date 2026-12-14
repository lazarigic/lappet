import AppKit

/// A plain, full-screen backdrop behind the notch (`--stage`), so screenshots and recordings show
/// the panel and nothing else from the desktop. It covers every connected screen.
/// Click it to quit the app.
///
/// `LAPPET_STAGE_COLOR` sets the color as a hex value, for example `LAPPET_STAGE_COLOR=1E2A44`.
@MainActor
final class StageBackdrop {
    private var windows: [NSWindow] = []

    func show() {
        for screen in NSScreen.screens { cover(screen.frame) }
    }

    private func cover(_ frame: NSRect) {
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        // Above the menu bar, below the notch panel.
        window.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 2)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        window.backgroundColor = Self.color()
        window.isOpaque = true
        window.hasShadow = false
        window.ignoresMouseEvents = false
        window.isReleasedWhenClosed = false
        window.contentView = StageView(frame: NSRect(origin: .zero, size: frame.size))
        window.setFrame(frame, display: true)
        window.orderFrontRegardless()
        windows.append(window)
    }

    static func color() -> NSColor {
        let fallback = NSColor(red: 0.93, green: 0.90, blue: 0.85, alpha: 1)
        guard var hex = ProcessInfo.processInfo.environment["LAPPET_STAGE_COLOR"] else { return fallback }
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return fallback }
        return NSColor(red: CGFloat((value >> 16) & 0xFF) / 255,
                       green: CGFloat((value >> 8) & 0xFF) / 255,
                       blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }
}

private final class StageView: NSView {
    override func mouseDown(with event: NSEvent) {
        NSApp.terminate(nil)
    }
}
