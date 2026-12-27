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

    static func font(_ size: CGFloat, _ weight: NSFont.Weight, _ face: Face = .rounded) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        if let d = base.fontDescriptor.withDesign([.rounded, .serif, .monospaced][face.rawValue]), let f = NSFont(descriptor: d, size: size) { return f }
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

    /// The outline of a shape, and an arrow's heads apart from it so that they stay solid when it is dashed.
    static func shape(_ tool: Tool, _ a: CGPoint, _ b0: CGPoint, snap: Bool, width: CGFloat, twoHeads: Bool) -> (CGPath, CGPath?) {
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
                let h = min(max(14, width * 4.5), max(dist(a, b) * 0.6, 6)), heads = CGMutablePath()
                for (tip, back) in twoHeads ? [(b, ang + .pi), (a, ang)] : [(b, ang + .pi)] {
                    heads.move(to: CGPoint(x: tip.x + cos(back - 0.5) * h, y: tip.y + sin(back - 0.5) * h))
                    heads.addLine(to: tip)
                    heads.addLine(to: CGPoint(x: tip.x + cos(back + 0.5) * h, y: tip.y + sin(back + 0.5) * h))
                }
                return (path, heads)
            }
        case .oval:
            path.addEllipse(in: dragRect(a, b0, square: snap))
        default:
            let r = dragRect(a, b0, square: snap)
            path.addRoundedRect(in: r, cornerWidth: min(6, r.width / 2), cornerHeight: min(6, r.height / 2))
        }
        return (path, nil)
    }

    /// Space round text that has a coloured box behind it.
    static func textMargin(_ font: NSFont) -> CGSize { CGSize(width: ceil(font.pointSize * 0.4), height: ceil(font.pointSize * 0.16)) }

    static func boxedTextImage(_ s: String, font: NSFont, color: NSColor) -> (CGImage, CGSize)? {
        let str = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: ink(on: color)])
        let b = str.size(), m = textMargin(font)
        let size = CGSize(width: ceil(b.width) + 2 + m.width * 2, height: ceil(b.height) + m.height * 2)
        guard let img = image(size: size, {
            color.setFill()
            let r = min(size.height / 2, font.pointSize * 0.35)
            NSBezierPath(roundedRect: CGRect(origin: .zero, size: size), xRadius: r, yRadius: r).fill()
            str.draw(at: CGPoint(x: 1 + m.width, y: m.height))
        }) else { return nil }
        return (img, size)
    }

    static func textImage(_ s: String, font: NSFont, color: NSColor) -> (CGImage, CGSize)? {
        let str = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color])
        let b = str.size()
        let size = CGSize(width: ceil(b.width) + 2, height: ceil(b.height))
        guard let img = image(size: size, { str.draw(at: CGPoint(x: 1, y: 0)) }) else { return nil }
        return (img, size)
    }

    /// 1, 2, 3 or A, B, C and on to AA after Z.
    static func label(_ n: Int, letters: Bool) -> String {
        guard letters else { return "\(n)" }
        var n = n, out = ""
        while n > 0 {
            out = String(UnicodeScalar(UInt8(65 + (n - 1) % 26))) + out
            n = (n - 1) / 26
        }
        return out
    }

    static func badgeImage(_ label: String, diameter d: CGFloat, color: NSColor) -> CGImage? {
        image(size: CGSize(width: d, height: d)) {
            NSColor.white.setFill()
            NSBezierPath(ovalIn: CGRect(x: 0, y: 0, width: d, height: d)).fill()
            color.setFill()
            let inset = max(2, d * 0.07)
            NSBezierPath(ovalIn: CGRect(x: 0, y: 0, width: d, height: d).insetBy(dx: inset, dy: inset)).fill()
            let str = NSAttributedString(string: label, attributes: [
                .font: font(d * (label.count > 1 ? 0.46 : 0.56), .bold), .foregroundColor: ink(on: color),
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
    var oval = false  // a round spotlight
    var filled = false
    private var heads: CAShapeLayer?
    /// What the eraser has left of it, or nil if it is whole.
    var kept: CGPath? {
        didSet {
            noAnim {
                guard let kept else {
                    layer.mask = nil
                    return
                }
                let mask = layer.mask as? CAShapeLayer ?? CAShapeLayer()
                mask.contentsScale = Gfx.scale
                var t = CGAffineTransform(translationX: -(box?.minX ?? 0), y: -(box?.minY ?? 0))
                mask.path = kept.copy(using: &t)
                if layer.mask !== mask { layer.mask = mask }
            }
        }
    }
    var number: Int?
    var offset = CGPoint.zero {
        didSet { noAnim { layer.setAffineTransform(CGAffineTransform(translationX: offset.x, y: offset.y)) } }
    }
    private var hitCache: (CGFloat, CGPath)?

    init(layer: CALayer) {
        self.layer = layer
        layer.contentsScale = Gfx.scale
    }

    static func shape(color: NSColor, width: CGFloat, dash: Dash = .solid, fill: Fill = .none) -> Item {
        let l = CAShapeLayer()
        l.fillColor = nil
        l.strokeColor = color.cgColor
        l.lineWidth = width
        l.lineCap = .round
        l.lineJoin = .round
        switch dash {
        case .solid: break
        case .dashed: l.lineDashPattern = [NSNumber(value: Double(max(width * 2, 6))), NSNumber(value: Double(max(width * 2.4, 8)))]
        case .dotted: l.lineDashPattern = [0.01, NSNumber(value: Double(max(width * 2, 5)))]
        }
        if fill != .none { l.fillColor = color.withAlphaComponent(fill == .tint ? 0.25 : 1).cgColor }
        let item = Item(layer: l)
        item.filled = fill != .none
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

    static func spotlight(_ rect: CGRect, oval: Bool) -> Item {
        let item = Item(layer: CALayer())
        item.spot = rect
        item.oval = oval
        item.box = rect
        return item
    }

    func setPath(_ body: CGPath, heads ends: CGPath?) {
        guard let l = layer as? CAShapeLayer else { return }
        let all = CGMutablePath()
        all.addPath(body)
        if let ends { all.addPath(ends) }
        center = all
        guard let ends, l.lineDashPattern != nil else {
            l.path = all
            return
        }
        l.path = body
        if heads == nil {
            let h = CAShapeLayer()
            h.contentsScale = Gfx.scale
            h.fillColor = l.strokeColor
            l.addSublayer(h)
            heads = h
        }
        noAnim { heads?.path = ends.copy(strokingWithWidth: l.lineWidth, lineCap: .round, lineJoin: .round, miterLimit: 2) }
    }

    private static let everywhere = CGPath(rect: CGRect(x: -20000, y: -20000, width: 40000, height: 40000), transform: nil)

    /// Takes away the part under the eraser on its way from a to b.
    func rub(_ a: CGPoint, _ b: CGPoint, width: CGFloat) {
        let line = CGMutablePath()
        line.move(to: a - offset)
        line.addLine(to: a == b ? CGPoint(x: b.x - offset.x + 0.01, y: b.y - offset.y) : b - offset)
        let gone = line.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 2)
        kept = (kept ?? Item.everywhere).subtracting(gone, using: .winding)
    }

    /// True once there is nothing left to see.
    var rubbedAway: Bool {
        guard let kept else { return false }
        let body: CGPath
        if let b = box {
            body = CGPath(rect: b.insetBy(dx: b.width * 0.12, dy: b.height * 0.2), transform: nil)
        } else if let c = center {
            body = filled ? c : c.copy(strokingWithWidth: max(1, hitWidth * 0.6), lineCap: .round, lineJoin: .round, miterLimit: 2)
        } else { return false }
        let left = body.intersection(kept, using: .winding)
        return left.isEmpty || max(left.boundingBox.width, left.boundingBox.height) < 2
    }

    func place(center c: CGPoint) {
        guard let b = box else { return }
        let r = CGRect(x: c.x - b.width / 2, y: c.y - b.height / 2, width: b.width, height: b.height)
        box = r
        noAnim { layer.frame = r }
    }

    /// Whether something this wide at p reaches it, rubbed out there already or not.
    func near(_ p: CGPoint, _ tol: CGFloat) -> Bool {
        reaches(p - offset, tol)
    }

    func hit(_ p: CGPoint, tol: CGFloat) -> Bool {
        let q = p - offset
        if let kept, !kept.contains(q) { return false }
        return reaches(q, tol)
    }

    private func reaches(_ q: CGPoint, _ tol: CGFloat) -> Bool {
        if filled, center?.contains(q) == true { return true }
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
    enum Kind { case constant, pressure, brush, chisel, straight }

    let item = Item(layer: CALayer())
    private let color: CGColor
    private let width: CGFloat
    private let kind: Kind
    private var travelled: CGFloat = 0
    private var pts: [Sample] = []
    private var chunkStart = 0
    private var live: CAShapeLayer!

    init(color: NSColor, width: CGFloat, kind: Kind) {
        self.color = color.cgColor
        self.width = width
        self.kind = kind
        live = makeChunk()
    }

    private func makeChunk() -> CAShapeLayer {
        let l = CAShapeLayer()
        l.contentsScale = Gfx.scale
        if kind == .pressure || kind == .brush {
            l.fillColor = color
        } else if kind == .chisel {
            // The edge of the nib has some thickness of its own.
            l.fillColor = color
            l.strokeColor = color
            l.lineWidth = max(2, width * 0.16)
            l.lineJoin = .round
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
        if kind == .straight {
            if pts.count == 2 { pts.removeLast() }
            pts.append(Sample(p: p, r: width / 2))
            live.path = path(0, pts.count)
            return
        }
        let step = pts.last.map { dist($0.p, p) } ?? 0
        if !pts.isEmpty, step < 0.6 { return }
        travelled += step
        var r = width / 2
        if kind == .pressure, let pr = pressure {
            let target = width / 2 * (0.3 + 1.4 * min(max(pr, 0), 1))
            r = pts.last.map { $0.r * 0.6 + target * 0.4 } ?? target
        } else if kind == .brush {
            let press = 0.25 + 1.5 * sqrt(min(max(pressure ?? 0.35, 0), 1))
            let speed = 0.6 + 0.4 / (1 + step / (width * 3))
            let target = width / 2 * press * speed * min(1, 0.12 + travelled / (width * 3))
            r = pts.last.map { $0.r * 0.65 + target * 0.35 } ?? target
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
        if kind == .brush {
            if travelled < width {
                for i in pts.indices { pts[i].r = width * 0.45 }  // a dab
            } else {
                // Comes to a point.
                var left: CGFloat = 0
                for i in stride(from: pts.count - 1, through: chunkStart + 1, by: -1) {
                    pts[i].r *= min(1, 0.08 + left / (width * 3))
                    left += dist(pts[i].p, pts[i - 1].p)
                }
            }
            live.path = path(chunkStart, pts.count)
        }
        let c = CGMutablePath()
        if let f = pts.first {
            c.move(to: f.p)
            if pts.count == 1 { c.addLine(to: CGPoint(x: f.p.x + 0.01, y: f.p.y)) }
            for s in pts.dropFirst() { c.addLine(to: s.p) }
        }
        item.hitWidth = kind == .pressure || kind == .brush ? (pts.map(\.r).max() ?? width / 2) * 2 : width
        item.center = c
    }

    /// The area a slanted flat nib sweeps over. Every piece winds the same way, so overlaps don't leave holes.
    private func nib(_ s: [Sample]) -> CGPath {
        let half = width * 0.42, n = CGPoint(x: cos(1.15) * half, y: sin(1.15) * half), path = CGMutablePath()
        guard let first = s.first else { return path }
        for (a, b) in s.count == 1 ? [(first, first)] : Array(zip(s, s.dropFirst())) {
            let across = (b.p.x - a.p.x) * n.y - (b.p.y - a.p.y) * n.x
            let corners = [a.p + n, b.p + n, b.p - n, a.p - n]
            path.addLines(between: across >= 0 ? corners : corners.reversed())
            path.closeSubpath()
        }
        return path
    }

    /// Curve piece k runs between the midpoints either side of point k, bending at k.
    private func piece(_ k: Int) -> (Sample, Sample, Sample) {
        let c = pts[k]
        let s = k == 0 ? c : mid(pts[k - 1], c)
        let e = k == pts.count - 1 ? c : mid(c, pts[k + 1])
        return (s, c, e)
    }

    private func path(_ a: Int, _ b: Int) -> CGPath {
        if kind == .pressure || kind == .brush || kind == .chisel {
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
            return kind == .chisel ? nib(out) : Gfx.blob(out)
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
