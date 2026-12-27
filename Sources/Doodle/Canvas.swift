import AppKit

enum Action {
    case add([Item])
    case remove([(Int, Item)])  // in the order they were taken out
    case move(Item, CGPoint, CGPoint)
}

/// The see-through drawing surface that covers one screen.
final class Canvas: NSView, NSTextFieldDelegate {
    static weak var active: Canvas?

    private let boardLayer = CALayer()
    private let dimLayer = CAShapeLayer()
    private let itemsLayer = CALayer()
    private let laserLayer = CAShapeLayer()
    private let laserDot = CAShapeLayer()

    private(set) var items: [Item] = []
    private var undoStack: [Action] = []
    private var redoStack: [Action] = []

    private var stroke: StrokeBuilder?
    private var shape: Item?
    private var shapeTool: Tool = .line
    private var start = CGPoint.zero
    private var liveSpot: CGRect?
    private var placing: Item?
    private var erased: [(Int, Item)] = []
    private var lastErase = CGPoint.zero
    private var moving: (item: Item, from: CGPoint, grab: CGPoint)?
    private var editor: NSTextField?
    private var laser: [(CGPoint, CFTimeInterval)] = []
    private var laserTimer: Timer?
    private var laserDown = false
    private var cursor: NSCursor?

    /// True while the canvas takes the mouse. A trace of colour keeps clicks from falling through.
    var capturing = false { didSet { refreshBoard() } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for l in [boardLayer, dimLayer, itemsLayer, laserLayer, laserDot] as [CALayer] {
            l.contentsScale = Gfx.scale
            layer?.addSublayer(l)
        }
        dimLayer.fillColor = NSColor(white: 0, alpha: 0.62).cgColor
        for l in [laserLayer, laserDot] {
            l.shadowOffset = .zero
            l.shadowRadius = 7
            l.shadowOpacity = 1
        }
        laserDot.isHidden = true
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect, .cursorUpdate],
            owner: self))
        NotificationCenter.default.addObserver(self, selector: #selector(stateChanged), name: .stateChanged, object: nil)
        stateChanged()
    }

    required init?(coder: NSCoder) { fatalError() }

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func layout() {
        super.layout()
        noAnim {
            for l in [boardLayer, dimLayer, itemsLayer, laserLayer, laserDot] as [CALayer] { l.frame = bounds }
        }
        updateDim()
    }

    // MARK: State

    @objc private func stateChanged() {
        commitText()
        refreshBoard()
        let s = State.shared
        noAnim {
            laserLayer.fillColor = s.color.cgColor
            laserLayer.shadowColor = s.color.cgColor
            laserDot.fillColor = s.color.cgColor
            laserDot.shadowColor = s.color.cgColor
            if s.tool != .laser { laserDot.isHidden = true }
        }
        cursor = nil
        window?.invalidateCursorRects(for: self)
    }

    private func refreshBoard() {
        noAnim {
            switch State.shared.board {
            case .white: boardLayer.backgroundColor = NSColor.white.cgColor
            case .dark: boardLayer.backgroundColor = hex(0x22342E).cgColor
            case .none: boardLayer.backgroundColor = capturing ? NSColor(white: 0, alpha: 0.01).cgColor : nil
            }
        }
    }

    // MARK: Cursor

    private func makeCursor() -> NSCursor {
        let s = State.shared
        func dot(_ d0: CGFloat, _ color: NSColor) -> NSCursor {
            let d = max(d0, 4), size = d + 6
            let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { r in
                let c = r.insetBy(dx: 3, dy: 3)
                color.setFill()
                NSBezierPath(ovalIn: c).fill()
                NSColor(white: 0, alpha: 0.35).setStroke()
                let outer = NSBezierPath(ovalIn: c.insetBy(dx: -1.5, dy: -1.5))
                outer.lineWidth = 1
                outer.stroke()
                NSColor.white.setStroke()
                let ring = NSBezierPath(ovalIn: c.insetBy(dx: -0.5, dy: -0.5))
                ring.lineWidth = 1
                ring.stroke()
                return true
            }
            return NSCursor(image: img, hotSpot: NSPoint(x: size / 2, y: size / 2))
        }
        switch s.tool {
        case .pen, .line, .arrow, .rect, .oval: return dot(s.penWidth, s.color)
        case .marker: return dot(s.markerWidth, s.color.withAlphaComponent(0.5))
        case .eraser:
            let img = NSImage(size: NSSize(width: 26, height: 26), flipped: false) { r in
                let c = NSBezierPath(ovalIn: r.insetBy(dx: 2, dy: 2))
                NSColor(white: 1, alpha: 0.6).setFill()
                c.fill()
                NSColor(white: 0.2, alpha: 0.9).setStroke()
                c.lineWidth = 1.5
                c.stroke()
                return true
            }
            return NSCursor(image: img, hotSpot: NSPoint(x: 13, y: 13))
        case .text: return .iBeam
        case .sticker:
            let d = s.stickerSize
            let str = NSAttributedString(string: s.sticker, attributes: [.font: NSFont.systemFont(ofSize: d * 0.8)])
            let size = str.size()
            let img = NSImage(size: size, flipped: false) { _ in
                str.draw(at: .zero)
                return true
            }
            let faint = NSImage(size: size, flipped: false) { r in
                img.draw(in: r, from: .zero, operation: .sourceOver, fraction: 0.55)
                return true
            }
            return NSCursor(image: faint, hotSpot: NSPoint(x: size.width / 2, y: size.height / 2))
        case .number, .spotlight: return .crosshair
        case .laser:
            return NSCursor(image: NSImage(size: NSSize(width: 4, height: 4), flipped: false) { _ in true },
                            hotSpot: NSPoint(x: 2, y: 2))
        case .move: return .openHand
        case .cursor: return .arrow
        }
    }

    private var currentCursor: NSCursor {
        if cursor == nil { cursor = makeCursor() }
        return cursor!
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: currentCursor)
    }

    override func cursorUpdate(with event: NSEvent) {
        if capturing { currentCursor.set() }
    }

    // MARK: Mouse

    private func pressure(_ e: NSEvent) -> CGFloat? {
        e.subtype == .tabletPoint ? CGFloat(e.pressure) : nil
    }

    override func mouseDown(with e: NSEvent) {
        Canvas.active = self
        if window?.isKeyWindow == false { window?.makeKey() }
        press(convert(e.locationInWindow, from: nil), pressure: pressure(e))
    }

    override func mouseDragged(with e: NSEvent) {
        drag(convert(e.locationInWindow, from: nil), pressure: pressure(e), shift: e.modifierFlags.contains(.shift))
    }

    override func mouseUp(with e: NSEvent) {
        release(convert(e.locationInWindow, from: nil), shift: e.modifierFlags.contains(.shift))
    }

    override func mouseMoved(with e: NSEvent) {
        guard capturing else { return }
        currentCursor.set()
        if State.shared.tool == .laser { moveDot(convert(e.locationInWindow, from: nil)) }
    }

    override func mouseExited(with e: NSEvent) {
        if !laserDown { noAnim { laserDot.isHidden = true } }
    }

    func press(_ p: CGPoint, pressure: CGFloat?) {
        let s = State.shared
        switch s.tool {
        case .pen, .marker:
            let b = StrokeBuilder(color: s.color, width: s.tool == .pen ? s.penWidth : s.markerWidth,
                                  variable: s.tool == .pen && pressure != nil)
            if s.tool == .marker { b.item.layer.opacity = 0.42 }
            itemsLayer.addSublayer(b.item.layer)
            b.add(p, pressure: pressure)
            stroke = b
        case .eraser:
            erased = []
            lastErase = p
            erase(at: p)
        case .line, .arrow, .rect, .oval, .spotlight:
            start = p
            shapeTool = s.tool
        case .text:
            commitText()
            beginText(at: p)
        case .sticker:
            let font = NSFont.systemFont(ofSize: s.stickerSize * 0.8)
            guard let (img, size) = Gfx.textImage(s.sticker, font: font, color: .black) else { return }
            startPlacing(Item.picture(img, rect: CGRect(origin: .zero, size: size)), at: p)
        case .number:
            let n = (items.compactMap(\.number).max() ?? 0) + 1
            let d = s.badgeSize
            guard let img = Gfx.badgeImage(n, diameter: d, color: s.color) else { return }
            let item = Item.picture(img, rect: CGRect(x: 0, y: 0, width: d, height: d))
            item.number = n
            startPlacing(item, at: p)
        case .laser:
            laserDown = true
            laser.append((p, CACurrentMediaTime()))
            moveDot(p)
            startLaser()
        case .move:
            if let item = items.last(where: { $0.hit(p, tol: 8) }) {
                moving = (item, item.offset, p)
                NSCursor.closedHand.set()
            }
        case .cursor:
            break
        }
    }

    func drag(_ p: CGPoint, pressure: CGFloat?, shift: Bool) {
        if let b = stroke {
            b.add(p, pressure: pressure)
        } else if let item = placing {
            item.place(center: p)
        } else if let m = moving {
            m.item.offset = m.from + (p - m.grab)
            if m.item.spot != nil { updateDim() }
        }
        switch State.shared.tool {
        case .eraser:
            let n = max(1, Int(dist(lastErase, p) / 5))
            for i in 1...n {
                let t = CGFloat(i) / CGFloat(n)
                erase(at: CGPoint(x: lastErase.x + (p.x - lastErase.x) * t, y: lastErase.y + (p.y - lastErase.y) * t))
            }
            lastErase = p
        case .line, .arrow, .rect, .oval:
            guard shapeTool == State.shared.tool else { return }
            if shape == nil {
                guard dist(start, p) > 2 else { return }
                let item = Item.shape(color: State.shared.color, width: State.shared.penWidth)
                itemsLayer.addSublayer(item.layer)
                shape = item
            }
            shape?.setPath(Gfx.shape(shapeTool, start, p, snap: shift, width: State.shared.penWidth))
        case .spotlight:
            liveSpot = Gfx.dragRect(start, p, square: shift)
            updateDim()
        case .laser:
            laser.append((p, CACurrentMediaTime()))
            moveDot(p)
        default:
            break
        }
    }

    func release(_ p: CGPoint, shift: Bool) {
        if let b = stroke {
            b.finish()
            stroke = nil
            commit(b.item)
        }
        if let item = shape {
            shape = nil
            commit(item)
        }
        if let item = placing {
            placing = nil
            commit(item)
        }
        if let r = liveSpot {
            liveSpot = nil
            if r.width > 8, r.height > 8 {
                let item = Item.spotlight(r)
                itemsLayer.addSublayer(item.layer)
                commit(item, fades: false)
            }
            updateDim()
        }
        if let m = moving {
            moving = nil
            if m.item.offset != m.from { push(.move(m.item, m.from, m.item.offset)) }
            currentCursor.set()
        }
        if !erased.isEmpty {
            push(.remove(erased))
            erased = []
        }
        laserDown = false
    }

    private func startPlacing(_ item: Item, at p: CGPoint) {
        item.place(center: p)
        itemsLayer.addSublayer(item.layer)
        let a = CASpringAnimation(keyPath: "transform.scale")
        a.fromValue = 0.3
        a.toValue = 1
        a.mass = 0.6
        a.stiffness = 240
        a.damping = 9
        a.initialVelocity = 8
        a.duration = a.settlingDuration
        item.layer.add(a, forKey: "pop")
        placing = item
    }

    // MARK: Items and undo

    private func commit(_ item: Item, fades: Bool = true) {
        items.append(item)
        if fades && State.shared.fade {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.fadeOut(item) }
        } else {
            push(.add([item]))
        }
    }

    private func fadeOut(_ item: Item) {
        guard items.contains(where: { $0 === item }) else { return }
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.7)
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, let i = self.items.firstIndex(where: { $0 === item }) else { return }
            self.items.remove(at: i)
            item.layer.removeFromSuperlayer()
        }
        item.layer.opacity = 0
        CATransaction.commit()
    }

    private func push(_ a: Action) {
        undoStack.append(a)
        redoStack = []
    }

    private func insert(_ item: Item, at i: Int) {
        let i = min(i, items.count)
        items.insert(item, at: i)
        noAnim { itemsLayer.insertSublayer(item.layer, at: UInt32(i)) }
    }

    private func take(_ item: Item) -> Int? {
        guard let i = items.firstIndex(where: { $0 === item }) else { return nil }
        items.remove(at: i)
        noAnim { item.layer.removeFromSuperlayer() }
        return i
    }

    private func erase(at p: CGPoint) {
        for item in items.reversed() where item.hit(p, tol: 9) {
            if let i = take(item) { erased.append((i, item)) }
        }
        updateDim()
    }

    private func apply(_ a: Action, undo: Bool) {
        switch a {
        case .add(let list):
            if undo { for item in list.reversed() { _ = take(item) } }
            else { for item in list { insert(item, at: items.count) } }
        case .remove(let list):
            if undo { for (i, item) in list.reversed() { insert(item, at: i) } }
            else { for (_, item) in list { _ = take(item) } }
        case .move(let item, let from, let to):
            item.offset = undo ? from : to
        }
        updateDim()
    }

    func undo() {
        commitText()
        guard let a = undoStack.popLast() else { return }
        apply(a, undo: true)
        redoStack.append(a)
    }

    func redo() {
        guard let a = redoStack.popLast() else { return }
        apply(a, undo: false)
        undoStack.append(a)
    }

    func clear() {
        commitText()
        guard !items.isEmpty else { return }
        var list: [(Int, Item)] = []
        for item in items.reversed() {
            if let i = take(item) { list.append((i, item)) }
        }
        push(.remove(list))
        updateDim()
    }

    private func updateDim() {
        var spots = items.compactMap { item in item.spot.map { $0.offsetBy(dx: item.offset.x, dy: item.offset.y) } }
        if let r = liveSpot { spots.append(r) }
        guard !spots.isEmpty else {
            dimLayer.path = nil
            return
        }
        let holes = CGMutablePath()
        for r in spots {
            holes.addRoundedRect(in: r, cornerWidth: min(16, r.width / 2), cornerHeight: min(16, r.height / 2))
        }
        dimLayer.path = CGPath(rect: bounds, transform: nil).subtracting(holes, using: .winding)
    }

    // MARK: Text

    private func beginText(at p: CGPoint) {
        let s = State.shared
        let font = Gfx.rounded(s.fontSize, .semibold)
        let h = ceil(NSAttributedString(string: "Ag", attributes: [.font: font]).size().height)
        let f = NSTextField(frame: CGRect(x: p.x - 2, y: p.y - h / 2, width: max(120, bounds.maxX - p.x - 8), height: h))
        f.isBordered = false
        f.drawsBackground = false
        f.focusRingType = .none
        f.font = font
        f.textColor = s.color
        f.delegate = self
        f.cell?.usesSingleLineMode = true
        f.cell?.lineBreakMode = .byClipping
        addSubview(f)
        editor = f
        window?.makeFirstResponder(f)
    }

    private func commitText() {
        guard let f = editor else { return }
        editor = nil
        let text = f.stringValue
        let frame = f.frame
        f.delegate = nil
        f.removeFromSuperview()
        if window?.firstResponder !== self { window?.makeFirstResponder(self) }
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty, let font = f.font, let color = f.textColor,
              let (img, size) = Gfx.textImage(text, font: font, color: color) else { return }
        addPicture(img, rect: CGRect(x: frame.minX + 1, y: frame.maxY - size.height, width: size.width, height: size.height))
    }

    private func addPicture(_ img: CGImage, rect: CGRect) {
        let item = Item.picture(img, rect: rect)
        itemsLayer.addSublayer(item.layer)
        commit(item)
    }

    func addText(_ text: String, at p: CGPoint) {
        let s = State.shared
        guard let (img, size) = Gfx.textImage(text, font: Gfx.rounded(s.fontSize, .semibold), color: s.color) else { return }
        addPicture(img, rect: CGRect(origin: p, size: size))
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        commitText()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy sel: Selector) -> Bool {
        if sel == #selector(NSResponder.cancelOperation(_:)) {
            (control as? NSTextField)?.stringValue = ""
            commitText()
            return true
        }
        return false
    }

    // MARK: Laser

    private func moveDot(_ p: CGPoint) {
        noAnim {
            laserDot.isHidden = false
            laserDot.path = CGPath(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10), transform: nil)
        }
    }

    private func startLaser() {
        guard laserTimer == nil else { return }
        let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in self?.laserTick() }
        RunLoop.main.add(t, forMode: .common)
        laserTimer = t
    }

    private func laserTick() {
        let now = CACurrentMediaTime(), life = 0.7
        laser.removeAll { now - $0.1 > life }
        if laser.isEmpty && !laserDown {
            laserTimer?.invalidate()
            laserTimer = nil
            laserLayer.path = nil
            return
        }
        laserLayer.path = Gfx.blob(laser.map { Sample(p: $0.0, r: 0.6 + 4 * CGFloat(1 - (now - $0.1) / life)) })
    }

    // MARK: Keys

    private static let keys: [String: Tool] = [
        "v": .cursor, "p": .pen, "h": .marker, "e": .eraser, "l": .line, "a": .arrow, "r": .rect, "o": .oval,
        "t": .text, "s": .sticker, "n": .number, "f": .spotlight, "x": .laser, "m": .move,
    ]

    override func keyDown(with e: NSEvent) {
        let s = State.shared
        let ch = e.charactersIgnoringModifiers?.lowercased() ?? ""
        if e.keyCode == 53 {
            s.tool = .cursor
        } else if e.modifierFlags.contains(.command) {
            if ch == "z" { e.modifierFlags.contains(.shift) ? redo() : undo() }
        } else if e.keyCode == 51 || e.keyCode == 117 {
            clear()
        } else if let t = Canvas.keys[ch] {
            s.tool = t
        } else if let n = Int(ch), n >= 1, n <= State.colors.count {
            s.colorIndex = n - 1
        } else if ch == "[" {
            s.sizeIndex = max(0, s.sizeIndex - 1)
        } else if ch == "]" {
            s.sizeIndex = min(2, s.sizeIndex + 1)
        }
    }

    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        guard window?.isKeyWindow == true, editor == nil, e.modifierFlags.contains(.command),
              e.charactersIgnoringModifiers?.lowercased() == "z" else { return false }
        keyDown(with: e)
        return true
    }
}
