import AVFoundation
import SwiftUI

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
