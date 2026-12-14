// Draws the Lappet app icon (1024×1024 PNG).  Usage: swift make_icon.swift out.png
//
// The picture: a dark screen with a warm flap (a lappet) hanging from its top edge,
// and three dots on the flap for the things kept in it. Everything is drawn here in code.
import AppKit

let size: CGFloat = 1024
let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"

let image = NSImage(size: NSSize(width: size, height: size), flipped: true) { _ in
    // macOS icon grid: an 824×824 rounded square centered on the canvas.
    let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)

    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowBlurRadius = 28
    shadow.shadowOffset = NSSize(width: 0, height: -10)
    shadow.set()
    NSColor.black.setFill()
    tilePath.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.saveGraphicsState()
    tilePath.addClip()

    // The screen: graphite, a little lighter toward the bottom.
    NSGradient(colors: [
        NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.13, alpha: 1),
        NSColor(calibratedRed: 0.17, green: 0.19, blue: 0.24, alpha: 1),
    ])!.draw(in: tile, angle: -90)

    // The flap: hangs from the top edge, square shoulders, round bottom.
    let flapWidth: CGFloat = 430
    let flapHeight: CGFloat = 470
    let left = size / 2 - flapWidth / 2
    let right = size / 2 + flapWidth / 2
    let top = tile.minY
    let bottom = top + flapHeight
    let radius = flapWidth / 2
    let flap = NSBezierPath()
    flap.move(to: NSPoint(x: left, y: top))
    flap.line(to: NSPoint(x: left, y: bottom - radius))
    flap.appendArc(withCenter: NSPoint(x: size / 2, y: bottom - radius), radius: radius,
                   startAngle: 180, endAngle: 0, clockwise: true)
    flap.line(to: NSPoint(x: right, y: top))
    flap.close()

    NSGraphicsContext.saveGraphicsState()
    let glow = NSShadow()
    glow.shadowColor = NSColor(calibratedRed: 1.0, green: 0.45, blue: 0.25, alpha: 0.45)
    glow.shadowBlurRadius = 60
    glow.shadowOffset = NSSize(width: 0, height: -18)
    glow.set()
    NSColor(calibratedRed: 1.0, green: 0.55, blue: 0.30, alpha: 1).setFill()
    flap.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGraphicsContext.saveGraphicsState()
    flap.addClip()
    NSGradient(colors: [
        NSColor(calibratedRed: 1.00, green: 0.76, blue: 0.36, alpha: 1),
        NSColor(calibratedRed: 0.98, green: 0.42, blue: 0.36, alpha: 1),
    ])!.draw(in: NSRect(x: left, y: top, width: flapWidth, height: flapHeight), angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    // Three dots across the widest part of the flap.
    let dot: CGFloat = 56
    let gap: CGFloat = 46
    let rowY = bottom - radius - dot / 2 + 6
    var x = size / 2 - (dot * 3 + gap * 2) / 2
    NSColor(calibratedRed: 0.10, green: 0.11, blue: 0.14, alpha: 0.92).setFill()
    for _ in 0..<3 {
        NSBezierPath(ovalIn: NSRect(x: x, y: rowY, width: dot, height: dot)).fill()
        x += dot + gap
    }

    NSGraphicsContext.restoreGraphicsState()
    return true
}

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    fatalError("could not render the icon")
}
try png.write(to: URL(fileURLWithPath: output))
print("icon written to \(output)")
