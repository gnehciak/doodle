import AppKit

// Draws the Doodle icon: a smiling crayon that has just drawn a squiggle.
// Usage: make_icon <out.png>

let S: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(S), pixelsHigh: Int(S), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

func rgb(_ v: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
            blue: CGFloat(v & 0xFF) / 255, alpha: a)
}

// Tile
let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
let squircle = NSBezierPath(roundedRect: tile, xRadius: 186, yRadius: 186)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: NSColor(white: 0, alpha: 0.28).cgColor)
rgb(0xFFE08A).setFill()
squircle.fill()
ctx.restoreGState()
ctx.saveGState()
squircle.addClip()
NSGradient(colors: [rgb(0xFFF1B8), rgb(0xFFD166), rgb(0xFFB35C)])!.draw(in: tile, angle: -70)

// Squiggle the crayon has drawn
let squiggle = NSBezierPath()
squiggle.move(to: NSPoint(x: 205, y: 330))
squiggle.curve(to: NSPoint(x: 360, y: 300), controlPoint1: NSPoint(x: 235, y: 420), controlPoint2: NSPoint(x: 330, y: 400))
squiggle.curve(to: NSPoint(x: 500, y: 275), controlPoint1: NSPoint(x: 385, y: 215), controlPoint2: NSPoint(x: 470, y: 195))
squiggle.curve(to: NSPoint(x: 560, y: 330), controlPoint1: NSPoint(x: 515, y: 315), controlPoint2: NSPoint(x: 535, y: 335))
squiggle.lineWidth = 46
squiggle.lineCapStyle = .round
squiggle.lineJoinStyle = .round
rgb(0xFF5C7A).setStroke()
squiggle.stroke()

// Crayon, drawn upright then tilted so its tip sits at the end of the squiggle
ctx.translateBy(x: 560, y: 330)
ctx.rotate(by: -.pi / 4.6)
let w: CGFloat = 210, bodyH: CGFloat = 400, tipH: CGFloat = 150
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor(white: 0, alpha: 0.22).cgColor)
ctx.beginTransparencyLayer(auxiliaryInfo: nil)

// Tip
let tip = NSBezierPath()
tip.move(to: NSPoint(x: -w / 2 + 24, y: tipH))
tip.line(to: NSPoint(x: -26, y: 22))
tip.curve(to: NSPoint(x: 26, y: 22), controlPoint1: NSPoint(x: -10, y: -8), controlPoint2: NSPoint(x: 10, y: -8))
tip.line(to: NSPoint(x: w / 2 - 24, y: tipH))
tip.close()
rgb(0xFF5C7A).setFill()
tip.fill()

// Body
let body = NSBezierPath(roundedRect: NSRect(x: -w / 2, y: tipH - 20, width: w, height: bodyH), xRadius: 46, yRadius: 46)
rgb(0x5B8DEF).setFill()
body.fill()
// Paper wrapper bands
rgb(0x3F6FD6).setFill()
NSBezierPath(rect: NSRect(x: -w / 2, y: tipH + 44, width: w, height: 22)).fill()
NSBezierPath(rect: NSRect(x: -w / 2, y: tipH + bodyH - 100, width: w, height: 22)).fill()
// Sheen
rgb(0xFFFFFF, 0.22).setFill()
NSBezierPath(roundedRect: NSRect(x: -w / 2 + 22, y: tipH + 4, width: 30, height: bodyH - 48), xRadius: 15, yRadius: 15).fill()
ctx.endTransparencyLayer()
ctx.setShadow(offset: .zero, blur: 0, color: nil)

// Face
let faceY = tipH + bodyH / 2 - 10
rgb(0x1F2A44).setFill()
for x in [-44, 44] as [CGFloat] {
    NSBezierPath(ovalIn: NSRect(x: x - 15, y: faceY, width: 30, height: 38)).fill()
}
rgb(0xFFFFFF).setFill()
for x in [-44, 44] as [CGFloat] {
    NSBezierPath(ovalIn: NSRect(x: x - 3, y: faceY + 20, width: 11, height: 11)).fill()
}
let smile = NSBezierPath()
smile.move(to: NSPoint(x: -30, y: faceY - 22))
smile.curve(to: NSPoint(x: 30, y: faceY - 22), controlPoint1: NSPoint(x: -16, y: faceY - 52), controlPoint2: NSPoint(x: 16, y: faceY - 52))
smile.lineWidth = 12
smile.lineCapStyle = .round
rgb(0x1F2A44).setStroke()
smile.stroke()
rgb(0xFF9FB5, 0.85).setFill()
for x in [-78, 78] as [CGFloat] {
    NSBezierPath(ovalIn: NSRect(x: x - 17, y: faceY - 30, width: 34, height: 22)).fill()
}
ctx.restoreGState()

try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
