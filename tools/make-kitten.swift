// Draws the white kitten with a Flipix mug for the donate window.
// usage: swift tools/make-kitten.swift Resources/donate/kitten.png
// then: sips -Z 420 Resources/donate/kitten.png (shown at 190 pt, no need to ship more)
// The PNG can be replaced by any picture with the same name.
import AppKit

let ctx = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
// Drawn on a 512 grid with y going down.
ctx.translateBy(x: 0, y: 1024)
ctx.scaleBy(x: 2, y: -2)

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 255) -> CGColor {
    CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a / 255)
}
let fur = rgb(255, 255, 255), line = rgb(226, 210, 208), pink = rgb(255, 190, 200), ink = rgb(46, 32, 36)
let violet = rgb(124, 58, 237), violetDark = rgb(91, 33, 182)

func ellipse(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> CGPath {
    CGPath(ellipseIn: CGRect(x: cx - rx, y: cy - ry, width: rx * 2, height: ry * 2), transform: nil)
}
func fillStroke(_ path: CGPath, fill: CGColor?, stroke: CGColor?, width: CGFloat = 4) {
    if let fill { ctx.addPath(path); ctx.setFillColor(fill); ctx.fillPath() }
    if let stroke {
        ctx.addPath(path)
        ctx.setStrokeColor(stroke)
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()
    }
}
func lines(_ segments: [(CGPoint, CGPoint)], color: CGColor, width: CGFloat) {
    let p = CGMutablePath()
    for (a, b) in segments { p.move(to: a); p.addLine(to: b) }
    fillStroke(p, fill: nil, stroke: color, width: width)
}

// Soft lavender glow behind.
ctx.saveGState()
ctx.addPath(ellipse(256, 290, 230, 230))
ctx.clip()
ctx.drawRadialGradient(CGGradient(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colorComponents: [237 / 255, 228 / 255, 1, 1, 237 / 255, 228 / 255, 1, 0.5, 1, 1, 1, 0], locations: [0, 0.45, 1], count: 3)!,
                       startCenter: CGPoint(x: 256, y: 290), startRadius: 0, endCenter: CGPoint(x: 256, y: 290), endRadius: 230, options: [])
ctx.restoreGState()

// Tail curling up on the left.
let tail = CGMutablePath()
tail.move(to: CGPoint(x: 170, y: 410))
tail.addCurve(to: CGPoint(x: 120, y: 300), control1: CGPoint(x: 90, y: 420), control2: CGPoint(x: 70, y: 330))
tail.addCurve(to: CGPoint(x: 138, y: 318), control1: CGPoint(x: 140, y: 290), control2: CGPoint(x: 150, y: 305))
tail.addCurve(to: CGPoint(x: 180, y: 385), control1: CGPoint(x: 110, y: 345), control2: CGPoint(x: 130, y: 385))
fillStroke(tail, fill: fur, stroke: line)

// Body.
fillStroke(ellipse(256, 370, 118, 100), fill: fur, stroke: line)

// Ears.
let ears = CGMutablePath()
ears.move(to: CGPoint(x: 160, y: 175)); ears.addLine(to: CGPoint(x: 150, y: 70))
ears.addQuadCurve(to: CGPoint(x: 165, y: 68), control: CGPoint(x: 155, y: 62)); ears.addLine(to: CGPoint(x: 230, y: 128))
ears.move(to: CGPoint(x: 352, y: 175)); ears.addLine(to: CGPoint(x: 362, y: 70))
ears.addQuadCurve(to: CGPoint(x: 347, y: 68), control: CGPoint(x: 357, y: 62)); ears.addLine(to: CGPoint(x: 282, y: 128))
fillStroke(ears, fill: fur, stroke: line)
let inner = CGMutablePath()
inner.addLines(between: [CGPoint(x: 170, y: 150), CGPoint(x: 163, y: 92), CGPoint(x: 208, y: 133)]); inner.closeSubpath()
inner.addLines(between: [CGPoint(x: 342, y: 150), CGPoint(x: 349, y: 92), CGPoint(x: 304, y: 133)]); inner.closeSubpath()
fillStroke(inner, fill: pink, stroke: nil)

// Head.
fillStroke(ellipse(256, 215, 122, 104), fill: fur, stroke: line)

// Blush.
fillStroke(ellipse(188, 258, 22, 13), fill: rgb(255, 170, 185, 110), stroke: nil)
fillStroke(ellipse(324, 258, 22, 13), fill: rgb(255, 170, 185, 110), stroke: nil)

// Eyes with highlights.
for x: CGFloat in [212, 300] {
    fillStroke(ellipse(x, 222, 17, 21), fill: ink, stroke: nil)
    fillStroke(ellipse(x + 6, 213, 6.5, 6.5), fill: fur, stroke: nil)
    fillStroke(ellipse(x - 5, 230, 3, 3), fill: fur, stroke: nil)
}

// Nose and the little "ω" mouth.
let nose = CGMutablePath()
nose.move(to: CGPoint(x: 248, y: 246))
nose.addQuadCurve(to: CGPoint(x: 264, y: 246), control: CGPoint(x: 256, y: 242))
nose.addQuadCurve(to: CGPoint(x: 256, y: 257), control: CGPoint(x: 262, y: 254))
nose.addQuadCurve(to: CGPoint(x: 248, y: 246), control: CGPoint(x: 250, y: 254))
fillStroke(nose, fill: rgb(255, 140, 160), stroke: nil)
let mouth = CGMutablePath()
mouth.move(to: CGPoint(x: 256, y: 257))
mouth.addQuadCurve(to: CGPoint(x: 244, y: 270), control: CGPoint(x: 256, y: 270))
mouth.addQuadCurve(to: CGPoint(x: 234, y: 262), control: CGPoint(x: 234, y: 270))
mouth.move(to: CGPoint(x: 256, y: 257))
mouth.addQuadCurve(to: CGPoint(x: 268, y: 270), control: CGPoint(x: 256, y: 270))
mouth.addQuadCurve(to: CGPoint(x: 278, y: 262), control: CGPoint(x: 278, y: 270))
fillStroke(mouth, fill: nil, stroke: ink, width: 3.2)

// Whiskers.
lines((-1...1).flatMap { i -> [(CGPoint, CGPoint)] in
    let i = CGFloat(i)
    return [(CGPoint(x: 170, y: 250 + i * 10), CGPoint(x: 110, y: 244 + i * 18)),
            (CGPoint(x: 342, y: 250 + i * 10), CGPoint(x: 402, y: 244 + i * 18))]
}, color: rgb(200, 186, 184), width: 2.4)

// The mug, held between the front paws: the Flipix mark (F and its faint mirror image) and steam.
let mug = CGPath(roundedRect: CGRect(x: 214, y: 352, width: 84, height: 92), cornerWidth: 16, cornerHeight: 16, transform: nil)
ctx.saveGState()
ctx.addPath(mug)
ctx.clip()
ctx.drawLinearGradient(CGGradient(colorsSpace: nil, colors: [rgb(192, 132, 252), rgb(109, 40, 217)] as CFArray, locations: [0, 1])!,
                       start: CGPoint(x: 0, y: 352), end: CGPoint(x: 0, y: 444), options: [])
ctx.restoreGState()
fillStroke(mug, fill: nil, stroke: violetDark, width: 3)
let handle = CGMutablePath()
handle.addArc(center: .zero, radius: 1, startAngle: -80 * .pi / 180, endAngle: 80 * .pi / 180, clockwise: false,
              transform: CGAffineTransform(translationX: 304, y: 395).scaledBy(x: 20, y: 23))
fillStroke(handle, fill: nil, stroke: violetDark, width: 9)
lines([(CGPoint(x: 262, y: 378), CGPoint(x: 262, y: 424)), (CGPoint(x: 262, y: 380), CGPoint(x: 284, y: 380)),
       (CGPoint(x: 262, y: 400), CGPoint(x: 279, y: 400))], color: rgb(255, 255, 255, 235), width: 5)
lines([(CGPoint(x: 250, y: 378), CGPoint(x: 250, y: 424)), (CGPoint(x: 250, y: 380), CGPoint(x: 228, y: 380)),
       (CGPoint(x: 250, y: 400), CGPoint(x: 233, y: 400))], color: rgb(255, 255, 255, 110), width: 5)
for i in 0..<3 {
    let x = 234 + CGFloat(i) * 22
    let steam = CGMutablePath()
    steam.move(to: CGPoint(x: x, y: 340))
    steam.addCurve(to: CGPoint(x: x, y: 300), control1: CGPoint(x: x - 10, y: 325), control2: CGPoint(x: x + 10, y: 315))
    fillStroke(steam, fill: nil, stroke: violet.copy(alpha: 0.55)!, width: 4)
}

// Paws over the mug.
fillStroke(ellipse(214, 410, 26, 20), fill: fur, stroke: line)
fillStroke(ellipse(298, 410, 26, 20), fill: fur, stroke: line)
lines([206, 214, 222, 290, 298, 306].map { (CGPoint(x: $0, y: 419), CGPoint(x: $0, y: 426)) }, color: line, width: 2.5)

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "kitten.png")
try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: out)
print("wrote \(out.path)")
