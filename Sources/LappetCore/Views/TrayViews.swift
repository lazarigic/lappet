import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

// MARK: - File tray

struct TrayView: View {
    @ObservedObject var tray: TrayStore
    let converter: FileConverter

    var body: some View {
        HStack(spacing: 12) {
            Card {
                if tray.items.isEmpty {
                    VStack(spacing: 8) {
                        Spacer(minLength: 0)
                        Image(systemName: "tray.and.arrow.down")
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.35))
                        Text(L("Drag files onto the notch to keep them here"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                        Text(L("Drag them out again wherever you need them"))
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.35))
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(tray.items) { item in
                                TrayItemView(item: item, tray: tray, converter: converter)
                            }
                        }
                        .frame(maxHeight: .infinity)
                    }
                }
            }
            .onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
                loadFileURLs(providers) { tray.add($0) }
                return true
            }

            VStack(spacing: 8) {
                SideAction(symbol: "dot.radiowaves.left.and.right", title: "AirDrop", tint: .blue,
                           disabled: tray.items.isEmpty) {
                    tray.airDrop()
                }
                .onDrop(of: [UTType.fileURL], isTargeted: nil) { providers in
                    loadFileURLs(providers) { tray.airDrop($0) }
                    return true
                }
                SideAction(symbol: "trash", title: L("Clear"), tint: .red, disabled: tray.items.isEmpty) {
                    withAnimation { tray.clear() }
                }
            }
            .frame(width: 96)
        }
    }
}

struct SideAction: View {
    let symbol: String
    let title: String
    let tint: Color
    var disabled = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(disabled ? .white.opacity(0.3) : tint)
                Text(title)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(disabled ? 0.3 : 0.75))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.white.opacity(hovering && !disabled ? 0.12 : 0.07))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hovering = $0 }
    }
}

struct TrayItemView: View {
    let item: TrayStore.Item
    @ObservedObject var tray: TrayStore
    @ObservedObject var converter: FileConverter
    @State private var thumbnail: NSImage?
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: thumbnail ?? NSWorkspace.shared.icon(forFile: item.url.path))
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 96, height: 96)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay {
                    if converter.busy.contains(item.url.path) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.black.opacity(0.55))
                            ProgressView().controlSize(.small)
                        }
                    }
                }
            Text(item.name)
                .font(.system(size: 11))
                .lineLimit(2)
                .truncationMode(.middle)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 108, height: 30, alignment: .top)
        }
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(hovering ? 0.1 : 0))
        )
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button {
                    withAnimation { tray.remove(item) }
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color(white: 0.3))
                }
                .buttonStyle(.plain)
                .offset(x: 2, y: -2)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(item.url) }
        .onDrag {
            NSItemProvider(contentsOf: item.url) ?? NSItemProvider(object: item.url as NSURL)
        }
        .contextMenu {
            Button(L("Open")) { NSWorkspace.shared.open(item.url) }
            Button(L("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Button(L("Send with AirDrop")) { tray.airDrop([item.url]) }
            let targets = FileConverter.targets(for: item.url)
            if !targets.isEmpty {
                Menu(L("Convert to")) {
                    ForEach(targets) { format in
                        Button(format.title) {
                            converter.convert(item.url, to: format) { output in
                                if let output { tray.add([output]) }
                            }
                        }
                    }
                }
            }
            Divider()
            Button(L("Remove from tray")) { tray.remove(item) }
        }
        .help(item.url.path)
        .task(id: item.id) {
            let request = QLThumbnailGenerator.Request(fileAt: item.url, size: CGSize(width: 192, height: 192),
                                                       scale: 2, representationTypes: .thumbnail)
            if let rep = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request) {
                thumbnail = rep.nsImage
            }
        }
    }
}

// MARK: - Drop targets shown while a file is dragged over the notch

struct DropTargetsView: View {
    @ObservedObject var vm: NotchViewModel
    let tray: TrayStore
    let converter: FileConverter

    var body: some View {
        HStack(spacing: 12) {
            DropZone(symbol: "tray.and.arrow.down.fill", title: L("Keep in tray"), tint: .white) { urls in
                tray.add(urls)
                vm.endDropMode(showTray: true)
            }
            DropZone(symbol: "dot.radiowaves.left.and.right", title: L("Send with AirDrop"), tint: .blue) { urls in
                vm.endDropMode(showTray: false)
                vm.collapse()
                tray.airDrop(urls)
            }
            DropZone(symbol: "arrow.triangle.2.circlepath", title: L("Convert"), tint: .orange,
                     subtitle: L("image → JPG · video → MP4 · audio → M4A")) { urls in
                tray.add(urls)
                vm.endDropMode(showTray: true)
                for url in urls {
                    guard let format = FileConverter.defaultTarget(for: url) else { continue }
                    converter.convert(url, to: format) { output in
                        if let output { tray.add([output]) }
                    }
                }
            }
        }
    }
}

struct DropZone: View {
    let symbol: String
    let title: String
    let tint: Color
    var subtitle: String? = nil
    let onDrop: @MainActor ([URL]) -> Void
    @State private var targeted = false

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(tint)
                .scaleEffect(targeted ? 1.15 : 1)
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.45))
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.white.opacity(targeted ? 0.14 : 0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                .foregroundStyle(.white.opacity(targeted ? 0.7 : 0.25))
        )
        .animation(.easeOut(duration: 0.15), value: targeted)
        .onDrop(of: [UTType.fileURL], isTargeted: $targeted) { providers in
            loadFileURLs(providers) { onDrop($0) }
            return true
        }
    }
}

// MARK: - Clipboard

struct ClipboardView: View {
    @ObservedObject var clipboard: ClipboardStore
    @ObservedObject var settings = AppSettings.shared
    @State private var copiedID: UUID?

    var body: some View {
        if !settings.clipboardHistory {
            Card {
                VStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Text(L("Clipboard history is off"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                    Button(L("Turn on")) { settings.clipboardHistory = true }
                        .buttonStyle(.plain)
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.white.opacity(0.14)))
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)
            }
        } else if clipboard.items.isEmpty {
            Card {
                VStack(spacing: 8) {
                    Spacer(minLength: 0)
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.35))
                    Text(L("Text you copy (⌘C) shows up here"))
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)
            }
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(clipboard.items) { item in
                        ClipCard(item: item, copied: copiedID == item.id) {
                            clipboard.copy(item)
                            copiedID = item.id
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                                if copiedID == item.id { copiedID = nil }
                            }
                        } onDelete: {
                            withAnimation { clipboard.remove(item) }
                        }
                    }
                }
            }
        }
    }
}

struct ClipCard: View {
    let item: ClipboardStore.Item
    let copied: Bool
    let onCopy: () -> Void
    let onDelete: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(item.text.trimmingCharacters(in: .whitespacesAndNewlines))
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.88))
                .lineLimit(12)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack {
                Text(copied ? L("Copied ✓") : item.date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated)))
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(copied ? .green : .white.opacity(0.4))
                Spacer()
                if hovering {
                    Button(action: onDelete) {
                        Image(systemName: "trash")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(10)
        .frame(width: 155)
        .frame(maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(hovering ? 0.12 : 0.07))
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: onCopy)
        .help(L("Click to copy again"))
        .environment(\.locale, AppLocale.current)
    }
}
