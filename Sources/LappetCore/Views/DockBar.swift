import SwiftUI

/// The workspaces, in a bar of their own below the open panel.
struct DockBar: View {
    @ObservedObject var vm: NotchViewModel
    @ObservedObject var settings = AppSettings.shared
    @Namespace private var selection

    /// Width of one button.
    static let slot: CGFloat = 54

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(settings.tabs.enumerated()), id: \.element) { index, tab in
                DockButton(tab: tab, index: index, selected: vm.tab == tab, selection: selection) {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { vm.tab = tab }
                }
            }
        }
        .padding(.horizontal, 6)
        .frame(width: vm.dockSize.width, height: vm.dockSize.height)
        .background {
            ZStack {
                GlassBackdrop().clipShape(Capsule())
                Capsule().fill(Color.black.opacity(0.78))
                Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            }
        }
        .foregroundStyle(.white)
    }
}

private struct DockButton: View {
    let tab: NotchTab
    let index: Int
    let selected: Bool
    let selection: Namespace.ID
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: tab.symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(selected ? Color.orange : .white.opacity(hovering ? 0.95 : 0.6))
                .frame(width: DockBar.slot, height: 46)
                .background {
                    if selected {
                        Capsule().fill(Color.white.opacity(0.14))
                            .padding(.vertical, 6)
                            .padding(.horizontal, 2)
                            .matchedGeometryEffect(id: "selected", in: selection)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help("\(tab.title)  ⌃⌘\(index + 1)")
        .accessibilityLabel(tab.title)
    }
}

/// Black next to the notch, letting a little of the blurred desktop through at the bottom.
struct PanelBackground: View {
    let shape: NotchShape
    let open: Bool

    var body: some View {
        ZStack {
            if open {
                GlassBackdrop()
                    .clipShape(shape)
                    .transition(.opacity)
            }
            shape.fill(LinearGradient(stops: [
                .init(color: .black, location: 0),
                .init(color: .black, location: 0.5),
                .init(color: .black.opacity(open ? 0.72 : 1), location: 1),
            ], startPoint: .top, endPoint: .bottom))
            shape.stroke(LinearGradient(colors: [.clear, .white.opacity(open ? 0.22 : 0)],
                                        startPoint: .center, endPoint: .bottom), lineWidth: 1)
        }
    }
}

/// Blurs what is behind the window. macOS draws it opaque when Reduce Transparency is on.
struct GlassBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
