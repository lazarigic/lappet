import AppKit
import SwiftUI
import Combine

struct NowPlaying: Equatable {
    var title = ""
    var artist = ""
    var album = ""
    var duration: Double = 0
    var elapsed: Double = 0
    var rate: Double = 0
    var timestamp = Date()
    var isPlaying = false
    var bundleID: String?
    var appName: String?

    var hasContent: Bool { !title.isEmpty }

    /// Playback position now, extrapolated from the last report.
    func position(at date: Date) -> Double {
        guard isPlaying else { return max(0, elapsed) }
        let speed = rate > 0 ? rate : 1
        let value = elapsed + date.timeIntervalSince(timestamp) * speed
        return duration > 0 ? min(max(0, value), duration) : max(0, value)
    }
}

/// Splits helper output into lines (called on the pipe's background queue).
final class LineReader: @unchecked Sendable {
    private var buffer = Data()
    private let onLine: @Sendable (Data) -> Void

    init(onLine: @escaping @Sendable (Data) -> Void) {
        self.onLine = onLine
    }

    func feed(_ data: Data) {
        buffer.append(data)
        while let index = buffer.firstIndex(of: 0x0A) {
            let line = buffer.subdata(in: buffer.startIndex..<index)
            buffer.removeSubrange(buffer.startIndex...index)
            if !line.isEmpty { onLine(line) }
        }
    }
}

/// Talks to the Now Playing helper (system perl + libLappetMedia.dylib).
///
/// The helper is the only way to read what is playing system-wide: Apple offers no public API for
/// it, so it loads the private MediaRemote framework. See `Helper/` and the README.
/// In demo mode no helper is started and a small built-in playlist plays instead.
@MainActor
final class MediaController: ObservableObject {
    @Published private(set) var now = NowPlaying()
    @Published private(set) var artwork: NSImage?
    @Published private(set) var accent: Color = .white
    @Published private(set) var helperFailed = false

    private var process: Process?
    private var input: FileHandle?
    private var artworkID: String?
    private var restarts = 0
    private var stopping = false
    private let demo: Bool
    private var demoIndex = 0
    private var demoTimer: Timer?

    init(demo: Bool = false) {
        self.demo = demo
    }

    func start() {
        if demo {
            startDemo()
        } else {
            launch()
        }
    }

    func stop() {
        stopping = true
        process?.terminate()
    }

    private func launch() {
        guard let dylib = Bundle.main.url(forResource: "libLappetMedia", withExtension: "dylib"),
              let script = Bundle.main.url(forResource: "lappet-media", withExtension: "pl") else {
            NSLog("Lappet: media helper files missing from the app bundle")
            helperFailed = true
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = [script.path, dylib.path]
        let output = Pipe()
        let input = Pipe()
        process.standardOutput = output
        process.standardInput = input
        process.standardError = FileHandle.nullDevice

        let reader = LineReader { [weak self] line in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.handle(line) }
            }
        }
        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
            } else {
                reader.feed(data)
            }
        }
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.helperExited() }
            }
        }
        do {
            try process.run()
            self.process = process
            self.input = input.fileHandleForWriting
        } catch {
            NSLog("Lappet: could not start media helper: \(error.localizedDescription)")
            helperFailed = true
        }
    }

    private func helperExited() {
        process = nil
        input = nil
        guard !stopping else { return }
        restarts += 1
        guard restarts <= 5 else {
            helperFailed = true
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            MainActor.assumeIsolated { self?.launch() }
        }
    }

    private func handle(_ line: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: line),
              let info = object as? [String: Any],
              info["type"] as? String == "info" else { return }
        restarts = 0
        helperFailed = false

        var next = NowPlaying()
        next.title = info["title"] as? String ?? ""
        next.artist = info["artist"] as? String ?? ""
        next.album = info["album"] as? String ?? ""
        next.duration = (info["duration"] as? NSNumber)?.doubleValue ?? 0
        next.elapsed = (info["elapsed"] as? NSNumber)?.doubleValue ?? 0
        next.rate = (info["rate"] as? NSNumber)?.doubleValue ?? 0
        next.isPlaying = (info["playing"] as? NSNumber)?.boolValue ?? false
        if let ts = (info["timestamp"] as? NSNumber)?.doubleValue {
            next.timestamp = Date(timeIntervalSince1970: ts)
        }
        if let pid = (info["pid"] as? NSNumber)?.int32Value, pid > 0,
           let app = NSRunningApplication(processIdentifier: pid) {
            next.bundleID = app.bundleIdentifier
            next.appName = app.localizedName
        }

        let newArtworkID = info["artworkId"] as? String
        if let encoded = info["artwork"] as? String,
           let data = Data(base64Encoded: encoded),
           let image = NSImage(data: data) {
            artwork = image
            artworkID = newArtworkID
            accent = Self.accentColor(for: image)
        } else if newArtworkID == nil || next.title.isEmpty {
            if artwork != nil {
                artwork = nil
                artworkID = nil
                accent = .white
            }
        }
        if next != now { now = next }
    }

    // MARK: Commands

    private func send(_ command: String) {
        try? input?.write(contentsOf: Data((command + "\n").utf8))
    }

    func togglePlayPause() {
        if !demo { send("toggle") }
        let date = Date()
        now.elapsed = now.position(at: date)
        now.timestamp = date
        now.isPlaying.toggle()
    }

    func nextTrack() {
        if demo { loadDemoTrack(demoIndex + 1, playing: now.isPlaying) } else { send("next") }
    }

    func previousTrack() {
        if demo { loadDemoTrack(demoIndex - 1, playing: now.isPlaying) } else { send("prev") }
    }

    func seek(to seconds: Double) {
        if !demo { send("seek \(seconds)") }
        now.elapsed = seconds
        now.timestamp = Date()
    }

    func openSourceApp() {
        guard let id = now.bundleID,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: Demo playlist

    private func startDemo() {
        loadDemoTrack(0, playing: true, elapsed: 47)
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.now.isPlaying, self.now.duration > 0,
                      self.now.position(at: Date()) >= self.now.duration else { return }
                self.loadDemoTrack(self.demoIndex + 1, playing: true)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        demoTimer = timer
    }

    private func loadDemoTrack(_ index: Int, playing: Bool, elapsed: Double = 0) {
        let tracks = DemoData.tracks
        demoIndex = (index % tracks.count + tracks.count) % tracks.count
        let track = tracks[demoIndex]
        var next = NowPlaying()
        next.title = track.title
        next.artist = track.artist
        next.album = track.album
        next.duration = track.duration
        next.elapsed = elapsed
        next.rate = 1
        next.timestamp = Date()
        next.isPlaying = playing
        next.appName = DemoData.playerName
        let image = DemoData.artwork(for: track)
        artwork = image
        accent = Self.accentColor(for: image)
        now = next
    }

    // MARK: Artwork color

    private static func accentColor(for image: NSImage) -> Color {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return .white }
        var pixel = [UInt8](repeating: 0, count: 4)
        let drawn: Bool = pixel.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                      bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard drawn else { return .white }
        let base = NSColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
                           blue: CGFloat(pixel[2]) / 255, alpha: 1)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        base.usingColorSpace(.deviceRGB)?.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        if saturation < 0.15 { return Color(white: 0.92) }
        return Color(hue: Double(hue), saturation: Double(min(1, saturation * 1.25)), brightness: Double(max(0.82, brightness)))
    }
}
