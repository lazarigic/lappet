import AVFoundation
import SwiftUI

struct HomeView: View {
    @ObservedObject var vm: NotchViewModel
    let media: MediaController
    let calendar: CalendarService
    let weather: WeatherService

    var body: some View {
        HStack(spacing: 12) {
            MediaCard(media: media)
            CalendarCard(calendar: calendar, weather: weather)
                .frame(width: 200)
            MirrorTile(vm: vm)
                .frame(width: 104)
        }
    }
}

// MARK: - Music

struct MediaCard: View {
    @ObservedObject var media: MediaController
    @State private var scrubbing: Double?

    var body: some View {
        Card {
            if media.now.hasContent {
                player
            } else {
                emptyState
            }
        }
    }

    private var player: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                ArtworkView(image: media.artwork, size: 58, corner: 12)
                    .shadow(color: media.accent.opacity(0.35), radius: 10, y: 3)
                    .onTapGesture { media.openSourceApp() }
                    .help(media.now.appName.map { L("Open %@", $0) } ?? "")
                VStack(alignment: .leading, spacing: 3) {
                    Text(media.now.title)
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                EqualizerBars(playing: media.now.isPlaying, color: media.accent, maxHeight: 16)
            }
            progress
            HStack(spacing: 26) {
                Spacer(minLength: 0)
                ControlButton(symbol: "backward.fill", size: 15) { media.previousTrack() }
                ControlButton(symbol: media.now.isPlaying ? "pause.fill" : "play.fill", size: 20) {
                    media.togglePlayPause()
                }
                ControlButton(symbol: "forward.fill", size: 15) { media.nextTrack() }
                Spacer(minLength: 0)
            }
        }
    }

    private var subtitle: String {
        let parts = [media.now.artist, media.now.appName ?? ""].filter { !$0.isEmpty }
        return parts.isEmpty ? " " : parts.joined(separator: " · ")
    }

    private var progress: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let duration = media.now.duration
            let position = scrubbing ?? media.now.position(at: context.date)
            VStack(spacing: 3) {
                GeometryReader { geo in
                    let fraction = duration > 0 ? min(1, max(0, position / duration)) : 0
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.18))
                        Capsule().fill(media.accent)
                            .frame(width: max(4, geo.size.width * fraction))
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
                            }
                    )
                }
                .frame(height: 10)
                HStack {
                    Text(format(position))
                    Spacer()
                    Text(duration > 0 ? "-" + format(max(0, duration - position)) : "")
                }
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.5))
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Spacer(minLength: 0)
            Image(systemName: "music.note")
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(.white.opacity(0.35))
            Text(media.helperFailed ? L("Now Playing is unavailable") : L("Nothing is playing"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
            Text(L("Play something in Music, Spotify or a browser"))
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.35))
                .multilineTextAlignment(.center)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }

    private func format(_ seconds: Double) -> String {
        guard seconds.isFinite else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

struct ControlButton: View {
    let symbol: String
    var size: CGFloat = 16
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .frame(width: 32, height: 28)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(hovering ? 0.1 : 0)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

// MARK: - Calendar

struct CalendarCard: View {
    @ObservedObject var calendar: CalendarService
    @ObservedObject var weather: WeatherService

    private static let weekday: DateFormatter = {
        let f = DateFormatter()
        f.locale = AppLocale.current
        f.dateFormat = "EEEE"
        return f
    }()

    /// 14:30 or 2:30 PM, whichever the system uses.
    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.locale = AppLocale.current
        f.dateStyle = .none
        f.timeStyle = .short
        return f
    }()

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 7) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(Self.weekday.string(from: Date()).capitalized)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.red.opacity(0.9))
                    Text(verbatim: "\(Calendar.current.component(.day, from: Date()))")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                    Spacer(minLength: 0)
                    if let snap = weather.snapshot {
                        WeatherNow(snap: snap, size: 15)
                    }
                }
                // The summary line only when there is room (at most two events).
                if let snap = weather.snapshot, calendar.entries.count <= 2 {
                    Text(verbatim: "\(WeatherCode.text(snap.code)) · ↑\(WeatherCode.degrees(snap.high)) ↓\(WeatherCode.degrees(snap.low))")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                        .padding(.top, -4)
                }
                content
                Spacer(minLength: 0)
                if calendar.authorized, calendar.entries.isEmpty, let snap = weather.snapshot, !snap.hours.isEmpty {
                    HourlyStrip(hours: snap.hours)
                }
            }
        }
    }

    @ViewBuilder private var content: some View {
        if !calendar.authorized {
            VStack(alignment: .leading, spacing: 6) {
                Text(calendar.denied ? L("Calendar access was denied.") : L("Show today's meetings here."))
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.55))
                Button(calendar.denied ? L("Open Settings") : L("Connect Calendar")) {
                    calendar.requestAccess()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.white.opacity(0.14)))
            }
        } else if calendar.entries.isEmpty {
            Text(L("No more events today"))
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.55))
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(calendar.entries.prefix(3)) { entry in
                    EventRow(entry: entry, timeText: timeText(entry))
                }
            }
        }
    }

    private func timeText(_ entry: CalendarService.Entry) -> String {
        if entry.isAllDay { return L("All day") }
        if entry.isNow(Date()) { return L("Now · until %@", Self.time.string(from: entry.end)) }
        return "\(Self.time.string(from: entry.start)) - \(Self.time.string(from: entry.end))"
    }
}

struct EventRow: View {
    let entry: CalendarService.Entry
    let timeText: String

    var body: some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 2)
                .fill(entry.color)
                .frame(width: 3, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                Text(timeText)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if let url = entry.joinURL {
                Button {
                    NSWorkspace.shared.open(url)
                } label: {
                    Image(systemName: "video.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.green.opacity(0.85)))
                }
                .buttonStyle(.plain)
                .help(L("Join the meeting"))
            }
        }
    }
}

// MARK: - Mirror

struct MirrorTile: View {
    @ObservedObject var vm: NotchViewModel
    @State private var denied = false

    var body: some View {
        ZStack {
            if vm.mirrorOn && !denied {
                CameraPreview(onDenied: { denied = true })
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(.white.opacity(0.85))
                            .padding(6)
                    }
            } else {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(0.07))
                VStack(spacing: 6) {
                    Image(systemName: denied ? "video.slash.fill" : "person.crop.square.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                    Text(denied ? L("Allow camera") : L("Mirror"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if denied {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
                    NSWorkspace.shared.open(url)
                }
                denied = false
                return
            }
            withAnimation(.easeInOut(duration: 0.2)) { vm.mirrorOn.toggle() }
        }
        .help(L("Mirror: check how you look before a call"))
    }
}

/// Owns the capture session; works off the main thread.
final class CameraController: @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "lappet.camera")
    private var configured = false
    /// Only touched on `queue`. False once the mirror closed, so a late permission answer
    /// cannot start the camera behind a closed panel.
    private var wanted = false

    func start(completion: @escaping @Sendable (Bool) -> Void) {
        queue.async { self.wanted = true }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            run(completion)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                if granted { self.run(completion) } else { completion(false) }
            }
        default:
            completion(false)
        }
    }

    private func run(_ completion: @escaping @Sendable (Bool) -> Void) {
        queue.async {
            guard self.wanted else { return }
            if !self.configured {
                self.session.beginConfiguration()
                self.session.sessionPreset = .high
                guard let device = AVCaptureDevice.default(for: .video),
                      let input = try? AVCaptureDeviceInput(device: device),
                      self.session.canAddInput(input) else {
                    self.session.commitConfiguration()
                    completion(false)
                    return
                }
                self.session.addInput(input)
                self.session.commitConfiguration()
                self.configured = true
            }
            if !self.session.isRunning { self.session.startRunning() }
            completion(true)
        }
    }

    func stop() {
        queue.async {
            self.wanted = false
            if self.session.isRunning { self.session.stopRunning() }
        }
    }
}

final class CameraPreviewNSView: NSView {
    let camera: CameraController
    private let preview: AVCaptureVideoPreviewLayer
    var onDenied: (() -> Void)?

    override init(frame frameRect: NSRect) {
        let camera = CameraController()
        self.camera = camera
        self.preview = AVCaptureVideoPreviewLayer(session: camera.session)
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        preview.videoGravity = .resizeAspectFill
        preview.frame = bounds
        preview.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        layer?.addSublayer(preview)
    }

    required init?(coder: NSCoder) { nil }

    func start() {
        camera.start { [weak self] ok in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if ok {
                        if let connection = self.preview.connection, connection.isVideoMirroringSupported {
                            connection.automaticallyAdjustsVideoMirroring = false
                            connection.isVideoMirrored = true
                        }
                    } else {
                        self.onDenied?()
                    }
                }
            }
        }
    }
}

struct CameraPreview: NSViewRepresentable {
    var onDenied: () -> Void

    func makeNSView(context: Context) -> CameraPreviewNSView {
        let view = CameraPreviewNSView(frame: .zero)
        view.onDenied = onDenied
        view.start()
        return view
    }

    func updateNSView(_ nsView: CameraPreviewNSView, context: Context) {}

    static func dismantleNSView(_ nsView: CameraPreviewNSView, coordinator: ()) {
        nsView.camera.stop()
    }
}

// MARK: - Weather

/// Current conditions: icon and temperature; the tooltip has the details.
struct WeatherNow: View {
    let snap: WeatherService.Snapshot
    var size: CGFloat = 13

    @State private var hovering = false

    var body: some View {
        Button(action: WeatherNow.openWeatherApp) {
            HStack(spacing: 4) {
                Image(systemName: WeatherCode.symbol(snap.code, isDay: snap.isDay))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: size - 1))
                Text(WeatherCode.degrees(snap.temp))
                    .font(.system(size: size, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.white.opacity(hovering ? 0.12 : 0)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(WeatherNow.details(snap) + "\n\n" + L("Click to open the Weather app"))
    }

    /// Opens Apple's Weather app.
    static func openWeatherApp() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.weather") else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    static func details(_ snap: WeatherService.Snapshot) -> String {
        var parts: [String] = []
        if !snap.place.isEmpty { parts.append(snap.place) }
        parts.append(L("%@, %@ (feels like %@)", WeatherCode.text(snap.code), WeatherCode.degrees(snap.temp), WeatherCode.degrees(snap.feelsLike)))
        parts.append(L("Today ↑%@ ↓%@ · rain %lld%% · wind %lld %@", WeatherCode.degrees(snap.high), WeatherCode.degrees(snap.low), snap.rainChance, Int(snap.wind.rounded()), snap.windUnit))
        let days = snap.days.prefix(3).map { day in
            "\(WeatherNow.weekday.string(from: day.id).capitalized): \(WeatherCode.text(day.code)), ↑\(WeatherCode.degrees(day.high)) ↓\(WeatherCode.degrees(day.low))"
        }
        parts.append(contentsOf: days)
        return parts.joined(separator: "\n")
    }

    static let weekday: DateFormatter = {
        let f = DateFormatter()
        f.locale = AppLocale.current
        f.dateFormat = "EEE"
        return f
    }()
}

/// The next hours, every third hour.
struct HourlyStrip: View {
    let hours: [WeatherService.Hour]

    /// "15" or "3 PM", whichever the system uses.
    private static let hour: DateFormatter = {
        let f = DateFormatter()
        f.locale = AppLocale.current
        f.setLocalizedDateFormatFromTemplate("j")
        return f
    }()

    var body: some View {
        let picked = stride(from: 0, to: hours.count, by: 3).map { hours[$0] }.prefix(4)
        HStack(spacing: 0) {
            ForEach(Array(picked.enumerated()), id: \.element.id) { index, hour in
                VStack(spacing: 3) {
                    Text(index == 0 ? L("Now") : Self.hour.string(from: hour.id))
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                    Image(systemName: WeatherCode.symbol(hour.code, isDay: hour.isDay))
                        .symbolRenderingMode(.multicolor)
                        .font(.system(size: 12))
                        .frame(height: 14)
                    Text(WeatherCode.degrees(hour.temp))
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                }
                .frame(maxWidth: .infinity)
                .help(hour.rainChance > 0 ? L("%@ · rain %lld%%", WeatherCode.text(hour.code), hour.rainChance) : WeatherCode.text(hour.code))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: WeatherNow.openWeatherApp)
    }
}

/// Small weather in the header of the other tabs.
struct WeatherChip: View {
    @ObservedObject var weather: WeatherService

    var body: some View {
        if let snap = weather.snapshot {
            WeatherNow(snap: snap, size: 11)
                .fixedSize()
                .foregroundStyle(.white.opacity(0.85))
        }
    }
}
