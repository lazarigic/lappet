// Writes the README's download button as an SVG.  Usage: swift make_button.swift docs/download.svg
//
// The text and the Apple logo are turned into outlines, so the button looks the same in every
// browser: an SVG shown as an image on GitHub cannot load a font.
import AppKit

let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "download.svg"
let size = CGSize(width: 240, height: 64)

func number(_ value: CGFloat) -> String { String(format: "%.2f", Double(value)) }

/// The outline of `text` as SVG path data, plus its bounds, with the baseline at y = 0.
func outline(_ text: String, font: NSFont) -> (CGMutablePath, CGRect) {
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
    let result = CGMutablePath()
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        let attributes = CTRunGetAttributes(run) as NSDictionary
        let runFont = attributes[kCTFontAttributeName as String] as! CTFont
        for index in 0..<CTRunGetGlyphCount(run) {
            var glyph = CGGlyph()
            var position = CGPoint.zero
            CTRunGetGlyphs(run, CFRange(location: index, length: 1), &glyph)
            CTRunGetPositions(run, CFRange(location: index, length: 1), &position)
            guard let path = CTFontCreatePathForGlyph(runFont, glyph, nil) else { continue }
            // SVG's y axis points down.
            result.addPath(path, transform: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: position.x, ty: 0))
        }
    }
    return (result, result.boundingBoxOfPath)
}

func svgPath(_ path: CGPath, x: CGFloat, y: CGFloat) -> String {
    var data = ""
    path.applyWithBlock { pointer in
        let element = pointer.pointee
        func p(_ i: Int) -> String { "\(number(element.points[i].x + x)) \(number(element.points[i].y + y))" }
        switch element.type {
        case .moveToPoint: data += "M\(p(0))"
        case .addLineToPoint: data += "L\(p(0))"
        case .addQuadCurveToPoint: data += "Q\(p(0)) \(p(1))"
        case .addCurveToPoint: data += "C\(p(0)) \(p(1)) \(p(2))"
        case .closeSubpath: data += "Z"
        @unknown default: break
        }
    }
    return "<path fill=\"#fff\" d=\"\(data)\"/>"
}

let (logo, logoBox) = outline("\u{F8FF}", font: .systemFont(ofSize: 29, weight: .regular))
let (label, labelBox) = outline("Download for macOS", font: .systemFont(ofSize: 18, weight: .semibold))
let gap: CGFloat = 12
let left = (size.width - logoBox.width - gap - labelBox.width) / 2
let middle = size.height / 2

let svg = """
<svg xmlns="http://www.w3.org/2000/svg" width="240" height="64" viewBox="0 0 240 64" role="img" aria-label="Download for macOS">
<rect x=".5" y=".5" width="239" height="63" rx="16" fill="#1d1d1f" stroke="#fff" stroke-opacity=".22"/>
\(svgPath(logo, x: left - logoBox.minX, y: middle - logoBox.midY - 1))
\(svgPath(label, x: left + logoBox.width + gap - labelBox.minX, y: middle + 6.5))
</svg>

"""
try svg.write(toFile: output, atomically: true, encoding: .utf8)
print("wrote \(output)")
