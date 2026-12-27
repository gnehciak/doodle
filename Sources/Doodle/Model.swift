import AppKit

struct Sample {
    var p: CGPoint
    var r: CGFloat
}

func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
func mid(_ a: Sample, _ b: Sample) -> Sample {
    Sample(p: CGPoint(x: (a.p.x + b.p.x) / 2, y: (a.p.y + b.p.y) / 2), r: (a.r + b.r) / 2)
}

func noAnim(_ body: () -> Void) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    body()
    CATransaction.commit()
}

enum Gfx {
    /// Backing scale for layers made by hand. Set from the screens at launch.
    static var scale: CGFloat = 2

    static func image(size: CGSize, _ body: () -> Void) -> CGImage? {
        let w = Int(ceil(size.width * scale)), h = Int(ceil(size.height * scale))
        guard w > 0, h > 0, let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        body()
        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage
    }

    static func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        if let d = base.fontDescriptor.withDesign(.rounded), let f = NSFont(descriptor: d, size: size) { return f }
        return base
    }

    /// Dark ink on light colours, white on the rest.
    static func ink(on c: NSColor) -> NSColor {
        let s = c.usingColorSpace(.sRGB) ?? c
        let lum = 0.299 * s.redComponent + 0.587 * s.greenComponent + 0.114 * s.blueComponent
        return lum > 0.72 ? hex(0x1F1F24) : .white
    }

    /// Circles joined by quads, all wound the same way so a nonzero fill is their union.
    static func blob(_ s: [Sample]) -> CGPath {
        let path = CGMutablePath()
        for (i, a) in s.enumerated() {
            let sides = a.r < 3 ? 8 : (a.r < 8 ? 12 : 18)
            for j in 0..<sides {
                let ang = -2 * CGFloat.pi * CGFloat(j) / CGFloat(sides)
                let q = CGPoint(x: a.p.x + cos(ang) * a.r, y: a.p.y + sin(ang) * a.r)
                if j == 0 { path.move(to: q) } else { path.addLine(to: q) }
            }
            path.closeSubpath()
            guard i + 1 < s.count else { continue }
            let b = s[i + 1]
            let dx = b.p.x - a.p.x, dy = b.p.y - a.p.y, len = hypot(dx, dy)
            guard len > 0.01 else { continue }
            let nx = -dy / len, ny = dx / len
            path.move(to: CGPoint(x: a.p.x + nx * a.r, y: a.p.y + ny * a.r))
            path.addLine(to: CGPoint(x: b.p.x + nx * b.r, y: b.p.y + ny * b.r))
            path.addLine(to: CGPoint(x: b.p.x - nx * b.r, y: b.p.y - ny * b.r))
            path.addLine(to: CGPoint(x: a.p.x - nx * a.r, y: a.p.y - ny * a.r))
            path.closeSubpath()
        }
        return path
    }

    static func dragRect(_ a: CGPoint, _ b: CGPoint, square: Bool) -> CGRect {
        var w = b.x - a.x, h = b.y - a.y
        if square {
            let s = max(abs(w), abs(h))
            w = w < 0 ? -s : s
            h = h < 0 ? -s : s
        }
        return CGRect(x: min(a.x, a.x + w), y: min(a.y, a.y + h), width: abs(w), height: abs(h))
    }

    static func shape(_ tool: Tool, _ a: CGPoint, _ b0: CGPoint, snap: Bool, width: CGFloat) -> CGPath {
        let path = CGMutablePath()
        switch tool {
        case .line, .arrow:
            var b = b0
            var ang = atan2(b.y - a.y, b.x - a.x)
            if snap {
                let step = CGFloat.pi / 4, len = dist(a, b)
                ang = (ang / step).rounded() * step
                b = CGPoint(x: a.x + cos(ang) * len, y: a.y + sin(ang) * len)
            }
            path.move(to: a)
            path.addLine(to: b)
            if tool == .arrow {
                let h = min(max(14, width * 4.5), max(dist(a, b) * 0.6, 6))
                let w1 = ang + .pi - 0.5, w2 = ang + .pi + 0.5
                path.move(to: CGPoint(x: b.x + cos(w1) * h, y: b.y + sin(w1) * h))
                path.addLine(to: b)
                path.addLine(to: CGPoint(x: b.x + cos(w2) * h, y: b.y + sin(w2) * h))
            }
        case .oval:
            path.addEllipse(in: dragRect(a, b0, square: snap))
        default:
            let r = dragRect(a, b0, square: snap)
            path.addRoundedRect(in: r, cornerWidth: min(6, r.width / 2), cornerHeight: min(6, r.height / 2))
        }
        return path
    }

    static func textImage(_ s: String, font: NSFont, color: NSColor) -> (CGImage, CGSize)? {
        let str = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color])
        let b = str.size()
        let size = CGSize(width: ceil(b.width) + 2, height: ceil(b.height))
        guard let img = image(size: size, { str.draw(at: CGPoint(x: 1, y: 0)) }) else { return nil }
        return (img, size)
    }

    static func badgeImage(_ n: Int, diameter d: CGFloat, color: NSColor) -> CGImage? {
        image(size: CGSize(width: d, height: d)) {
            NSColor.white.setFill()
            NSBezierPath(ovalIn: CGRect(x: 0, y: 0, width: d, height: d)).fill()
            color.setFill()
            let inset = max(2, d * 0.07)
            NSBezierPath(ovalIn: CGRect(x: 0, y: 0, width: d, height: d).insetBy(dx: inset, dy: inset)).fill()
            let str = NSAttributedString(string: "\(n)", attributes: [
                .font: rounded(d * (n > 9 ? 0.46 : 0.56), .bold), .foregroundColor: ink(on: color),
            ])
            let s = str.size()
            str.draw(at: CGPoint(x: (d - s.width) / 2, y: (d - s.height) / 2))
        }
    }
}

/// One thing on the canvas. `layer` shows it; `center` or `box` says where it can be touched.
final class Item {
    let layer: CALayer
    var center: CGPath? { didSet { hitCache = nil } }
    var hitWidth: CGFloat = 0
    var box: CGRect?
    var spot: CGRect?
    var number: Int?
    var offset = CGPoint.zero {
        didSet { noAnim { layer.setAffineTransform(CGAffineTransform(translationX: offset.x, y: offset.y)) } }
    }
    private var hitCache: (CGFloat, CGPath)?

    init(layer: CALayer) {
        self.layer = layer
        layer.contentsScale = Gfx.scale
    }

    static func shape(color: NSColor, width: CGFloat) -> Item {
        let l = CAShapeLayer()
        l.fillColor = nil
        l.strokeColor = color.cgColor
        l.lineWidth = width
        l.lineCap = .round
        l.lineJoin = .round
        let item = Item(layer: l)
        item.hitWidth = width
        return item
    }

    static func picture(_ image: CGImage, rect: CGRect) -> Item {
        let l = CALayer()
        l.contents = image
        l.frame = rect
        let item = Item(layer: l)
        item.box = rect
        return item
    }

    static func spotlight(_ rect: CGRect) -> Item {
        let item = Item(layer: CALayer())
        item.spot = rect
        item.box = rect
        return item
    }

    func setPath(_ p: CGPath) {
        (layer as? CAShapeLayer)?.path = p
        center = p
    }

    func place(center c: CGPoint) {
        guard let b = box else { return }
        let r = CGRect(x: c.x - b.width / 2, y: c.y - b.height / 2, width: b.width, height: b.height)
        box = r
        noAnim { layer.frame = r }
    }

    func hit(_ p: CGPoint, tol: CGFloat) -> Bool {
        let q = p - offset
        if let b = box { return b.insetBy(dx: -tol, dy: -tol).contains(q) }
        guard let c = center else { return false }
        if hitCache?.0 != tol {
            hitCache = (tol, c.copy(strokingWithWidth: hitWidth + tol * 2, lineCap: .round, lineJoin: .round, miterLimit: 2))
        }
        return hitCache!.1.contains(q)
    }
}

/// Builds a freehand stroke as it is drawn. Long strokes are split into layers that stop
/// changing, so each new point redraws only the newest piece.
final class StrokeBuilder {
    let item = Item(layer: CALayer())
    private let color: CGColor
    private let width: CGFloat
    private let variable: Bool
    private var pts: [Sample] = []
    private var chunkStart = 0
    private var live: CAShapeLayer!

    init(color: NSColor, width: CGFloat, variable: Bool) {
        self.color = color.cgColor
        self.width = width
        self.variable = variable
        live = makeChunk()
    }

    private func makeChunk() -> CAShapeLayer {
        let l = CAShapeLayer()
        l.contentsScale = Gfx.scale
        if variable {
            l.fillColor = color
        } else {
            l.fillColor = nil
            l.strokeColor = color
            l.lineWidth = width
            l.lineCap = .round
            l.lineJoin = .round
        }
        item.layer.addSublayer(l)
        return l
    }

    func add(_ p: CGPoint, pressure: CGFloat?) {
        if let last = pts.last, dist(last.p, p) < 0.6 { return }
        var r = width / 2
        if variable, let pr = pressure {
            let target = width / 2 * (0.3 + 1.4 * min(max(pr, 0), 1))
            r = pts.last.map { $0.r * 0.6 + target * 0.4 } ?? target
        }
        pts.append(Sample(p: p, r: r))
        if pts.count - chunkStart > 150 {
            live.path = path(chunkStart, pts.count - 1)
            chunkStart = pts.count - 1
            live = makeChunk()
        }
        live.path = path(chunkStart, pts.count)
    }

    func finish() {
        let c = CGMutablePath()
        if let f = pts.first {
            c.move(to: f.p)
            if pts.count == 1 { c.addLine(to: CGPoint(x: f.p.x + 0.01, y: f.p.y)) }
            for s in pts.dropFirst() { c.addLine(to: s.p) }
        }
        item.hitWidth = variable ? (pts.map(\.r).max() ?? width / 2) * 2 : width
        item.center = c
    }

    /// Curve piece k runs between the midpoints either side of point k, bending at k.
    private func piece(_ k: Int) -> (Sample, Sample, Sample) {
        let c = pts[k]
        let s = k == 0 ? c : mid(pts[k - 1], c)
        let e = k == pts.count - 1 ? c : mid(c, pts[k + 1])
        return (s, c, e)
    }

    private func path(_ a: Int, _ b: Int) -> CGPath {
        if variable {
            var out: [Sample] = []
            for k in a..<b {
                let (s, c, e) = piece(k)
                let steps = max(1, Int(ceil((dist(s.p, c.p) + dist(c.p, e.p)) / 3)))
                for j in (k == a ? 0 : 1)...steps {
                    let t = CGFloat(j) / CGFloat(steps), u = 1 - t
                    out.append(Sample(
                        p: CGPoint(x: u * u * s.p.x + 2 * u * t * c.p.x + t * t * e.p.x,
                                   y: u * u * s.p.y + 2 * u * t * c.p.y + t * t * e.p.y),
                        r: u * u * s.r + 2 * u * t * c.r + t * t * e.r))
                }
            }
            return Gfx.blob(out)
        }
        let p = CGMutablePath()
        for k in a..<b {
            let (s, c, e) = piece(k)
            if k == a { p.move(to: s.p) }
            p.addQuadCurve(to: e.p, control: c.p)
        }
        if pts.count == 1 { p.addLine(to: CGPoint(x: pts[0].p.x + 0.01, y: pts[0].p.y)) }
        return p
    }
}
