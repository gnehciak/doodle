import AppKit

/// One round button in the toolbar. It draws itself and reads its state when asked.
final class Chip: NSView {
    private let paint: (NSRect, Bool) -> Void  // rect, hovering
    private let action: () -> Void
    private var hover = false
    private var down = false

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

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func draw(_ dirtyRect: NSRect) { paint(bounds, hover || down) }

    override func mouseEntered(with event: NSEvent) { hover = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hover = false; needsDisplay = true }
    override func mouseDown(with event: NSEvent) { down = true; needsDisplay = true }

    override func mouseUp(with event: NSEvent) {
        down = false
        needsDisplay = true
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        bounce()
        action()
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
        NSRect(x: 4, y: 9, width: 1, height: 16).fill()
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

    static var hover: NSColor { NSColor.labelColor.withAlphaComponent(0.09) }
}

final class ToolbarView: NSView {
    private let pad: CGFloat = 10, gap: CGFloat = 4
    private var toolRow: [NSView] = [], optionRow: [NSView] = [], stickerRow: [NSView] = []
    private var showsStickers = false
    var onResize: ((NSSize) -> Void)?

    private static let tools: [(Tool, String, String)] = [
        (.cursor, "cursorarrow", "Use the Mac   V"),
        (.pen, "pencil.tip", "Pen   P"),
        (.marker, "highlighter", "Highlighter   H"),
        (.eraser, "eraser", "Eraser   E"),
        (.line, "line.diagonal", "Line   L"),
        (.arrow, "arrow.up.right", "Arrow   A"),
        (.rect, "rectangle", "Box   R"),
        (.oval, "circle", "Oval   O"),
        (.text, "textformat", "Text   T"),
        (.sticker, "", "Sticker   S"),
        (.number, "1.circle", "Number   N"),
        (.spotlight, "flashlight.on.fill", "Spotlight   F"),
        (.laser, "laser.burst", "Laser   X"),
        (.move, "arrow.up.and.down.and.arrow.left.and.right", "Move   M"),
    ]

    override init(frame: NSRect) {
        super.init(frame: frame)
        build()
        NotificationCenter.default.addObserver(self, selector: #selector(stateChanged), name: .stateChanged, object: nil)
        arrange()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var mouseDownCanMoveWindow: Bool { true }

    private func separator() -> NSView { Separator(frame: NSRect(x: 0, y: 0, width: 9, height: 34)) }

    private func build() {
        let s = State.shared
        let breaks: Set<Tool> = [.pen, .line, .text, .spotlight]
        for (tool, name, tip) in ToolbarView.tools {
            if breaks.contains(tool) { toolRow.append(separator()) }
            toolRow.append(Chip(width: 34, tip: tip, paint: { r, hover in
                let on = s.tool == tool
                if on { Ink.pill(r, s.color) } else if hover { Ink.pill(r, Ink.hover) }
                let ink = on ? Gfx.ink(on: s.color) : NSColor.labelColor.withAlphaComponent(0.8)
                if tool == .sticker {
                    let str = NSAttributedString(string: s.sticker, attributes: [.font: NSFont.systemFont(ofSize: 17)])
                    let size = str.size()
                    str.draw(at: NSPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2))
                } else {
                    Ink.symbol(name, 15, ink, in: r)
                }
            }, action: { s.tool = tool }))
        }

        for (i, color) in State.colors.enumerated() {
            optionRow.append(Chip(width: 27, tip: "", paint: { r, hover in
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
            }, action: { s.colorIndex = i }))
        }
        optionRow.append(separator())
        for (i, d) in [5, 9, 14].enumerated() {
            optionRow.append(Chip(width: 30, tip: "", paint: { r, hover in
                let on = s.sizeIndex == i
                if on { Ink.pill(r.insetBy(dx: 0, dy: 2), NSColor.labelColor.withAlphaComponent(0.14)) }
                else if hover { Ink.pill(r.insetBy(dx: 0, dy: 2), Ink.hover) }
                NSColor.labelColor.withAlphaComponent(on ? 0.9 : 0.6).setFill()
                let d = CGFloat(d)
                NSBezierPath(ovalIn: NSRect(x: r.midX - d / 2, y: r.midY - d / 2, width: d, height: d)).fill()
            }, action: { s.sizeIndex = i }))
        }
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
        optionRow.append(plain("arrow.uturn.backward", "Undo   ⌘Z") { Canvas.active?.undo() })
        optionRow.append(plain("arrow.uturn.forward", "Redo   ⇧⌘Z") { Canvas.active?.redo() })
        optionRow.append(plain("trash", "Clear   ⌫") { App.shared.clearAll() })
        optionRow.append(plain("camera", "Save Picture") { App.shared.screenshot() })

        for emoji in State.stickers {
            stickerRow.append(Chip(width: 34, tip: "", paint: { r, hover in
                if s.sticker == emoji { Ink.pill(r, NSColor.labelColor.withAlphaComponent(0.14)) }
                else if hover { Ink.pill(r, Ink.hover) }
                let str = NSAttributedString(string: emoji, attributes: [.font: NSFont.systemFont(ofSize: 19)])
                let size = str.size()
                str.draw(at: NSPoint(x: r.midX - size.width / 2, y: r.midY - size.height / 2))
            }, action: { s.sticker = emoji }))
        }
        for v in toolRow + optionRow + stickerRow { addSubview(v) }
    }

    @objc private func stateChanged() {
        if (State.shared.tool == .sticker) != showsStickers { arrange() }
        for v in subviews { v.needsDisplay = true }
    }

    private func arrange() {
        showsStickers = State.shared.tool == .sticker
        let rows = (showsStickers ? [stickerRow] : []) + [toolRow, optionRow]
        func width(_ row: [NSView]) -> CGFloat { row.reduce(0) { $0 + $1.frame.width } }
        let w = max(width(toolRow), width(optionRow)) + pad * 2
        let h = CGFloat(rows.count) * 34 + CGFloat(rows.count - 1) * gap + pad * 2
        for v in stickerRow { v.isHidden = !showsStickers }
        var y = h - pad - 34
        for row in rows {
            var x = ((w - width(row)) / 2).rounded()
            for v in row {
                v.setFrameOrigin(NSPoint(x: x, y: y))
                x += v.frame.width
            }
            y -= 34 + gap
        }
        setFrameSize(NSSize(width: w, height: h))
        onResize?(NSSize(width: w, height: h))
    }
}

final class ToolbarPanel: NSPanel, NSWindowDelegate {
    let bar = ToolbarView(frame: .zero)
    private let glass = NSVisualEffectView()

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
        isMovableByWindowBackground = true
        isReleasedWhenClosed = false
        animationBehavior = .none

        glass.material = .popover
        glass.blendingMode = .behindWindow
        glass.state = .active
        glass.maskImage = ToolbarPanel.mask(radius: 22)
        glass.frame = NSRect(origin: .zero, size: bar.frame.size)
        glass.autoresizingMask = [.width, .height]
        glass.addSubview(bar)
        contentView = glass
        delegate = self

        bar.onResize = { [weak self] size in
            guard let self else { return }
            self.setFrame(NSRect(origin: self.frame.origin, size: size), display: true)
            self.keepOnScreen()
            self.invalidateShadow()
        }
        if let s = UserDefaults.standard.string(forKey: "toolbarOrigin") {
            setFrameOrigin(NSPointFromString(s))
        } else if let v = NSScreen.main?.visibleFrame {
            setFrameOrigin(NSPoint(x: v.midX - frame.width / 2, y: v.minY + 28))
        }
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

    func keepOnScreen() {
        let screens = NSScreen.screens
        guard let home = screens.first(where: { $0.frame.intersects(frame) }) ?? NSScreen.main ?? screens.first else { return }
        let v = home.visibleFrame
        var o = frame.origin
        o.x = min(max(o.x, v.minX + 6), v.maxX - frame.width - 6)
        o.y = min(max(o.y, v.minY + 6), v.maxY - frame.height - 6)
        if o != frame.origin { setFrameOrigin(o) }
    }

    func windowDidMove(_ notification: Notification) {
        if State.persist { UserDefaults.standard.set(NSStringFromPoint(frame.origin), forKey: "toolbarOrigin") }
    }
}
