import AppKit

/// How the toolbar is laid out: along the top or bottom, down a side, or folded into a circle in a corner.
enum Form { case row, column, circle }

/// One round button in the toolbar. It draws itself and reads its state when asked.
/// Painting is done at the original 34-point size and scaled up to fit.
final class Chip: NSView {
    private let paint: (NSRect, Bool) -> Void  // rect, hovering
    let action: () -> Void
    private var hover = false
    private var down = false
    /// Grows its picture from the middle while it opens out.
    var zoom: CGFloat = 1 { didSet { if zoom != oldValue { needsDisplay = true } } }

    init(width: CGFloat, tip: String, paint: @escaping (NSRect, Bool) -> Void, action: @escaping () -> Void) {
        self.paint = paint
        self.action = action
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 34))
        wantsLayer = true
        toolTip = tip
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
                                       owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let k = ToolbarView.scale
        let c = NSGraphicsContext.current?.cgContext
        if zoom != 1 {
            c?.translateBy(x: bounds.midX * (1 - zoom), y: bounds.midY * (1 - zoom))
            c?.scaleBy(x: zoom, y: zoom)
        }
        c?.scaleBy(x: k, y: k)
        paint(NSRect(x: 0, y: 0, width: bounds.width / k, height: bounds.height / k), hover || down)
    }

    override func mouseEntered(with event: NSEvent) { hover = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hover = false; needsDisplay = true }

    /// A press that stays put is a click. One that travels drags the whole toolbar.
    override func mouseDown(with event: NSEvent) {
        down = true
        needsDisplay = true
        let dragged = (window as? ToolbarPanel)?.track(event) ?? false
        down = false
        if dragged { hover = false }
        needsDisplay = true
        if !dragged { tap() }
    }

    func tap() {
        bounce()
        action()
    }

    func press(_ on: Bool) {
        down = on
        needsDisplay = true
    }

    private func bounce() {
        guard let l = layer else { return }
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        let a = CAKeyframeAnimation(keyPath: "transform")
        a.values = [0.82, 1.1, 1].map { (k: CGFloat) -> NSValue in
            var t = CATransform3DMakeTranslation(c.x, c.y, 0)
            t = CATransform3DScale(t, k, k, 1)
            t = CATransform3DTranslate(t, -c.x, -c.y, 0)
            return NSValue(caTransform3D: t)
        }
        a.keyTimes = [0, 0.55, 1]
        a.duration = 0.26
        l.add(a, forKey: "bounce")
    }
}

final class Separator: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(0.14).setFill()
        let wide = bounds.width > bounds.height
        NSRect(x: wide ? bounds.width * 0.26 : bounds.midX.rounded(), y: wide ? bounds.midY.rounded() : bounds.height * 0.26,
               width: wide ? bounds.width * 0.48 : 1, height: wide ? 1 : bounds.height * 0.48).fill()
    }
}

enum Ink {
    static func symbol(_ name: String, _ size: CGFloat, _ color: NSColor, in r: NSRect) {
        let base = NSImage(systemSymbolName: name, accessibilityDescription: nil)
            ?? NSImage(systemSymbolName: "questionmark", accessibilityDescription: nil)!
        let cfg = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        guard let img = base.withSymbolConfiguration(cfg) else { return }
        let s = img.size
        img.draw(in: NSRect(x: r.midX - s.width / 2, y: r.midY - s.height / 2, width: s.width, height: s.height))
    }

    static func pill(_ r: NSRect, _ color: NSColor) {
        color.setFill()
        NSBezierPath(roundedRect: r.insetBy(dx: 2, dy: 2), xRadius: 11, yRadius: 11).fill()
    }

    /// A pen torch lying at a slant, with its beam ending in a spark.
    static func laserPen(_ color: NSColor, in r: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let c = NSGraphicsContext.current?.cgContext
        c?.translateBy(x: r.midX, y: r.midY)
        c?.rotate(by: .pi / 4)
        c?.scaleBy(x: 0.86, y: 0.86)
        c?.translateBy(x: -0.4, y: 0)
        // Symbols get their colour's transparency twice, so this does too.
        color.withAlphaComponent(color.alphaComponent * color.alphaComponent).set()
        let body = NSBezierPath(roundedRect: NSRect(x: -13, y: -2.4, width: 13, height: 4.8), xRadius: 1.6, yRadius: 1.6)
        body.lineWidth = 1.4
        body.stroke()
        NSBezierPath(roundedRect: NSRect(x: 0.6, y: -1.7, width: 2, height: 3.4), xRadius: 0.6, yRadius: 0.6).fill()
        NSBezierPath(roundedRect: NSRect(x: -6.2, y: -0.7, width: 3.2, height: 1.4), xRadius: 0.7, yRadius: 0.7).fill()
        let light = NSBezierPath()
        light.lineWidth = 1.4
        light.lineCapStyle = .round
        light.move(to: NSPoint(x: 4.4, y: 0))
        light.line(to: NSPoint(x: 7, y: 0))
        for i in -2...2 {
            let a = CGFloat(i) * .pi / 4
            light.move(to: NSPoint(x: 9.4 + cos(a) * 1.8, y: sin(a) * 1.8))
            light.line(to: NSPoint(x: 9.4 + cos(a) * 3.7, y: sin(a) * 3.7))
        }
        light.stroke()
    }

    /// A short squiggle drawn with this pen.
    static func pen(_ kind: PenKind, _ color: NSColor, in r: NSRect) {
        let samples: [Sample] = (0...40).map { i in
            let t = CGFloat(i) / 40
            let size: CGFloat
            switch kind {
            case .constant: size = 1.3
            case .pressure: size = 0.9 + 1.5 * t
            case .brush: size = 0.25 + 2.9 * pow(sin(.pi * pow(t, 0.75)), 1.3)
            }
            return Sample(p: CGPoint(x: r.midX - 9.5 + 19 * t, y: r.midY + sin(t * 2 * .pi) * 5), r: size)
        }
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        c.setFillColor(color.cgColor)
        c.addPath(Gfx.blob(samples))
        c.fillPath()
    }

    static func marker(_ kind: MarkerKind, _ color: NSColor, in r: NSRect) {
        color.set()
        let p = NSBezierPath()
        switch kind {
        case .round, .straight:
            p.lineWidth = 6
            p.lineCapStyle = .round
            p.move(to: NSPoint(x: r.midX - 7, y: r.midY + (kind == .round ? -2 : 0)))
            if kind == .round {
                p.curve(to: NSPoint(x: r.midX + 7, y: r.midY + 2), controlPoint1: NSPoint(x: r.midX - 2, y: r.midY + 8),
                        controlPoint2: NSPoint(x: r.midX + 2, y: r.midY - 8))
            } else {
                p.lineCapStyle = .butt
                p.line(to: NSPoint(x: r.midX + 7, y: r.midY))
                for x in [r.midX - 9.5, r.midX + 9.5] {
                    p.move(to: NSPoint(x: x - 1, y: r.midY))
                    p.line(to: NSPoint(x: x + 1, y: r.midY))
                }
            }
            p.stroke()
        case .chisel:
            p.move(to: NSPoint(x: r.midX - 10, y: r.midY - 4))
            p.line(to: NSPoint(x: r.midX + 6, y: r.midY - 4))
            p.line(to: NSPoint(x: r.midX + 10, y: r.midY + 4))
            p.line(to: NSPoint(x: r.midX - 6, y: r.midY + 4))
            p.close()
            p.fill()
        }
    }

    static func text(_ s: String, _ font: NSFont, _ color: NSColor, in r: NSRect) {
        let str = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color])
        let size = str.size()
        str.draw(at: NSPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2))
    }

    static func dash(_ kind: Dash, _ color: NSColor, _ r: NSRect) {
        color.setStroke()
        let p = NSBezierPath()
        p.lineWidth = 2.6
        p.lineCapStyle = .round
        if kind == .dashed { p.setLineDash([3.6, 5], count: 2, phase: 0) }
        if kind == .dotted { p.setLineDash([0.01, 4.5], count: 2, phase: 0) }
        p.move(to: NSPoint(x: r.midX - 9, y: r.midY))
        p.line(to: NSPoint(x: r.midX + 9.1, y: r.midY))
        p.stroke()
    }

    static func arrow(both: Bool, _ color: NSColor, _ r: NSRect) {
        color.setStroke()
        let p = NSBezierPath()
        p.lineWidth = 2
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        p.move(to: NSPoint(x: r.midX - 8.5, y: r.midY))
        p.line(to: NSPoint(x: r.midX + 8.5, y: r.midY))
        for way in both ? [CGFloat(1), -1] : [1] {
            p.move(to: NSPoint(x: r.midX + way * 4, y: r.midY + 4.5))
            p.line(to: NSPoint(x: r.midX + way * 8.5, y: r.midY))
            p.line(to: NSPoint(x: r.midX + way * 4, y: r.midY - 4.5))
        }
        p.stroke()
    }

    static func fill(_ kind: Fill, oval: Bool, _ color: NSColor, _ r: NSRect) {
        let box = oval ? NSRect(x: r.midX - 8, y: r.midY - 8, width: 16, height: 16) : NSRect(x: r.midX - 9, y: r.midY - 7, width: 18, height: 14)
        let p = oval ? NSBezierPath(ovalIn: box) : NSBezierPath(roundedRect: box, xRadius: 3, yRadius: 3)
        if kind != .none {
            color.withAlphaComponent(color.alphaComponent * (kind == .tint ? 0.3 : 1)).setFill()
            p.fill()
        }
        color.setStroke()
        p.lineWidth = 1.6
        p.stroke()
    }

    /// A squiggle about to go, or one with a gap rubbed in it.
    static func erase(_ kind: EraserKind, _ color: NSColor, _ r: NSRect) {
        color.setStroke()
        func wave(_ a: CGFloat, _ b: CGFloat) {
            let p = NSBezierPath()
            p.lineWidth = 2.4
            p.lineCapStyle = .round
            for i in 0...20 {
                let t = a + (b - a) * CGFloat(i) / 20
                let q = NSPoint(x: r.midX - 9.5 + 19 * t, y: r.midY + sin(t * 2 * .pi) * 4.5)
                if i == 0 { p.move(to: q) } else { p.line(to: q) }
            }
            if kind == .whole { p.setLineDash([0.01, 4.2], count: 2, phase: 0) }
            p.stroke()
        }
        if kind == .whole { wave(0, 1) } else {
            wave(0, 0.3)
            wave(0.7, 1)
        }
    }

    static func laser(_ kind: LaserKind, _ color: NSColor, _ r: NSRect) {
        if kind == .trail { return comet(17, color, r) }
        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: r.midX - 4, y: r.midY - 4, width: 8, height: 8)).fill()
    }

    static func fade(_ i: Int, _ color: NSColor, _ r: NSRect) { comet([7, 13, 20][i], color, r) }

    private static func comet(_ length: CGFloat, _ color: NSColor, _ r: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }
        let from = r.midX - length / 2 + 0.5, to = r.midX + length / 2 - 3
        c.setFillColor(color.cgColor)
        c.addPath(Gfx.blob((0...12).map { i in
            let t = CGFloat(i) / 12
            return Sample(p: CGPoint(x: from + (to - from) * t, y: r.midY), r: 0.4 + 2.6 * t)
        }))
        c.fillPath()
    }

    static func box(_ on: Bool, _ color: NSColor, _ r: NSRect) {
        let letter = Gfx.font(13, .bold)
        guard on, let c = NSGraphicsContext.current?.cgContext else { return text("A", letter, color, in: r) }
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        color.setFill()
        NSBezierPath(roundedRect: NSRect(x: r.midX - 9, y: r.midY - 9, width: 18, height: 18), xRadius: 5, yRadius: 5).fill()
        c.setBlendMode(.destinationOut)
        text("A", letter, .black, in: r)
        c.endTransparencyLayer()
    }

    static func dim(_ i: Int, _ color: NSColor, _ r: NSRect) {
        let p = NSBezierPath(roundedRect: NSRect(x: r.midX - 9, y: r.midY - 7, width: 18, height: 14), xRadius: 3, yRadius: 3)
        p.append(NSBezierPath(ovalIn: NSRect(x: r.midX - 3.5, y: r.midY - 3.5, width: 7, height: 7)))
        p.windingRule = .evenOdd
        color.withAlphaComponent(color.alphaComponent * [0.3, 0.6, 1][i]).setFill()
        p.fill()
    }

    static var hover: NSColor { NSColor.labelColor.withAlphaComponent(0.09) }
}

/// The highlight part of the way between two buttons: a bead ahead, a shrinking tail behind and a thin neck joining them.
struct Drop {
    let tail: CGPoint, head: CGPoint  // middles
    let tailSize: CGFloat, headSize: CGFloat, corner: CGFloat  // half widths, and the corner radius of a full button
    let full: CGFloat
    private let way: CGPoint, length: CGFloat, round: CGFloat
    /// The hollow either side of the neck is part of a circle that touches both beads, so they run together smoothly.
    private let hollow: (middle: CGPoint, radius: CGFloat)?

    /// front and back run from 0 to 1: how far the bead and the tail have got.
    init(from a: NSRect, to b: NSRect, corner: CGFloat, front: CGFloat, back: CGFloat) {
        func at(_ t: CGFloat) -> CGPoint { CGPoint(x: a.midX + (b.midX - a.midX) * t, y: a.midY + (b.midY - a.midY) * t) }
        full = b.height / 2
        self.corner = corner
        tail = at(back)
        head = at(front)
        tailSize = full * (1 - 0.62 * front)
        headSize = full * (0.62 + 0.38 * back)
        length = hypot(head.x - tail.x, head.y - tail.y)
        let whole = max(hypot(b.midX - a.midX, b.midY - a.midY), 1)
        way = CGPoint(x: (b.midX - a.midX) / whole, y: (b.midY - a.midY) / whole)
        round = min(1, length / (full * 0.3))
        hollow = Drop.hollow(tailSize, headSize, apart: length, fill: max(0.24, 1 - length / (full * 3.2)))
    }

    /// Finds the circle that touches both beads from outside. fill sets the neck between the beads:
    /// 0 is as thin as it goes, 1 is straight sides.
    private static func hollow(_ a: CGFloat, _ b: CGFloat, apart d: CGFloat, fill: CGFloat) -> (middle: CGPoint, radius: CGFloat)? {
        guard d > abs(a - b) + 0.01 else { return nil }  // one bead is inside the other
        func middle(_ f: CGFloat) -> CGPoint {
            let x = (d * d + (a + f) * (a + f) - (b + f) * (b + f)) / (2 * d)
            return CGPoint(x: x, y: sqrt(max(0, (a + f) * (a + f) - x * x)))
        }
        let between = (a + d - b) / 2
        func neck(_ f: CGFloat) -> CGFloat {
            let m = middle(f), off = between - m.x
            return m.y - sqrt(max(0, f * f - off * off))
        }
        var low = max(0, (d - a - b) / 2), high = (a + b + d) * 40
        // Below some size the two hollows would meet and cut the neck.
        func open(_ f: CGFloat) -> Bool { middle(f).y - f >= min(a, b) * 0.14 }
        if !open(low) {
            var under = low, over = max(low, 1)
            while !open(over), over < high {
                under = over
                over *= 1.1
            }
            for _ in 0..<20 {
                let f = (under + over) / 2
                if open(f) { over = f } else { under = f }
            }
            low = over
        }
        let thin = neck(low), wanted = thin + (neck(high) - thin) * fill
        for _ in 0..<40 {
            let f = (low + high) / 2
            if neck(f) < wanted { low = f } else { high = f }
        }
        return (middle(high), high)
    }

    private var start: CGFloat { min(-tailSize, length - headSize) }
    private var end: CGFloat { max(tailSize, length + headSize) }

    /// Half the drop's thickness, u along the line from the tail's middle to the bead's.
    private func thickness(_ u: CGFloat) -> CGFloat {
        func ball(_ d: CGFloat, _ size: CGFloat) -> CGFloat { sqrt(max(0, size * size - d * d)) }
        var w = max(ball(u, tailSize), ball(u - length, headSize))
        if let h = hollow {
            // Where the circle touches each bead.
            let a = h.middle.x * tailSize / (tailSize + h.radius)
            let b = length + (h.middle.x - length) * headSize / (headSize + h.radius)
            if u > a, u < b { w = h.middle.y - ball(u - h.middle.x, h.radius) }
        }
        guard round < 1 else { return w }
        // Close to a button it takes on that button's rounded square.
        let big = max(tailSize, headSize), d = abs(tailSize > headSize ? u : u - length), over = d - (big - corner)
        let square = d > big ? 0 : (over <= 0 ? big : big - corner + sqrt(max(0, corner * corner - over * over)))
        return square + (w - square) * round
    }

    /// The thickness halfway along, for checking.
    var waist: CGFloat { thickness((tailSize + length - headSize) / 2) / full }

    var bounds: NSRect {
        let a = CGPoint(x: tail.x + way.x * start, y: tail.y + way.y * start), b = CGPoint(x: tail.x + way.x * end, y: tail.y + way.y * end)
        let sx = abs(way.y) * full, sy = abs(way.x) * full
        return NSRect(x: min(a.x, b.x) - sx, y: min(a.y, b.y) - sy, width: abs(a.x - b.x) + 2 * sx, height: abs(a.y - b.y) + 2 * sy)
    }

    var path: NSBezierPath {
        let n = 96, path = NSBezierPath()
        func point(_ i: Int, _ side: CGFloat) -> CGPoint {
            // Closer together at both ends, where it curves most.
            let u = start + (end - start) * (1 - cos(.pi * CGFloat(i) / CGFloat(n))) / 2, w = thickness(u) * side
            return CGPoint(x: tail.x + way.x * u - way.y * w, y: tail.y + way.y * u + way.x * w)
        }
        path.move(to: point(0, 1))
        for i in 1...n { path.line(to: point(i, 1)) }
        for i in stride(from: n, through: 0, by: -1) { path.line(to: point(i, -1)) }
        path.close()
        return path
    }

    /// How much of a symbol in the middle of this button has the drop behind it.
    func cover(_ r: NSRect) -> CGFloat {
        let u = (r.midX - tail.x) * way.x + (r.midY - tail.y) * way.y
        let parts: [CGFloat] = [-0.4, -0.2, 0, 0.2, 0.4].map { part in
            let at = u + part * full
            return at < start || at > end ? 0 : min(1, thickness(at) / (full * 0.6))
        }
        return parts.reduce(0, +) / CGFloat(parts.count)
    }
}

/// The coloured highlight behind the tool in use. There is one, and it travels from tool to tool.
final class Highlight: NSView {
    var radius: CGFloat = 0 { didSet { if radius != oldValue { needsDisplay = true } } }
    var drop: Drop? { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        State.shared.color.setFill()
        if let drop {
            NSGraphicsContext.current?.cgContext.translateBy(x: -frame.minX, y: -frame.minY)
            drop.path.fill()
            return
        }
        let r = min(radius, min(bounds.width, bounds.height) / 2)
        NSBezierPath(roundedRect: bounds, xRadius: r, yRadius: r).fill()
    }
}

final class ToolbarView: NSView {
    /// How much of a tool's button the highlight is behind, which decides the colour of its symbol.
    private final class Cover { var amount: CGFloat = 0 }
    private var covers: [ObjectIdentifier: Cover] = [:]
    private let highlight = Highlight(frame: .zero)
    private var shownTool = State.shared.tool
    private var slider: Timer?
    private var slideFrom = NSRect.zero, slideTo = NSRect.zero
    private var morphing = false
    /// Set by the panel to fit the screen.
    static var scale: CGFloat = 1.35
    /// Length of the longer row, unscaled: used to pick the scale.
    static let length: CGFloat = 9 * 27 + 3 * 30 + 6 * 34 + 3 * 9 + 20

    private let pad: CGFloat = 10, gap: CGFloat = 4
    private var spans: [ObjectIdentifier: CGFloat] = [:]  // unscaled size of each button along its row
    private var badge: Chip!
    private var smallRow: [NSView] = [], swatchRow: [NSView] = []
    private var toolOptions: [Tool: [NSView]] = [:]
    /// What is opened out beside the tools.
    enum Drawer { case none, colours, options }
    private(set) var drawer: Drawer = .none
    /// The small toolbar: a few tools and one colour button. The full one has everything.
    var small = UserDefaults.standard.object(forKey: "toolbarSmall") as? Bool ?? true {
        didSet { if State.persist { UserDefaults.standard.set(small, forKey: "toolbarSmall") } }
    }
    var edge: Dock = .bottom
    private(set) var form: Form = .row
    var onExpand: (() -> Void)?
    private var toolRow: [NSView] = [], optionRow: [NSView] = [], stickerRow: [NSView] = []
    private var showsStickers = false
    /// Called when the layout changes, to run the morph. Without it the new layout is taken at once.
    var onLayout: (() -> Void)?
    private(set) var goal = NSSize.zero
    private var goals: [ObjectIdentifier: NSRect] = [:]  // where each button that will show belongs
    /// One button's journey. Middles are fractions of the toolbar, so buttons stay inside while it changes size.
    private struct Step {
        let view: NSView
        let from: NSPoint, to: NSPoint, size: NSSize, target: NSRect
        let alpha: CGFloat, end: CGFloat, delay: CGFloat
        let pops: Bool, zoom: CGFloat  // opens out of the tool it belongs to, and how big it is to begin with
    }
    /// While the toolbar stays on its edge, middles are measured from this point of it instead, so that opening
    /// something moves nothing that was already there.
    private var pin: NSPoint?
    private var steps: [Step] = []
    private var laid: Dock = .bottom  // the edge the last morph went to
    private var twins: [ObjectIdentifier: String] = [:]  // the same button in the small and full toolbars
    private var presetChips: [NSView] = []

    private static let tools: [(Tool, String, String)] = [
        (.cursor, "cursorarrow", "Use the Mac"),
        (.pen, "pencil.tip", "Pen"),
        (.marker, "highlighter", "Highlighter"),
        (.eraser, "eraser", "Eraser"),
        (.line, "line.diagonal", "Line"),
        (.arrow, "arrow.up.right", "Arrow"),
        (.rect, "rectangle", "Box"),
        (.oval, "circle", "Oval"),
        (.text, "textformat", "Text"),
        (.sticker, "", "Sticker"),
        (.number, "1.circle", "Number"),
        (.spotlight, "flashlight.on.fill", "Spotlight"),
        (.laser, "laser.burst", "Laser"),
        (.move, "arrow.up.and.down.and.arrow.left.and.right", "Move"),
    ]

    override init(frame: NSRect) {
        super.init(frame: frame)
        build()
        finger = Finger(on: self) { [weak self] phase, p in self?.touch(phase, p) ?? false }
        NotificationCenter.default.addObserver(self, selector: #selector(stateChanged), name: .stateChanged, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(strokeEnded), name: .strokeEnded, object: nil)
        arrange()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { _ = (window as? ToolbarPanel)?.track(event) }

    private var finger: Finger?
    private weak var touched: Chip?

    /// A finger does what the mouse does: a tap is a click, and moving drags the whole toolbar.
    func touch(_ phase: Finger.Phase, _ p: NSPoint) -> Bool {
        let panel = window as? ToolbarPanel
        let screen = window?.convertPoint(toScreen: convert(p, to: nil)) ?? p
        switch phase {
        case .down:
            touched = subviews.compactMap { $0 as? Chip }.first { !$0.isHidden && $0.alphaValue > 0.5 && $0.frame.contains(p) }
            touched?.press(true)
            panel?.grab(screen)
        case .move:
            panel?.pull(screen)
        case .up, .cancel:
            let dragged = panel?.letGo() ?? false, chip = touched
            touched = nil
            chip?.press(false)
            if phase == .up, !dragged { DispatchQueue.main.async { chip?.tap() } }
        }
        return true
    }

    private func separator() -> NSView { Separator(frame: NSRect(x: 0, y: 0, width: 9, height: 34)) }

    private func build() {
        let s = State.shared
        func glyph(_ tool: Tool, _ name: String, _ ink: NSColor, _ r: NSRect) {
            if tool == .sticker {
                let str = NSAttributedString(string: s.sticker, attributes: [.font: NSFont.systemFont(ofSize: 17)])
                let size = str.size()
                str.draw(at: NSPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2))
            } else if tool == .laser {
                Ink.laserPen(ink, in: r)
            } else {
                Ink.symbol(name, 15, ink, in: r)
            }
        }
        func ink(_ cover: Cover) -> NSColor {
            let plain = NSColor.labelColor.withAlphaComponent(0.8)
            return plain.blended(withFraction: cover.amount, of: Gfx.ink(on: s.color)) ?? plain
        }
        let breaks: Set<Tool> = [.pen, .line, .text, .spotlight]
        func toolChip(_ tool: Tool, _ name: String, _ tip: String, _ action: @escaping () -> Void) -> Chip {
            let cover = Cover()
            let chip = Chip(width: 34, tip: tip, paint: { r, hover in
                if hover, s.tool != tool { Ink.pill(r, Ink.hover) }
                glyph(tool, name, ink(cover), r)
            }, action: action)
            covers[ObjectIdentifier(chip)] = cover
            return chip
        }
        for (tool, name, tip) in ToolbarView.tools {
            if breaks.contains(tool) { toolRow.append(separator()) }
            let pick = { [weak self] in
                // A second tap opens the tool's options.
                let again = s.tool == tool && self?.drawer != .options && self?.toolOptions[tool] != nil
                s.tool = tool
                self?.show(again ? .options : .none)
            }
            toolRow.append(toolChip(tool, name, tip, pick))
            twins[ObjectIdentifier(toolRow.last!)] = tool.rawValue
            if [.cursor, .pen, .marker, .eraser, .laser].contains(tool) {
                if tool == .pen { smallRow.append(separator()) }
                smallRow.append(toolChip(tool, name, tip, pick))
                twins[ObjectIdentifier(smallRow.last!)] = tool.rawValue
            }
        }
        let badgeCover = Cover()
        badge = Chip(width: 34, tip: "", paint: { r, hover in
            guard let (tool, name, _) = ToolbarView.tools.first(where: { $0.0 == s.tool }) else { return }
            glyph(tool, name, ink(badgeCover), r)
        }, action: { [weak self] in self?.onExpand?() })
        covers[ObjectIdentifier(badge)] = badgeCover
        highlight.isHidden = true
        addSubview(highlight)

        func colorChip(_ i: Int, width: CGFloat, _ action: @escaping () -> Void) -> Chip {
            let color = State.colors[i]
            return Chip(width: width, tip: "", paint: { r, hover in
                let on = s.colorIndex == i
                let d: CGFloat = on ? 15 : (hover ? 20 : 18)
                let dot = NSRect(x: r.midX - d / 2, y: r.midY - d / 2, width: d, height: d)
                color.setFill()
                NSBezierPath(ovalIn: dot).fill()
                if i >= State.colors.count - 2 {
                    NSColor.labelColor.withAlphaComponent(0.3).setStroke()
                    NSBezierPath(ovalIn: dot.insetBy(dx: 0.5, dy: 0.5)).stroke()
                }
                if on {
                    let ring = NSBezierPath(ovalIn: NSRect(x: r.midX - 11.5, y: r.midY - 11.5, width: 23, height: 23))
                    ring.lineWidth = 2.5
                    (i == State.colors.count - 1 ? NSColor.labelColor.withAlphaComponent(0.4) : color).setStroke()
                    ring.stroke()
                }
            }, action: action)
        }
        for i in State.colors.indices {
            optionRow.append(colorChip(i, width: 27) { s.colorIndex = i })
            swatchRow.append(colorChip(i, width: 34) { [weak self] in
                s.setPreset(i)
                self?.show(.none)
            })
        }
        optionRow.append(separator())
        func input(_ name: String, _ tip: String, on: @escaping () -> Bool, _ action: @escaping () -> Void) -> Chip {
            Chip(width: 30, tip: tip, paint: { r, hover in
                if on() { Ink.pill(r, NSColor.labelColor.withAlphaComponent(0.16)) } else if hover { Ink.pill(r, Ink.hover) }
                Ink.symbol(name, 13, NSColor.labelColor.withAlphaComponent(on() ? 1 : 0.7), in: r)
            }, action: action)
        }
        // The Pencil always draws. On its own it is the choice; fingers and the pointer can each join it.
        optionRow.append(input("applepencil.and.scribble", "Only Apple Pencil Draws", on: { !s.touchDraws && !s.pointerDraws }) {
            s.touchDraws = false
            s.pointerDraws = false
        })
        optionRow.append(input("hand.draw", "Draw with Touch", on: { s.touchDraws }) { s.touchDraws.toggle() })
        optionRow.append(input("computermouse", "Draw with Pointer", on: { s.pointerDraws }) { s.pointerDraws.toggle() })
        optionRow.append(separator())

        func plain(_ name: String, _ tip: String, on: @escaping () -> Bool = { false }, _ action: @escaping () -> Void) -> Chip {
            Chip(width: 34, tip: tip, paint: { r, hover in
                if on() { Ink.pill(r, NSColor.labelColor.withAlphaComponent(0.16)) } else if hover { Ink.pill(r, Ink.hover) }
                Ink.symbol(name, 14, NSColor.labelColor.withAlphaComponent(on() ? 1 : 0.8), in: r)
            }, action: action)
        }
        optionRow.append(plain("hourglass", "Fading Ink", on: { s.fade }) { s.fade.toggle() })
        optionRow.append(Chip(width: 34, tip: "Board", paint: { r, hover in
            if hover { Ink.pill(r, Ink.hover) }
            let box = NSBezierPath(roundedRect: NSRect(x: r.midX - 9, y: r.midY - 6.5, width: 18, height: 13),
                                   xRadius: 3.5, yRadius: 3.5)
            box.lineWidth = 1.4
            switch s.board {
            case .none:
                box.setLineDash([3, 2.4], count: 2, phase: 0)
            case .white:
                NSColor.white.setFill()
                box.fill()
            case .dark:
                hex(0x22342E).setFill()
                box.fill()
            }
            NSColor.labelColor.withAlphaComponent(0.75).setStroke()
            box.stroke()
        }, action: { s.board = Board(rawValue: (s.board.rawValue + 1) % 3)! }))
        optionRow.append(separator())
        optionRow.append(plain("arrow.uturn.backward", "Undo") { Canvas.active?.undo() })
        optionRow.append(plain("arrow.uturn.forward", "Redo") { Canvas.active?.redo() })
        optionRow.append(plain("trash", "Clear") { App.shared.clearAll() })
        optionRow.append(plain("camera", "Save Picture") { App.shared.screenshot() })

        smallRow.append(separator())
        for i in 0..<3 {
            presetChips.append(Chip(width: 31, tip: "Colour", paint: { r, hover in
                let color = State.colors[s.presets[i]], on = s.preset == i && s.presetInUse
                let d: CGFloat = on ? 15 : (hover ? 20 : 18)
                let dot = NSBezierPath(ovalIn: NSRect(x: r.midX - d / 2, y: r.midY - d / 2, width: d, height: d))
                color.setFill()
                dot.fill()
                let pale = s.presets[i] >= State.colors.count - 2
                if pale {
                    NSColor.labelColor.withAlphaComponent(0.3).setStroke()
                    dot.stroke()
                }
                if on {
                    let ring = NSBezierPath(ovalIn: NSRect(x: r.midX - 11.5, y: r.midY - 11.5, width: 23, height: 23))
                    ring.lineWidth = 2.5
                    (pale ? NSColor.labelColor.withAlphaComponent(0.4) : color).setStroke()
                    ring.stroke()
                }
            }, action: { [weak self] in
                // A second tap opens the colours, to change this one.
                let again = s.preset == i && s.presetInUse && self?.drawer != .colours
                s.usePreset(i)
                self?.show(again ? .colours : .none)
            }))
        }
        smallRow += presetChips
        smallRow.append(separator())
        smallRow.append(plain("arrow.up.left.and.arrow.down.right", "Full Toolbar") { [weak self] in self?.resize(small: false) })
        twins[ObjectIdentifier(smallRow.last!)] = "size"
        toolRow.append(separator())
        toolRow.append(plain("arrow.down.right.and.arrow.up.left", "Small Toolbar") { [weak self] in self?.resize(small: true) })
        twins[ObjectIdentifier(toolRow.last!)] = "size"

        func option(_ tip: String, width: CGFloat = 34, on: @escaping () -> Bool, _ draw: @escaping (NSRect, NSColor) -> Void,
                    _ action: @escaping () -> Void) -> Chip {
            Chip(width: width, tip: tip, paint: { r, hover in
                if on() { Ink.pill(r, NSColor.labelColor.withAlphaComponent(0.16)) } else if hover { Ink.pill(r, Ink.hover) }
                draw(r, NSColor.labelColor.withAlphaComponent(on() ? 0.95 : 0.7))
            }, action: action)
        }
        func sizes(_ tool: Tool, _ range: ClosedRange<Int> = 0...4, bar: Bool = false) -> [NSView] {
            range.map { i in
                let d: CGFloat = [3, 5, 8.5, 13, 18][i]
                return option("Size", on: { s.size(tool) == i }, { r, ink in
                    ink.setFill()
                    let w = bar ? 18 : d, corner = bar ? min(d / 2, 3) : d / 2
                    NSBezierPath(roundedRect: NSRect(x: r.midX - w / 2, y: r.midY - d / 2, width: w, height: d), xRadius: corner, yRadius: corner).fill()
                }) { s.setSize(tool, i) }
            }
        }
        func choose<K: Equatable>(_ all: [(K, String)], _ path: ReferenceWritableKeyPath<State, K>,
                                  _ draw: @escaping (K, NSColor, NSRect) -> Void) -> [NSView] {
            all.map { kind, tip in
                option(tip, on: { s[keyPath: path] == kind }, { draw(kind, $1, $0) }) { s[keyPath: path] = kind }
            }
        }
        func dashes() -> [NSView] { choose([(Dash.solid, "Solid"), (.dashed, "Dashed"), (.dotted, "Dotted")], \.dash, Ink.dash) }

        toolOptions[.pen] = choose([(PenKind.constant, "Constant"), (.pressure, "Pressure"), (.brush, "Brush")], \.penKind) { Ink.pen($0, $1, in: $2) }
            + [separator()] + sizes(.pen)
        toolOptions[.marker] = choose([(MarkerKind.round, "Round"), (.chisel, "Chisel"), (.straight, "Straight")], \.markerKind) { Ink.marker($0, $1, in: $2) }
            + [separator()] + sizes(.marker, bar: true)
        toolOptions[.eraser] = choose([(EraserKind.whole, "Whole Drawing"), (.rub, "Rub Out")], \.eraserKind, Ink.erase)
            + [separator()] + sizes(.eraser)
        toolOptions[.laser] = choose([(LaserKind.trail, "Trail"), (.dot, "Dot")], \.laserKind, Ink.laser)
            + [separator()] + choose([(0, "Short Trail"), (1, "Medium Trail"), (2, "Long Trail")], \.laserFade, Ink.fade)
            + [separator()] + sizes(.laser, 1...3)
        toolOptions[.line] = dashes() + [separator()] + sizes(.line)
        toolOptions[.arrow] = choose([(false, "One End"), (true, "Both Ends")], \.twoHeads) { both, ink, r in
            Ink.arrow(both: both, ink, r)
        } + [separator()] + dashes() + [separator()] + sizes(.arrow)
        for tool in [Tool.rect, .oval] {
            toolOptions[tool] = choose([(Fill.none, "Outline"), (.tint, "Tinted"), (.solid, "Filled")], \.fill) { Ink.fill($0, oval: tool == .oval, $1, $2) }
                + [separator()] + dashes() + [separator()] + sizes(tool)
        }
        toolOptions[.text] = choose([(Face.rounded, "Rounded"), (.serif, "Serif"), (.mono, "Typewriter")], \.face) { face, ink, r in
            Ink.text("Aa", Gfx.font(15, .semibold, face), ink, in: r)
        } + [separator()] + choose([(false, "Plain"), (true, "Coloured Box")], \.boxed, Ink.box) + [separator()] + sizes(.text)
        toolOptions[.number] = choose([(false, "Numbers"), (true, "Letters")], \.letters) { letters, ink, r in
            Ink.text(letters ? "ABC" : "123", Gfx.font(12.5, .bold), ink, in: r)
        } + [separator()] + sizes(.number)
        toolOptions[.spotlight] = choose([(false, "Box"), (true, "Oval")], \.spotOval) { Ink.fill(.none, oval: $0, $1, $2) }
            + [separator()] + choose([(0, "Light"), (1, "Medium"), (2, "Dark")], \.dim, Ink.dim)

        for emoji in State.stickers {
            stickerRow.append(Chip(width: 34, tip: "", paint: { r, hover in
                if s.sticker == emoji { Ink.pill(r, NSColor.labelColor.withAlphaComponent(0.14)) }
                else if hover { Ink.pill(r, Ink.hover) }
                let str = NSAttributedString(string: emoji, attributes: [.font: NSFont.systemFont(ofSize: 19)])
                let size = str.size()
                str.draw(at: NSPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2))
            }, action: { s.sticker = emoji }))
        }
        stickerRow.append(separator())
        stickerRow += sizes(.sticker, 1...3)
        for v in toolRow + optionRow + stickerRow + smallRow + swatchRow + toolOptions.values.joined() + [badge as NSView] {
            spans[ObjectIdentifier(v)] = v.frame.width
            addSubview(v)
        }
    }

    @objc private func stateChanged() {
        let changed = State.shared.tool != shownTool
        shownTool = State.shared.tool
        if changed, drawer == .options {
            drawer = .none
            arrange()
            return
        }
        if (shownTool == .sticker && !small) != showsStickers || (changed && morphing) { arrange() } else if changed { slide() }
        for v in subviews { v.needsDisplay = true }
    }

    private func resize(small: Bool) {
        self.small = small
        drawer = .none
        arrange()
    }

    func show(_ d: Drawer) {
        guard d != drawer else { return }
        drawer = d
        arrange()
    }

    /// Drawing puts the options away.
    @objc private func strokeEnded() { show(.none) }

    /// Lays the buttons out for the edge the toolbar is on. Stickers and colours open on the side facing the screen.
    func arrange() {
        showsStickers = State.shared.tool == .sticker && !small
        form = edge.form
        let k = ToolbarView.scale
        let main = small ? [smallRow] : [toolRow, optionRow]
        let extra: [NSView]
        switch drawer {
        case .colours: extra = small ? swatchRow : []
        case .options: extra = toolOptions[State.shared.tool] ?? []
        case .none: extra = showsStickers ? stickerRow : []
        }
        goals = [:]
        for v in subviews { v.needsDisplay = true }
        defer {
            goals[ObjectIdentifier(highlight)] = highlightGoal()
            if let onLayout { onLayout() } else {
                begin()
                setFrameSize(goal)
                apply(1)
            }
        }
        if form == .circle {
            let d = (46 * k).rounded(), inner = (36 * k).rounded()
            goals[ObjectIdentifier(badge)] = NSRect(x: (d - inner) / 2, y: (d - inner) / 2, width: inner, height: inner)
            goal = NSSize(width: d, height: d)
            return
        }
        // Lines run top to bottom in a row toolbar, left to right in a column one.
        // Both sides read from the top down. The right one is the left in a mirror, so things open towards the middle.
        let inner = extra.isEmpty ? [] : [extra]
        let lines: [[NSView]]
        switch edge {
        case .top: lines = main + inner
        case .left: lines = main.reversed() + inner
        default: lines = inner + main
        }
        func span(_ v: NSView) -> CGFloat { ((spans[ObjectIdentifier(v)] ?? 34) * k).rounded() }
        func total(_ line: [NSView]) -> CGFloat { line.reduce(0) { $0 + span($1) } }
        let p = (pad * k).rounded(), g = (gap * k).rounded(), thick = (34 * k).rounded()
        let long = (lines.map(total).max() ?? 0) + p * 2
        let deep = CGFloat(lines.count) * thick + CGFloat(lines.count - 1) * g + p * 2
        for (n, line) in lines.enumerated() {
            var along = ((long - total(line)) / 2).rounded()
            let across = p + CGFloat(n) * (thick + g)
            for v in line {
                let w = span(v)
                goals[ObjectIdentifier(v)] = form == .row ? NSRect(x: along, y: deep - across - thick, width: w, height: thick)
                    : NSRect(x: across, y: long - along - w, width: thick, height: w)
                along += w
            }
        }
        goal = form == .row ? NSSize(width: long, height: deep) : NSSize(width: deep, height: long)
    }

    // MARK: Highlight

    /// The button for the tool in use, in the layout that is showing.
    private func toolButton() -> NSView? {
        if form == .circle { return State.shared.tool == .cursor ? nil : badge }
        let name = State.shared.tool.rawValue
        return (small ? smallRow : toolRow).first { twins[ObjectIdentifier($0)] == name }
    }

    private func behind(_ v: NSView, _ f: NSRect) -> NSRect {
        let inset = (v === badge ? 1 : 2) * ToolbarView.scale
        return f.insetBy(dx: inset, dy: inset)
    }

    private func highlightGoal() -> NSRect? {
        toolButton().flatMap { v in goals[ObjectIdentifier(v)].map { behind(v, $0) } }
    }

    private var highlightRadius: CGFloat { form == .circle ? 18 * ToolbarView.scale : 11 * ToolbarView.scale }

    /// Sends the highlight to the tool just picked.
    private func slide() {
        slider?.invalidate()
        slider = nil
        let goal = highlightGoal()
        goals[ObjectIdentifier(highlight)] = goal
        if form == .circle {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.12
            badge.layer?.add(fade, forKey: "tool")
        }
        guard let goal else {
            highlight.isHidden = true
            return updateCovers()
        }
        settleHighlight()
        slideFrom = highlight.isHidden ? goal : highlight.frame
        slideTo = goal
        highlight.isHidden = false
        highlight.alphaValue = 1
        highlight.radius = highlightRadius
        guard window?.isVisible == true, slideFrom != goal, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            return slid(1)
        }
        let start = CACurrentMediaTime()
        let t = Timer(timeInterval: 1 / 120, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            let x = (CACurrentMediaTime() - start) / 0.42
            self.slid(CGFloat(min(1, x)))
            if x >= 1 {
                timer.invalidate()
                self.slider = nil
            }
        }
        RunLoop.main.add(t, forMode: .common)
        slider = t
    }

    /// Puts the highlight x of the way across. The bead leaves first and the tail catches up.
    /// Both pick up speed quickly and spend most of the time slowing down.
    func slid(_ x: CGFloat) {
        func ease(_ k: CGFloat) -> CGFloat {
            func spring(_ x: CGFloat) -> CGFloat { 1 - (1 + k * x) * exp(-k * x) }
            return spring(x) / spring(1)
        }
        if x >= 1 {
            highlight.drop = nil
            highlight.frame = slideTo
        } else {
            let drop = Drop(from: slideFrom, to: slideTo, corner: highlightRadius, front: ease(13), back: ease(8))
            highlight.frame = drop.bounds.insetBy(dx: -1, dy: -1)
            highlight.drop = drop
        }
        updateCovers()
    }

    /// Turns a drop still on its way into a plain highlight where its bead is.
    private func settleHighlight() {
        guard let drop = highlight.drop else { return }
        highlight.drop = nil
        highlight.frame = NSRect(x: drop.head.x - drop.full, y: drop.head.y - drop.full, width: drop.full * 2, height: drop.full * 2)
    }

    private func updateCovers() {
        for v in subviews {
            guard let cover = covers[ObjectIdentifier(v)], !v.isHidden else { continue }
            let own = behind(v, v.frame), over = highlight.isHidden ? .zero : own.intersection(highlight.frame)
            let amount = highlight.drop?.cover(own) ?? over.width * over.height / max(own.width * own.height, 1)
            guard abs(amount - cover.amount) > 0.01 else { continue }
            cover.amount = min(1, amount)
            v.needsDisplay = true
        }
    }

    // MARK: Morph

    /// Works out each button's journey from where it is now to the layout just made.
    /// Buttons that come or go do so from the button they belong to, or from their own place in the changing shape.
    func begin() {
        slider?.invalidate()
        slider = nil
        settleHighlight()
        morphing = true
        let size = bounds.size
        var now: [ObjectIdentifier: NSRect] = [:]
        for v in subviews where !v.isHidden { now[ObjectIdentifier(v)] = v.frame }

        func partner(_ v: NSView, in frames: [ObjectIdentifier: NSRect]) -> NSRect? {
            func named(_ name: String) -> NSRect? {
                twins.first { $0.value == name && frames[$0.key] != nil }.flatMap { frames[$0.key] }
            }
            if let name = twins[ObjectIdentifier(v)] {
                return named(name) ?? (name == State.shared.tool.rawValue ? frames[ObjectIdentifier(badge)] : nil)
            }
            if v === badge { return named(State.shared.tool.rawValue) }
            if swatchRow.contains(where: { $0 === v }) { return frames[ObjectIdentifier(presetChips[State.shared.preset])] }
            if let tool = toolOptions.first(where: { row in row.value.contains(where: { $0 === v }) })?.key { return named(tool.rawValue) }
            if stickerRow.contains(where: { $0 === v }) { return named(Tool.sticker.rawValue) }
            return nil
        }
        let way = NSPoint(x: edge.spot.x - laid.spot.x, y: edge.spot.y - laid.spot.y)
        laid = edge
        let still = way == .zero
        pin = still ? NSPoint(x: (edge.spot.x + 1) / 2, y: (edge.spot.y + 1) / 2) : nil
        func middle(_ f: NSRect, _ size: NSSize) -> NSPoint {
            if let pin { return NSPoint(x: f.midX - pin.x * size.width, y: f.midY - pin.y * size.height) }
            return NSPoint(x: f.midX / max(size.width, 1), y: f.midY / max(size.height, 1))
        }

        // Buttons nearest the place it is heading for set off first.
        func lead(_ c: NSPoint) -> CGFloat { (c.x - 0.5) * size.width * way.x + (c.y - 0.5) * size.height * way.y }
        let most = max(abs(way.x) * size.width / 2 + abs(way.y) * size.height / 2, 1)

        // What opens beside the tools comes out from halfway back to its button, the nearest first.
        let extras = Set((swatchRow + stickerRow + toolOptions.values.joined()).map { ObjectIdentifier($0) })
        func halfway(_ f: NSPoint, _ b: NSPoint?) -> NSPoint { b.map { NSPoint(x: (f.x + $0.x) / 2, y: (f.y + $0.y) / 2) } ?? f }

        steps = subviews.compactMap { v in
            let id = ObjectIdentifier(v)
            let was = now[id], will = goals[id]
            guard was != nil || will != nil else { return nil }
            let zoom = (v as? Chip)?.zoom ?? 1
            if still, form != .circle, extras.contains(id) {
                let place = middle(was ?? will!, was == nil ? goal : size)
                let button = partner(v, in: was == nil ? goals : now).map { middle($0, was == nil ? goal : size) }
                let away = button.map { hypot($0.x - place.x, $0.y - place.y) } ?? 0
                return Step(view: v, from: was == nil ? halfway(place, button) : place, to: will.map { middle($0, goal) } ?? halfway(place, button),
                            size: (was ?? will!).size, target: will ?? NSRect(origin: .zero, size: was!.size),
                            alpha: was == nil ? 0 : v.alphaValue, end: will == nil ? 0 : 1,
                            delay: was == nil ? min(1, away / (max(goal.width, goal.height) * 0.6)) : 0, pops: true, zoom: was == nil ? 0.4 : zoom)
            }
            let start = was.map { middle($0, size) } ?? partner(v, in: now).map { middle($0, size) } ?? middle(will!, goal)
            let end = will.map { middle($0, goal) } ?? partner(v, in: goals).map { middle($0, goal) } ?? start
            return Step(view: v, from: start, to: end, size: (was ?? will!).size,
                        target: will ?? NSRect(origin: .zero, size: was!.size),
                        alpha: was == nil ? 0 : v.alphaValue, end: will == nil ? 0 : 1,
                        delay: still ? 0 : min(1, max(0, (1 - lead(start) / most) / 2)), pops: false, zoom: zoom)
        }
    }

    /// A spring with no bounce, scaled to land exactly: quick off the mark, then slower and slower.
    static func cushion(_ x: CGFloat, _ k: CGFloat) -> CGFloat {
        func spring(_ x: CGFloat) -> CGFloat { 1 - (1 + k * x) * exp(-k * x) }
        return spring(min(1, max(0, x))) / spring(1)
    }

    /// Opening or closing something without leaving the edge.
    var stays: Bool { pin != nil }

    /// Puts every button t of the way along: 0 is where it began, 1 is the new layout.
    /// clock is the time gone, from 0 to 1, for what opens out at its own pace.
    func apply(_ t: CGFloat, clock: CGFloat? = nil) {
        let stagger: CGFloat = 0.35
        for s in steps {
            var own = pin == nil ? min(1, max(0, t * (1 + stagger) - s.delay * stagger)) : t
            var fade: CGFloat?
            if s.pops {
                let x = clock ?? t, late = s.delay * 0.08, mine = min(1, max(0, (x - late) / (1 - late)))
                own = ToolbarView.cushion(mine, s.end == 1 ? 9 : 14)
                fade = ToolbarView.cushion(mine / (s.end == 1 ? 0.5 : 0.4), 6)
            }
            if let chip = s.view as? Chip { chip.zoom = t == 1 ? 1 : s.zoom + ((s.pops && s.end == 0 ? 0.4 : 1) - s.zoom) * own }
            func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * own }
            let w = mix(s.size.width, s.target.width), h = mix(s.size.height, s.target.height)
            var c = NSPoint(x: mix(s.from.x, s.to.x), y: mix(s.from.y, s.to.y))
            c = pin.map { NSPoint(x: $0.x * bounds.width + c.x, y: $0.y * bounds.height + c.y) } ?? NSPoint(x: c.x * bounds.width, y: c.y * bounds.height)
            var f = NSRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h)
            if t == 1, s.end == 1 { f = s.target }
            if s.view.frame != f { s.view.frame = f }
            // Going is quick, coming waits a little, so the two don't pile up.
            let u = fade ?? (s.end == 1 ? min(1, max(0, (t - 0.2) / 0.6)) : min(1, t / 0.45))
            s.view.alphaValue = s.alpha + (s.end - s.alpha) * u
            s.view.isHidden = s.end == 0 && u >= 1
            if s.view === highlight { highlight.radius += (highlightRadius - highlight.radius) * t }
        }
        updateCovers()
        if t == 1 { morphing = false }
    }
}

/// Where the toolbar sits.
enum Dock: String {
    case top, bottom, left, right, topLeft, topRight, bottomLeft, bottomRight

    var form: Form {
        switch self {
        case .top, .bottom: return .row
        case .left, .right: return .column
        default: return .circle
        }
    }

    /// The place a toolbar let go of at this point belongs: a corner if it is close to one, or else the nearest edge.
    static func nearest(_ p: NSPoint, in v: NSRect) -> Dock {
        let left = p.x < v.midX, low = p.y < v.midY
        let dx = max(0, left ? p.x - v.minX : v.maxX - p.x), dy = max(0, low ? p.y - v.minY : v.maxY - p.y)
        let near = min(v.width, v.height) * 0.24
        if dx < near, dy < near { return low ? (left ? .bottomLeft : .bottomRight) : (left ? .topLeft : .topRight) }
        return dx / v.width < dy / v.height ? (left ? .left : .right) : (low ? .bottom : .top)
    }

    /// Where a toolbar let go of here at this speed (points a second) would land: the corner or side it runs into.
    /// nil if it was put down, not thrown.
    static func thrown(_ p: NSPoint, _ speed: NSPoint, in v: NSRect) -> Dock? {
        guard hypot(speed.x, speed.y) > 1600 else { return nil }
        let start = NSPoint(x: min(max(p.x, v.minX), v.maxX), y: min(max(p.y, v.minY), v.maxY))
        var s = speed
        // Close to an edge and dipping a little into it: it slides along that edge instead.
        let near = min(v.width, v.height) * 0.24
        if abs(s.x) > abs(s.y) {
            if (s.y > 0 ? v.maxY - start.y : start.y - v.minY) < near { s.y = 0 }
        } else if (s.x > 0 ? v.maxX - start.x : start.x - v.minX) < near { s.x = 0 }
        let tx = abs(s.x) < 1 ? .infinity : ((s.x > 0 ? v.maxX : v.minX) - start.x) / s.x
        let ty = abs(s.y) < 1 ? .infinity : ((s.y > 0 ? v.maxY : v.minY) - start.y) / s.y
        let t = min(tx, ty), end = NSPoint(x: start.x + s.x * t, y: start.y + s.y * t)
        return nearest(end, in: v)
    }

    /// Where it is on the screen, from -1 to 1 each way.
    var spot: NSPoint {
        switch self {
        case .top: return NSPoint(x: 0, y: 1)
        case .bottom: return NSPoint(x: 0, y: -1)
        case .left: return NSPoint(x: -1, y: 0)
        case .right: return NSPoint(x: 1, y: 0)
        case .topLeft: return NSPoint(x: -1, y: 1)
        case .topRight: return NSPoint(x: 1, y: 1)
        case .bottomLeft: return NSPoint(x: -1, y: -1)
        case .bottomRight: return NSPoint(x: 1, y: -1)
        }
    }

    /// The place on this edge's toolbar with the same button as a place on another's. Both run from 0 to 1.
    func matching(_ p: NSPoint, on other: Dock) -> NSPoint {
        guard form != .circle, other.form != .circle else { return NSPoint(x: 0.5, y: 0.5) }
        let row: NSPoint
        switch other {
        case .left: row = NSPoint(x: 1 - p.y, y: p.x)
        case .right: row = NSPoint(x: 1 - p.y, y: 1 - p.x)
        default: row = p
        }
        switch self {
        case .left: return NSPoint(x: row.y, y: 1 - row.x)
        case .right: return NSPoint(x: 1 - row.y, y: 1 - row.x)
        default: return row
        }
    }

    func origin(_ size: NSSize, in v: NSRect) -> NSPoint {
        let m: CGFloat = 10
        let x: CGFloat, y: CGFloat
        switch self {
        case .left, .topLeft, .bottomLeft: x = v.minX + m
        case .right, .topRight, .bottomRight: x = v.maxX - size.width - m
        default: x = v.midX - size.width / 2
        }
        switch self {
        case .top, .topLeft, .topRight: y = v.maxY - size.height - m
        case .bottom, .bottomLeft, .bottomRight: y = v.minY + m
        default: y = v.midY - size.height / 2
        }
        return NSPoint(x: x.rounded(), y: y.rounded())
    }
}

final class ToolbarPanel: NSPanel {
    let bar = ToolbarView(frame: .zero)
    private let glass = NSVisualEffectView()
    private var dock: Dock = .bottom
    private var lastEdge: Dock = .bottom  // where the circle opens out to
    private var home: NSScreen?

    /// The panel's shape at one moment. hold is the point of it that a drag keeps under the pointer, from 0 to 1 each way.
    private struct Shape {
        var size = NSSize.zero, radius: CGFloat = 0, hold = NSPoint(x: 0.5, y: 0.5), origin = NSPoint.zero
    }
    private var shape = Shape(), from = Shape(), to = Shape()
    private var resting: NSRect?  // the screen's space, if it was on its edge already: then that side never moves
    private var began: CFTimeInterval = 0
    private var ticker: Timer?
    private var pointer: NSPoint?  // while being dragged
    private var masks: [Int: NSImage] = [:]

    init() {
        super.init(contentRect: NSRect(origin: .zero, size: bar.frame.size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isFloatingPanel = true
        becomesKeyOnlyIfNeeded = true
        isReleasedWhenClosed = false
        animationBehavior = .none

        glass.material = .popover
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.frame = NSRect(origin: .zero, size: bar.frame.size)
        glass.autoresizingMask = [.width, .height]
        glass.addSubview(bar)
        contentView = glass

        let d = UserDefaults.standard
        dock = d.string(forKey: "toolbarDock").flatMap(Dock.init) ?? .bottom
        lastEdge = d.string(forKey: "toolbarEdge").flatMap(Dock.init) ?? .bottom
        bar.onExpand = { [weak self] in
            guard let self else { return }
            self.move(to: self.lastEdge)
        }
        bar.wantsLayer = true
        bar.layer?.masksToBounds = true
        bar.onLayout = { [weak self] in self?.morph(animated: true) }
        keepOnScreen()
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    private static func mask(radius r: CGFloat) -> NSImage {
        let d = r * 2 + 1
        let img = NSImage(size: NSSize(width: d, height: d), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: r, yRadius: r).fill()
            return true
        }
        img.capInsets = NSEdgeInsets(top: r, left: r, bottom: r, right: r)
        img.resizingMode = .stretch
        return img
    }

    /// Fits the toolbar to its screen and puts it back on its edge.
    func keepOnScreen() {
        if home == nil || !NSScreen.screens.contains(home!) { home = NSScreen.main ?? NSScreen.screens.first }
        fit()
        bar.edge = dock
        bar.arrange()
        finish()
    }

    private func fit() {
        guard let v = home?.visibleFrame else { return }
        ToolbarView.scale = min(1.7, 0.9 * (min(v.width, v.height) - 20) / ToolbarView.length)
    }

    private func move(to d: Dock) {
        dock = d
        if d.form != .circle { lastEdge = d }
        bar.edge = d
        bar.arrange()
        if State.persist {
            UserDefaults.standard.set(dock.rawValue, forKey: "toolbarDock")
            UserDefaults.standard.set(lastEdge.rawValue, forKey: "toolbarEdge")
        }
    }

    // MARK: Morph

    /// Starts from the shape on screen right now, so a new move can take over from one still going.
    private func morph(animated: Bool) {
        guard let v = home?.visibleFrame else { return }
        from = shape
        to.size = bar.goal
        to.radius = bar.form == .circle ? bar.goal.width / 2 : 22 * ToolbarView.scale
        to.origin = dock.origin(bar.goal, in: v)
        let rest = dock.origin(from.size, in: v)
        resting = abs(from.origin.x - rest.x) < 2 && abs(from.origin.y - rest.y) < 2 ? v : nil
        bar.begin()
        guard animated, isVisible, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return finish() }
        began = CACurrentMediaTime()
        guard ticker == nil else { return }
        let t = Timer(timeInterval: 1 / 120, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    private func tick() {
        let x = CGFloat((CACurrentMediaTime() - began) / (bar.stays ? 0.38 : 0.45))
        guard x < 1 else { return finish() }
        place(ToolbarView.cushion(x, bar.stays ? 12 : 8), clock: x)
    }

    private func finish() {
        ticker?.invalidate()
        ticker = nil
        place(1)
    }

    private func place(_ t: CGFloat, clock: CGFloat? = nil) {
        func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * t }
        shape.size = NSSize(width: mix(from.size.width, to.size.width).rounded(), height: mix(from.size.height, to.size.height).rounded())
        shape.radius = min(mix(from.radius, to.radius), min(shape.size.width, shape.size.height) / 2)
        shape.hold = NSPoint(x: mix(from.hold.x, to.hold.x), y: mix(from.hold.y, to.hold.y))
        if let p = pointer {
            shape.origin = NSPoint(x: p.x - shape.size.width * shape.hold.x, y: p.y - shape.size.height * shape.hold.y)
        } else if let resting {
            shape.origin = dock.origin(shape.size, in: resting)
        } else {
            shape.origin = NSPoint(x: mix(from.origin.x, to.origin.x), y: mix(from.origin.y, to.origin.y))
        }
        let r = max(1, Int(shape.radius))
        if masks[r] == nil { masks[r] = ToolbarPanel.mask(radius: CGFloat(r)) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if glass.maskImage !== masks[r] { glass.maskImage = masks[r] }
        bar.layer?.cornerRadius = CGFloat(r)
        setFrame(NSRect(origin: shape.origin, size: shape.size), display: false)
        bar.frame = NSRect(origin: .zero, size: shape.size)
        bar.apply(t, clock: clock)
        CATransaction.commit()
        displayIfNeeded()
        invalidateShadow()
    }

    // MARK: Dragging

    private var grip: (start: NSPoint, moved: Bool, target: Dock)?

    private var trail: [(at: TimeInterval, p: NSPoint)] = []  // the last tenth of a second, for the speed

    func grab(_ p: NSPoint) {
        grip = (p, false, dock)
        trail = []
    }

    private func speed(at now: TimeInterval) -> NSPoint {
        guard let a = trail.first(where: { now - $0.at < 0.1 }), let b = trail.last, b.at - a.at > 0.012 else { return .zero }
        return NSPoint(x: (b.p.x - a.p.x) / (b.at - a.at), y: (b.p.y - a.p.y) / (b.at - a.at))
    }

    /// Follows the pointer or finger, morphing into the shape it will have there.
    func pull(_ p: NSPoint, at time: TimeInterval = CACurrentMediaTime()) {
        guard var g = grip else { return }
        trail.append((time, p))
        trail.removeAll { time - $0.at > 0.2 }
        defer { grip = g }
        let far = hypot(p.x - g.start.x, p.y - g.start.y)
        if far > 8, !g.moved {
            g.moved = true
            finish()
            shape.hold = NSPoint(x: (g.start.x - frame.minX) / frame.width, y: (g.start.y - frame.minY) / frame.height)
            from.hold = shape.hold
            to.hold = shape.hold
        }
        guard g.moved else { return }
        pointer = p
        if let s = NSScreen.screens.first(where: { $0.frame.contains(p) }), s != home {
            home = s
            fit()
            bar.arrange()
        }
        if far > 50, let v = home?.visibleFrame { g.target = Dock.nearest(p, in: v) }
        if g.target != bar.edge {
            to.hold = g.target.matching(to.hold, on: bar.edge)  // keep hold of the same button
            bar.edge = g.target
            bar.arrange()
        }
        if ticker == nil { place(1) }
    }

    /// Sends the toolbar home, or where it was thrown. False if it never really moved, so the press was a click.
    func letGo(at time: TimeInterval = CACurrentMediaTime()) -> Bool {
        pointer = nil
        guard var g = grip else { return false }
        grip = nil
        if let p = trail.last?.p, let v = home?.visibleFrame, let d = Dock.thrown(p, speed(at: time), in: v) { g.target = d }
        if g.moved { move(to: g.target) }
        return g.moved
    }

    func track(_ down: NSEvent) -> Bool {
        func point(_ e: NSEvent) -> NSPoint {
            guard let c = e.cgEvent?.location, let top = NSScreen.screens.first?.frame.maxY else { return NSEvent.mouseLocation }
            return NSPoint(x: c.x, y: top - c.y)
        }
        grab(point(down))
        var time = down.timestamp
        while let e = NSApp.nextEvent(matching: [.leftMouseDragged, .leftMouseUp], until: .distantFuture,
                                      inMode: .eventTracking, dequeue: true) {
            time = e.timestamp
            pull(point(e), at: time)
            if e.type == .leftMouseUp { break }
        }
        return letGo(at: time)
    }
}
