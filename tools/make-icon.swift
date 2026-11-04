// Draws the Flipix app icon: a white F and its mirror image across a dotted axis, on a violet-to-coral squircle.
// usage: swift tools/make-icon.swift Resources/icon-1024.png
import AppKit
import CoreText

let size: CGFloat = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func gradient(_ colors: [CGColor], _ locations: [CGFloat]) -> CGGradient {
    CGGradient(colorsSpace: space, colors: colors as CFArray, locations: locations)!
}

/// Continuous-corner rounded rect, close to the macOS icon shape.
func squircle(_ r: CGRect, _ radius: CGFloat) -> CGPath {
    let p = CGMutablePath()
    let k: CGFloat = 1.28  // corner extent relative to radius
    let c = radius * k
    p.move(to: CGPoint(x: r.minX + c, y: r.minY))
    p.addLine(to: CGPoint(x: r.maxX - c, y: r.minY))
    p.addCurve(to: CGPoint(x: r.maxX, y: r.minY + c), control1: CGPoint(x: r.maxX - c * 0.25, y: r.minY),
               control2: CGPoint(x: r.maxX, y: r.minY + c * 0.25))
    p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - c))
    p.addCurve(to: CGPoint(x: r.maxX - c, y: r.maxY), control1: CGPoint(x: r.maxX, y: r.maxY - c * 0.25),
               control2: CGPoint(x: r.maxX - c * 0.25, y: r.maxY))
    p.addLine(to: CGPoint(x: r.minX + c, y: r.maxY))
    p.addCurve(to: CGPoint(x: r.minX, y: r.maxY - c), control1: CGPoint(x: r.minX + c * 0.25, y: r.maxY),
               control2: CGPoint(x: r.minX, y: r.maxY - c * 0.25))
    p.addLine(to: CGPoint(x: r.minX, y: r.minY + c))
    p.addCurve(to: CGPoint(x: r.minX + c, y: r.minY), control1: CGPoint(x: r.minX, y: r.minY + c * 0.25),
               control2: CGPoint(x: r.minX + c * 0.25, y: r.minY))
    p.closeSubpath()
    return p
}

func drawText(_ text: String, size fontSize: CGFloat, weight: NSFont.Weight, center: CGPoint, fill: CGColor) {
    var font = NSFont.systemFont(ofSize: fontSize, weight: weight)
    if let rounded = font.fontDescriptor.withDesign(.rounded) { font = NSFont(descriptor: rounded, size: fontSize) ?? font }
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor(cgColor: fill)!]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
    let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
    ctx.textPosition = CGPoint(x: center.x - bounds.midX, y: center.y - bounds.midY)
    CTLineDraw(line, ctx)
}

// Background
let bg = CGRect(x: 100, y: 100, width: 824, height: 824)
let bgPath = squircle(bg, 145)
ctx.saveGState()
ctx.addPath(bgPath)
ctx.clip()
ctx.drawLinearGradient(gradient([color(0x4F46E5), color(0x9333EA), color(0xF43F5E), color(0xFB923C)], [0, 0.42, 0.8, 1]),
                       start: CGPoint(x: bg.minX, y: bg.maxY), end: CGPoint(x: bg.maxX, y: bg.minY), options: [])
// soft light from the top
ctx.drawRadialGradient(gradient([color(0xFFFFFF, 0.28), color(0xFFFFFF, 0)], [0, 1]),
                       startCenter: CGPoint(x: 380, y: 900), startRadius: 0,
                       endCenter: CGPoint(x: 380, y: 900), endRadius: 620, options: [])
ctx.restoreGState()

// The mark: a solid F and its ghosted mirror image across a dotted axis, with a flip arrow above.
func letterPath(_ text: String, size fontSize: CGFloat) -> CGPath {
    var font = NSFont.systemFont(ofSize: fontSize, weight: .black)
    if let rounded = font.fontDescriptor.withDesign(.rounded) { font = NSFont(descriptor: rounded, size: fontSize) ?? font }
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: font]))
    let path = CGMutablePath()
    for run in CTLineGetGlyphRuns(line) as! [CTRun] {
        let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
        let count = CTRunGetGlyphCount(run)
        var glyphs = [CGGlyph](repeating: 0, count: count)
        var positions = [CGPoint](repeating: .zero, count: count)
        CTRunGetGlyphs(run, CFRange(), &glyphs)
        CTRunGetPositions(run, CFRange(), &positions)
        for i in 0..<count {
            if let g = CTFontCreatePathForGlyph(runFont, glyphs[i], nil) {
                path.addPath(g, transform: CGAffineTransform(translationX: positions[i].x, y: positions[i].y))
            }
        }
    }
    return path
}

let axisX: CGFloat = 512
let f = letterPath("F", size: 470)
let fb = f.boundingBoxOfPath
let gap: CGFloat = 34
// solid F to the right of the axis, vertically centred a bit low to leave room for the arrow
var right = CGAffineTransform(translationX: axisX + gap - fb.minX, y: 455 - fb.midY)
let solid = f.copy(using: &right)!
// mirror image to the left
var left = CGAffineTransform(translationX: axisX - gap + fb.minX, y: 455 - fb.midY).scaledBy(x: -1, y: 1)
let ghost = f.copy(using: &left)!

ctx.saveGState()
ctx.addPath(ghost)
ctx.setFillColor(color(0xFFFFFF, 0.26))
ctx.fillPath()
ctx.addPath(ghost)
ctx.setStrokeColor(color(0xFFFFFF, 0.6))
ctx.setLineWidth(5)
ctx.strokePath()
ctx.restoreGState()

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 40, color: color(0x1E0B4B, 0.45))
ctx.addPath(solid)
ctx.setFillColor(color(0xFFFFFF))
ctx.fillPath()
ctx.restoreGState()

// dotted mirror axis
ctx.saveGState()
ctx.setStrokeColor(color(0xFFFFFF, 0.7))
ctx.setLineWidth(10)
ctx.setLineCap(.round)
ctx.setLineDash(phase: 0, lengths: [0.1, 30])
ctx.move(to: CGPoint(x: axisX, y: 205))
ctx.addLine(to: CGPoint(x: axisX, y: 705))
ctx.strokePath()
ctx.restoreGState()

// flip arrow arching from the ghost over to the solid letter
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: color(0x1E0B4B, 0.35))
ctx.setStrokeColor(color(0xFFFFFF))
ctx.setLineWidth(28)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
let start = CGPoint(x: 330, y: 745), control = CGPoint(x: 512, y: 880), end = CGPoint(x: 694, y: 745)
ctx.move(to: start)
ctx.addQuadCurve(to: end, control: control)
ctx.strokePath()
let angle = atan2(end.y - control.y, end.x - control.x)
let len: CGFloat = 62, spread: CGFloat = 0.6
ctx.move(to: CGPoint(x: end.x - len * cos(angle - spread), y: end.y - len * sin(angle - spread)))
ctx.addLine(to: end)
ctx.addLine(to: CGPoint(x: end.x - len * cos(angle + spread), y: end.y - len * sin(angle + spread)))
ctx.strokePath()
ctx.restoreGState()

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-1024.png")
let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: out)
print("wrote \(out.path)")
