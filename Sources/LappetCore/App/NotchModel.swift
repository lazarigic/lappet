import AppKit
import SwiftUI

/// Where the notch is on screen. On displays without a notch a virtual one is used.
struct NotchGeometry: Equatable {
    var screenFrame: NSRect
    var notchMinX: CGFloat
    var notchSize: CGSize
    var hasNotch: Bool

    var notchMidX: CGFloat { notchMinX + notchSize.width / 2 }

    static func current() -> NotchGeometry {
        let screens = NSScreen.screens
        let screen = screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main ?? screens.first
        guard let screen else {
            return NotchGeometry(screenFrame: NSRect(x: 0, y: 0, width: 1440, height: 900),
                                 notchMinX: 620, notchSize: CGSize(width: 200, height: 32), hasNotch: false)
        }
        let frame = screen.frame
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            let width = frame.width - left.width - right.width
            return NotchGeometry(screenFrame: frame,
                                 notchMinX: frame.minX + left.width,
                                 notchSize: CGSize(width: width, height: screen.safeAreaInsets.top),
                                 hasNotch: true)
        }
        let menuBar = max(24, frame.maxY - screen.visibleFrame.maxY)
        let width: CGFloat = 190
        return NotchGeometry(screenFrame: frame,
                             notchMinX: frame.midX - width / 2,
                             notchSize: CGSize(width: width, height: menuBar),
                             hasNotch: false)
    }
}

enum NotchTab: String, CaseIterable, Identifiable {
    case home, tray, clipboard, notes, timer, sessions, health, mac
    var id: String { rawValue }

    var title: String {
        switch self {
        case .home: return L("Home")
        case .tray: return L("Tray")
        case .clipboard: return L("Clipboard")
        case .notes: return L("Notes")
        case .timer: return L("Timer")
        case .sessions: return L("Sessions")
        case .health: return L("Health")
        case .mac: return L("This Mac")
        }
    }

    var symbol: String {
        switch self {
        case .home: return "house.fill"
        case .tray: return "tray.full.fill"
        case .clipboard: return "doc.on.clipboard.fill"
        case .notes: return "note.text"
        case .timer: return "timer"
        case .sessions: return "terminal.fill"
        case .health: return "heart.fill"
        case .mac: return "cpu.fill"
        }
    }
}

/// What is shown on both sides of the closed notch.
enum LiveActivity: Equatable {
    case none, media, charging, timer, hud, headphones, meeting, session, breakDue
}

@MainActor
final class NotchViewModel: ObservableObject {
    @Published var geometry: NotchGeometry
    @Published private(set) var isExpanded = false
    /// Opened without the pointer (shortcut, script, alert): stays until the pointer has been over it.
    @Published var isPinned = false
    /// Reasons to stay open when the pointer leaves or another app is clicked.
    enum Hold { case pin, breathing }
    @Published var holds: Set<Hold> = []
    @Published var tab: NotchTab = .home
    @Published private(set) var dropMode = false
    @Published var activity: LiveActivity = .none
    @Published var mirrorOn = false
    /// True while a text field in the notch has keyboard focus: hovering out must not close it.
    @Published var isEditing = false
    @Published var dropTargeted = false {
        didSet { if dropTargeted && !oldValue { beginDropMode() } }
    }

    private let settings: AppSettings
    private var expandWork: DispatchWorkItem?
    private var collapseWork: DispatchWorkItem?

    init(settings: AppSettings) {
        self.settings = settings
        self.geometry = .current()
    }

    // MARK: Sizes

    var sideWidth: CGFloat { geometry.notchSize.height + 10 }

    /// Width of each side of the closed notch for the current live activity.
    var activitySide: CGFloat {
        switch activity {
        case .none: return 0
        case .media, .charging: return sideWidth
        case .timer, .meeting: return max(sideWidth, 66)
        case .breakDue: return 76
        case .hud: return 100
        case .session: return 104
        case .headphones: return 118
        }
    }

    var collapsedBody: CGSize {
        CGSize(width: geometry.notchSize.width + activitySide * 2, height: geometry.notchSize.height)
    }

    var expandedBody: CGSize {
        CGSize(width: 860, height: geometry.notchSize.height + 250)
    }

    /// The bar with the workspaces, below the open panel. It keeps its place in every workspace.
    var dockSize: CGSize {
        CGSize(width: CGFloat(settings.tabs.count) * DockBar.slot + 12, height: 46)
    }

    nonisolated static let dockGap: CGFloat = 8

    /// Hidden while a file is dragged over the panel, so the drop targets are all there is.
    var showsDock: Bool { isExpanded && !dropMode }

    var topRadius: CGFloat { isExpanded ? 14 : 6 }
    var bottomRadius: CGFloat { isExpanded ? 34 : 10 }

    var bodySize: CGSize { isExpanded ? expandedBody : collapsedBody }

    var shapeSize: CGSize {
        CGSize(width: bodySize.width + topRadius * 2, height: bodySize.height)
    }

    /// Window size: room for the shadow when open, exactly the shape when closed.
    var windowSize: CGSize {
        if isExpanded {
            return CGSize(width: expandedBody.width + 28 + 80,
                          height: expandedBody.height + Self.dockGap + dockSize.height + 30)
        }
        return CGSize(width: collapsedBody.width + 12, height: collapsedBody.height)
    }

    // MARK: Open / close

    /// Called by the window controller with whether the pointer is over the active zone.
    func pointer(inside: Bool) {
        if inside {
            collapseWork?.cancel()
            collapseWork = nil
            if isPinned && isExpanded { isPinned = false }
            if !isExpanded && settings.openOnHover && expandWork == nil {
                let work = DispatchWorkItem { [weak self] in
                    MainActor.assumeIsolated { self?.expand() }
                }
                expandWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
            }
        } else {
            expandWork?.cancel()
            expandWork = nil
            if isExpanded && !isPinned && holds.isEmpty && !dropMode && !isEditing && collapseWork == nil {
                let work = DispatchWorkItem { [weak self] in
                    MainActor.assumeIsolated { self?.collapse() }
                }
                collapseWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.32, execute: work)
            }
        }
    }

    func expand() {
        expandWork = nil
        guard !isExpanded else { return }
        isExpanded = true
        if settings.haptics {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
    }

    func collapse() {
        collapseWork?.cancel()
        collapseWork = nil
        guard isExpanded else { return }
        isExpanded = false
        isPinned = false
        holds = []
        mirrorOn = false
        dropMode = false
        isEditing = false
    }

    /// Opens a workspace from the keyboard or a script; closes it if it is already showing.
    func show(tab: NotchTab, toggle: Bool) {
        if toggle && isExpanded && self.tab == tab {
            collapse()
            return
        }
        if isExpanded {
            withAnimation(.easeInOut(duration: 0.18)) { self.tab = tab }
        } else {
            self.tab = tab
            isPinned = true
            expand()
        }
    }

    func toggle(pinned: Bool) {
        if isExpanded {
            collapse()
        } else {
            isPinned = pinned
            expand()
        }
    }

    // MARK: File drag

    func beginDropMode() {
        guard !dropMode else { return }
        dropMode = true
        collapseWork?.cancel()
        collapseWork = nil
        expand()
    }

    func endDropMode(showTray: Bool) {
        guard dropMode else { return }
        dropMode = false
        if showTray { tab = .tray }
    }
}
