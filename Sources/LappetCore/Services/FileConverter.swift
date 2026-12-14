import AppKit
import AVFoundation
import UniformTypeIdentifiers

/// Converts files dropped on the notch: images with sips, video and audio with AVFoundation.
@MainActor
final class FileConverter: ObservableObject {
    enum Format: String, CaseIterable, Identifiable {
        case jpg, png, heic, pdf, mp4, m4a
        var id: String { rawValue }
        var title: String { rawValue.uppercased() }

        var sipsName: String? {
            switch self {
            case .jpg: return "jpeg"
            case .png: return "png"
            case .heic: return "heic"
            case .pdf: return "pdf"
            default: return nil
            }
        }
    }

    enum Kind { case image, video, audio, other }

    /// Paths of files being converted right now.
    @Published private(set) var busy: Set<String> = []
    @Published private(set) var lastError: String?

    nonisolated static func kind(of url: URL) -> Kind {
        guard let type = UTType(filenameExtension: url.pathExtension.lowercased()) else { return .other }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
        if type.conforms(to: .audio) { return .audio }
        return .other
    }

    nonisolated static func targets(for url: URL) -> [Format] {
        let ext = url.pathExtension.lowercased()
        let all: [Format]
        switch kind(of: url) {
        case .image: all = [.jpg, .png, .heic, .pdf]
        case .video: all = [.mp4, .m4a]
        case .audio: all = [.m4a]
        case .other: all = []
        }
        return all.filter { $0.rawValue != ext && !(ext == "jpeg" && $0 == .jpg) }
    }

    /// The format used when files are dropped on "Convert".
    nonisolated static func defaultTarget(for url: URL) -> Format? {
        let ext = url.pathExtension.lowercased()
        switch kind(of: url) {
        case .image: return (ext == "jpg" || ext == "jpeg") ? .png : .jpg
        case .video: return ext == "mp4" ? .m4a : .mp4
        case .audio: return ext == "m4a" ? nil : .m4a
        case .other: return nil
        }
    }

    func convert(_ url: URL, to format: Format, completion: @escaping @MainActor (URL?) -> Void) {
        let output = Self.outputURL(for: url, format: format)
        busy.insert(url.path)
        let finish: @Sendable (Bool, String?) -> Void = { ok, error in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.busy.remove(url.path)
                    self.lastError = ok ? nil : (error ?? L("Conversion failed"))
                    if !ok { NSSound.beep() }
                    completion(ok ? output : nil)
                }
            }
        }

        if let sips = format.sipsName {
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/sips")
                process.arguments = ["-s", "format", sips, url.path, "--out", output.path]
                process.standardOutput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice
                do {
                    try process.run()
                    process.waitUntilExit()
                    finish(process.terminationStatus == 0 && FileManager.default.fileExists(atPath: output.path), nil)
                } catch {
                    finish(false, error.localizedDescription)
                }
            }
            return
        }

        let asset = AVURLAsset(url: url)
        let preset = format == .m4a ? AVAssetExportPresetAppleM4A : AVAssetExportPresetHighestQuality
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            finish(false, nil)
            return
        }
        session.outputURL = output
        session.outputFileType = format == .m4a ? .m4a : .mp4
        session.shouldOptimizeForNetworkUse = format == .mp4
        nonisolated(unsafe) let exporter = session
        session.exportAsynchronously {
            finish(exporter.status == .completed, exporter.error?.localizedDescription)
        }
    }

    /// Next to the original when that folder is writable, otherwise in Downloads; never overwrites.
    private static func outputURL(for url: URL, format: Format) -> URL {
        let fm = FileManager.default
        var folder = url.deletingLastPathComponent()
        if !fm.isWritableFile(atPath: folder.path) {
            folder = fm.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        }
        let base = url.deletingPathExtension().lastPathComponent
        var candidate = folder.appendingPathComponent(base).appendingPathExtension(format.rawValue)
        var n = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(base) \(n)").appendingPathExtension(format.rawValue)
            n += 1
        }
        return candidate
    }
}
