// Screen-region recorder for the README media. Needs the Screen Recording permission for the
// terminal (or agent) that runs it.
//
//   record rect <width> <height>
//       prints "x,y,width,height": a region of that size hanging from the top of the screen,
//       centered on the notch (or on the screen when there is no notch), in the global
//       top-left coordinates that `screencapture -R` uses.
//
//   record video <x,y,width,height> <seconds> <out.gif>
//       records that region and writes an animated GIF.
//
// Build it once:  swiftc -O scripts/record.swift -o build/record
import AppKit
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func parseRect(_ text: String) -> CGRect {
    let n = text.split(separator: ",").compactMap { Double($0) }
    guard n.count == 4 else { fail("expected x,y,width,height") }
    return CGRect(x: n[0], y: n[1], width: n[2], height: n[3])
}

let args = Array(CommandLine.arguments.dropFirst())
_ = NSApplication.shared

if args.first == "rect", args.count == 3, let width = Double(args[1]), let height = Double(args[2]) {
    let screens = NSScreen.screens
    guard let screen = screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main,
          let primary = screens.first else { fail("no screen") }
    var midX = screen.frame.midX
    if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
        midX = screen.frame.minX + left.width + (screen.frame.width - left.width - right.width) / 2
    }
    // AppKit counts from the bottom-left of the primary screen, screencapture from its top-left.
    let top = primary.frame.maxY - screen.frame.maxY
    print("\(Int(midX - width / 2)),\(Int(top)),\(Int(width)),\(Int(height))")
    exit(0)
}

guard args.first == "video", args.count >= 4, let seconds = Double(args[2]) else {
    fail("usage: record rect <width> <height> | record video <x,y,w,h> <seconds> <out.gif>")
}
let region = parseRect(args[1])
let gifURL = URL(fileURLWithPath: args[3])
let captureFPS = 20.0
let gifFPS = 10.0

struct Frame {
    let image: CGImage
    let time: Double
}

func scaled(_ image: CGImage, width: Int) -> CGImage {
    let height = Int((Double(image.height) * Double(width) / Double(image.width)).rounded())
    guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return image }
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    return context.makeImage() ?? image
}

func writeGIF(_ frames: [Frame], to url: URL, width: Int) {
    // One frame per GIF tick: the last captured frame at or before that moment.
    var picked: [CGImage] = []
    var index = 0
    var tick = 0.0
    let end = frames.last?.time ?? 0
    while tick <= end {
        while index + 1 < frames.count && frames[index + 1].time <= tick { index += 1 }
        picked.append(frames[index].image)
        tick += 1 / gifFPS
    }
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString,
                                                            picked.count, nil) else { fail("cannot write \(url.path)") }
    let loop = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary
    CGImageDestinationSetProperties(destination, loop)
    let delay = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / gifFPS,
                                                 kCGImagePropertyGIFUnclampedDelayTime: 1 / gifFPS]] as CFDictionary
    for image in picked {
        CGImageDestinationAddImage(destination, scaled(image, width: width), delay)
    }
    if !CGImageDestinationFinalize(destination) { fail("could not finish \(url.path)") }
}

Task {
    do {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.frame.contains(region.origin) }) ?? content.displays.first else {
            fail("no display to record")
        }
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = region.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
        configuration.width = Int(region.width) * 2
        configuration.height = Int(region.height) * 2
        configuration.showsCursor = false

        var frames: [Frame] = []
        let start = Date()
        print("recording")
        fflush(stdout)
        while true {
            let time = Date().timeIntervalSince(start)
            if time >= seconds { break }
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
            frames.append(Frame(image: image, time: time))
            let wait = Double(frames.count) / captureFPS - Date().timeIntervalSince(start)
            if wait > 0 { try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
        }
        writeGIF(frames, to: gifURL, width: Int(region.width))
        print("frames: \(frames.count)")
        exit(0)
    } catch {
        fail("recording failed: \(error.localizedDescription)")
    }
}
dispatchMain()
