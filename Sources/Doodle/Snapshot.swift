import AppKit

/// DOODLE_SNAPSHOT=<folder> draws a sample with every tool and writes PNGs, without showing a window.
enum Snapshot {
    static func run(into dir: String) {
        _ = NSApplication.shared
        State.persist = false
        Gfx.scale = 2
        let s = State.shared
        s.colorIndex = 0
        s.board = .white

        let size = NSSize(width: 1200, height: 760)
        let canvas = Canvas(frame: NSRect(origin: .zero, size: size))
        let win = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
        win.contentView = canvas
        canvas.layoutSubtreeIfNeeded()

        func stroke(_ tool: Tool, _ pts: [(CGPoint, CGFloat?)]) {
            s.tool = tool
            canvas.press(pts[0].0, pressure: pts[0].1)
            for p in pts.dropFirst() { canvas.drag(p.0, pressure: p.1, shift: false) }
            canvas.release(pts.last!.0, shift: false)
        }
        func wave(_ y: CGFloat, pressure: Bool) -> [(CGPoint, CGFloat?)] {
            (0...120).map { i in
                let t = CGFloat(i) / 120
                let pr: CGFloat? = pressure ? 0.15 + 0.85 * abs(sin(t * 7)) : nil
                return (CGPoint(x: 80 + t * 460, y: y + sin(t * 14) * 38), pr)
            }
        }
        stroke(.pen, wave(650, pressure: true))
        s.colorIndex = 4
        stroke(.pen, wave(540, pressure: false))
        // A tight scribble that doubles back on itself, to show the stroke has no holes.
        s.colorIndex = 5
        stroke(.pen, (0...200).map { i in
            let t = CGFloat(i) / 200
            return (CGPoint(x: 700 + cos(t * 40) * (20 + t * 60), y: 620 + sin(t * 40) * (20 + t * 60)), 0.3 + 0.7 * t)
        })
        s.colorIndex = 2
        canvas.addText("Highlight me", at: CGPoint(x: 90, y: 420))
        stroke(.marker, [(CGPoint(x: 80, y: 440), nil), (CGPoint(x: 330, y: 442), nil)])
        s.colorIndex = 3
        stroke(.line, [(CGPoint(x: 80, y: 330), nil), (CGPoint(x: 300, y: 370), nil)])
        s.colorIndex = 1
        stroke(.arrow, [(CGPoint(x: 360, y: 330), nil), (CGPoint(x: 560, y: 400), nil)])
        s.colorIndex = 6
        stroke(.rect, [(CGPoint(x: 80, y: 120), nil), (CGPoint(x: 300, y: 260), nil)])
        s.colorIndex = 5
        stroke(.oval, [(CGPoint(x: 350, y: 120), nil), (CGPoint(x: 570, y: 260), nil)])
        s.colorIndex = 7
        s.tool = .text
        canvas.addText("Hello Year 9!", at: CGPoint(x: 640, y: 420))
        for (i, e) in State.stickers.enumerated() {
            s.sticker = e
            stroke(.sticker, [(CGPoint(x: 660 + CGFloat(i % 6) * 84, y: 330 - CGFloat(i / 6) * 84), nil)])
        }
        for i in 0..<3 {
            s.colorIndex = [0, 2, 4][i]
            stroke(.number, [(CGPoint(x: 660 + CGFloat(i) * 60, y: 140), nil)])
        }
        write(canvas, size, dir + "/canvas.png")

        // Erase one, move one, undo both, then spotlight.
        let before = canvas.items.count
        stroke(.eraser, [(CGPoint(x: 190, y: 350), nil), (CGPoint(x: 190, y: 351), nil)])
        let afterErase = canvas.items.count
        canvas.undo()
        stroke(.move, [(CGPoint(x: 80, y: 190), nil), (CGPoint(x: 120, y: 60), nil)])
        canvas.undo()
        print("erase: \(before) -> \(afterErase), after undo \(canvas.items.count)")
        s.board = .dark
        stroke(.spotlight, [(CGPoint(x: 330, y: 100), nil), (CGPoint(x: 600, y: 290), nil)])
        write(canvas, size, dir + "/spotlight.png")
        canvas.clear()
        print("clear: \(canvas.items.count), undo ->", terminator: " ")
        canvas.undo()
        print(canvas.items.count)

        // Taps on the small toolbar: a second tap on a pen or colour opens its options, drawing closes them.
        do {
            s.tool = .eraser
            let bar = ToolbarView()
            bar.small = true
            bar.arrange()
            func tap(_ tip: String, _ n: Int = 0) -> String {
                let chips = bar.subviews.compactMap { $0 as? Chip }.filter { $0.toolTip == tip && !$0.isHidden && $0.alphaValue > 0 }
                guard chips.indices.contains(n) else { return "no \(tip) button" }
                chips[n].action()
                return "\(bar.drawer)"
            }
            var seen = ["Pen", "Pen", "Pen", "Pen", "Brush"].map { tap($0) }
            canvas.press(CGPoint(x: 5, y: 5), pressure: nil)
            canvas.release(CGPoint(x: 5, y: 5), shift: false)
            seen.append("\(bar.drawer)")
            print("pen taps:", seen, s.penKind)
            print("highlighter taps:", ["Highlighter", "Highlighter", "Chisel", "Eraser"].map { tap($0) }, s.markerKind, s.tool)
            print("eraser taps:", ["Eraser", "Rub Out", "Laser", "Laser", "Dot", "Laser"].map { tap($0) }, s.eraserKind, s.laserKind)
            s.eraserKind = .whole
            s.laserKind = .trail
            print("colour taps:", tap("Colour", 0), tap("Colour", 0), s.presets, s.preset, s.colorIndex)
        }
        // Each pen and highlighter, thin to thick, at the light pressures of a real hand.
        canvas.clear()
        s.board = .white
        for (col, kind) in PenKind.allCases.enumerated() {
            s.penKind = kind
            s.colorIndex = [4, 0, 7][col]
            for size in 0..<5 {
                s.setSize(.pen, size)
                stroke(.pen, (0...70).map { i in
                    let t = CGFloat(i) / 70
                    return (CGPoint(x: 40 + CGFloat(col) * 390 + t * 330, y: 710 - CGFloat(size) * 70 + sin(t * 11) * 22), 0.02 + 0.3 * pow(sin(t * .pi), 2))
                })
            }
        }
        for (col, kind) in MarkerKind.allCases.enumerated() {
            s.markerKind = kind
            s.colorIndex = [2, 3, 6][col]
            for size in 0..<5 {
                s.setSize(.marker, size)
                stroke(.marker, (0...60).map { i in
                    let t = CGFloat(i) / 60
                    return (CGPoint(x: 40 + CGFloat(col) * 390 + t * 330, y: 340 - CGFloat(size) * 70 + sin(t * 9) * 16), nil)
                })
            }
        }
        write(canvas, size, dir + "/pens.png")
        canvas.clear()
        s.setSize(.pen, 2)
        s.setSize(.marker, 2)
        s.penKind = .pressure
        s.markerKind = .round

        // Shapes, text, numbers and what the rubber leaves.
        s.colorIndex = 4
        for (row, dash) in Dash.allCases.enumerated() {
            s.dash = dash
            s.fill = Fill(rawValue: row)!
            s.twoHeads = row > 0
            let y = 700 - CGFloat(row) * 110
            stroke(.line, [(CGPoint(x: 40, y: y - 60), nil), (CGPoint(x: 200, y: y), nil)])
            stroke(.arrow, [(CGPoint(x: 250, y: y - 60), nil), (CGPoint(x: 430, y: y), nil)])
            stroke(.rect, [(CGPoint(x: 490, y: y - 70), nil), (CGPoint(x: 640, y: y + 10), nil)])
            stroke(.oval, [(CGPoint(x: 690, y: y - 70), nil), (CGPoint(x: 840, y: y + 10), nil)])
            s.face = Face(rawValue: row)!
            s.boxed = row != 1
            s.tool = .text
            canvas.addText("Bar 12", at: CGPoint(x: 900, y: y - 50))
            s.letters = row == 1
            s.setSize(.number, row * 2)
            stroke(.number, [(CGPoint(x: 1130, y: y - 30), nil)])
        }
        s.dash = .solid
        s.fill = .none
        s.boxed = false
        s.colorIndex = 0
        s.penKind = .brush
        s.setSize(.pen, 3)
        stroke(.pen, (0...80).map { i in (CGPoint(x: 60 + CGFloat(i) * 6, y: 250 + sin(CGFloat(i) * 0.25) * 50), 0.4) })
        s.markerKind = .chisel
        stroke(.marker, (0...30).map { i in (CGPoint(x: 640 + CGFloat(i) * 15, y: 250), nil) })
        s.eraserKind = .rub
        s.setSize(.eraser, 3)
        let count = canvas.items.count
        stroke(.eraser, [(CGPoint(x: 300, y: 380), nil), (CGPoint(x: 300, y: 120), nil)])
        stroke(.eraser, [(CGPoint(x: 600, y: 270), nil), (CGPoint(x: 900, y: 270), nil)])
        stroke(.eraser, [(CGPoint(x: 460, y: 460), nil), (CGPoint(x: 980, y: 460), nil)])
        let slow = CACurrentMediaTime()
        s.setSize(.eraser, 1)
        stroke(.eraser, (0...300).map { i in (CGPoint(x: 80 + CGFloat(i) * 0.7, y: 250 + sin(CGFloat(i) * 0.5) * 40), nil) })
        print("rubbing out:", String(format: "%.2f ms a move,", (CACurrentMediaTime() - slow) * 1000 / 300), count, "->", canvas.items.count)
        canvas.undo()
        write(canvas, size, dir + "/shapes.png")
        // Rubbing all of something away takes it out, and undo brings it back.
        s.setSize(.eraser, 4)
        stroke(.eraser, [(CGPoint(x: 1130, y: 670), nil), (CGPoint(x: 1131, y: 672), nil)])
        let less = canvas.items.count
        canvas.undo()
        print("rubbed away:", count, "->", less, "->", canvas.items.count)
        s.eraserKind = .whole
        s.setSize(.eraser, 2)
        s.setSize(.pen, 2)
        s.penKind = .pressure
        s.markerKind = .round

        // Fingers: one draws, a second calls it off, and none do straight after the Pencil or when they are left to the Mac.
        canvas.clear()
        canvas.capturing = true
        s.tool = .pen
        func finger(_ end: Finger.Phase) -> String {
            let took = canvas.touch(.down, CGPoint(x: 100, y: 100))
            if took {
                _ = canvas.touch(.move, CGPoint(x: 160, y: 140))
                _ = canvas.touch(end, CGPoint(x: 160, y: 140))
            }
            return "\(took) \(canvas.items.count)"
        }
        let first = finger(.up), second = finger(.cancel)
        s.touchDraws = false
        let off = finger(.up)
        s.touchDraws = true
        win.makeKey()
        canvas.pencil(.leftMouseDown, at: NSPoint(x: 300, y: 300), pressure: 0.5, shift: false)
        canvas.pencil(.leftMouseUp, at: NSPoint(x: 340, y: 300), pressure: 0.5, shift: false)
        print("finger: drew \(first), called off \(second), not allowed \(off), palm \(finger(.up))")
        // The sorter: what each kind of input does under each choice. Nothing here is posted to the Mac.
        let sorter = PencilTap(), top = NSScreen.screens.first?.frame.maxY ?? 0
        var stoodAside = 0
        sorter.target = { $0.x > 50 ? canvas : nil }  // the toolbar is on the left
        sorter.pointerUsed = { stoodAside += 1; return false }
        func send(_ type: CGEventType, _ x: CGFloat, pencil: Bool = false) -> Bool {
            let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: CGPoint(x: x, y: top - 300), mouseButton: .left)!
            e.setIntegerValueField(.mouseEventSubtype, value: pencil ? 1 : 0)
            e.setIntegerValueField(.mouseEventDeltaX, value: 3)
            if pencil { e.setDoubleValueField(.mouseEventPressure, value: 0.5) }
            return sorter.take(type, e)
        }
        for (touch, pointer) in [(false, false), (false, true), (true, false)] {
            s.touchDraws = touch
            s.pointerDraws = pointer
            canvas.clear()
            stoodAside = 0
            let took = [send(.mouseMoved, 200), send(.mouseMoved, 210), send(.leftMouseDown, 220), send(.leftMouseDragged, 260), send(.leftMouseUp, 260)]
            let drawn = canvas.items.count
            let bar = [send(.leftMouseDown, 20), send(.leftMouseUp, 20)]
            print("touch \(touch), pointer \(pointer): pointer events taken \(took), drew \(drawn), on the toolbar \(bar), stood aside \(stoodAside)")
        }
        s.touchDraws = true
        s.pointerDraws = true
        canvas.capturing = false
        canvas.clear()

        // Opening something moves no button that was there, measured from the screen edge.
        for edge in [Dock.left, .right, .top, .bottom] {
            for small in [true, false] {
                s.tool = .pen
                let bar = ToolbarView(frame: .zero)
                bar.small = small
                bar.edge = edge
                bar.arrange()
                let before = bar.frame.size
                func places() -> [NSPoint] {
                    bar.subviews.compactMap { $0 as? Chip }.filter { !$0.isHidden && $0.alphaValue == 1 }.map {
                        NSPoint(x: $0.frame.midX - (edge.spot.x + 1) / 2 * bar.frame.width, y: $0.frame.midY - (edge.spot.y + 1) / 2 * bar.frame.height)
                    }
                }
                let was = places()
                bar.onLayout = {}
                bar.show(.options)
                bar.begin()
                var worst: CGFloat = 0
                for i in 0...20 {
                    let t = CGFloat(i) / 20
                    bar.setFrameSize(NSSize(width: before.width + (bar.goal.width - before.width) * t, height: before.height + (bar.goal.height - before.height) * t))
                    bar.apply(t)
                    if t < 0.2 || t == 1 {
                        for (a, b) in zip(was, places().filter { p in was.contains { dist($0, p) < 20 } }) { worst = max(worst, dist(a, b)) }
                    }
                    for v in bar.subviews where v.toolTip == "Eraser" && !v.isHidden {
                        let p = NSPoint(x: v.frame.midX - (edge.spot.x + 1) / 2 * bar.frame.width, y: v.frame.midY - (edge.spot.y + 1) / 2 * bar.frame.height)
                        worst = max(worst, was.map { dist($0, p) }.min() ?? 99)
                    }
                }
                print("opening options, \(edge) \(small ? "small" : "full"): buttons moved \(worst) points")
            }
        }

        // The options opening and closing, frame by frame, and how evenly they move.
        s.tool = .eraser
        for (name, edge, opening) in [("open", Dock.left, true), ("close", .left, false), ("open-bottom", .bottom, true)] {
            let bar = ToolbarView(frame: .zero)
            bar.small = true
            bar.edge = edge
            bar.show(opening ? .none : .options)
            bar.arrange()
            let start = bar.frame.size
            bar.onLayout = {}
            bar.show(opening ? .options : .none)
            bar.begin()
            let w = NSWindow(contentRect: bar.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.appearance = NSAppearance(named: .aqua)
            w.backgroundColor = .white
            w.contentView = bar
            let last = bar.subviews.compactMap { $0 as? Chip }.filter { $0.toolTip == "Size" && !$0.isHidden }.last
            var spots: [NSPoint] = []
            for frame in 0...23 {
                let x = CGFloat(frame) / 23, t = ToolbarView.cushion(x, 12)
                bar.setFrameSize(NSSize(width: start.width + (bar.goal.width - start.width) * t, height: start.height + (bar.goal.height - start.height) * t))
                bar.apply(t, clock: x)
                let v = last ?? bar.subviews.compactMap { $0 as? Chip }.filter { $0.toolTip == "Size" && !$0.isHidden }.last
                if let v { spots.append(NSPoint(x: v.frame.midX - (edge.spot.x + 1) / 2 * bar.frame.width, y: v.frame.midY - (edge.spot.y + 1) / 2 * bar.frame.height)) }
                guard [0, 2, 4, 6, 8, 11, 15, 23].contains(frame), let rep = bar.bitmapImageRepForCachingDisplay(in: bar.bounds) else { continue }
                bar.cacheDisplay(in: bar.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/pop-\(name)-\(frame).png"))
            }
            print("options \(name), points a frame:", zip(spots.dropFirst(), spots).map { String(format: "%.1f", dist($0, $1)) }.joined(separator: " "))
        }

        // Where the toolbar goes when it is put down or thrown.
        let v = NSRect(x: 0, y: 0, width: 1920, height: 1131)
        print("put down 200 from a corner:", Dock.nearest(NSPoint(x: 200, y: 200), in: v), Dock.nearest(NSPoint(x: 1720, y: 930), in: v),
              "- along an edge:", Dock.nearest(NSPoint(x: 500, y: 60), in: v), Dock.nearest(NSPoint(x: 60, y: 560), in: v))
        for (name, x, y, vx, vy) in [("bottom, right", 960, 60, 2500, 0), ("bottom, left and a bit up", 960, 60, -2500, 150),
                                     ("bottom, left and a bit down", 960, 60, -2500, -300), ("bottom, right, let go near the corner", 1500, 60, 2500, 0),
                                     ("bottom, up", 960, 60, 100, 2500), ("bottom, up right", 960, 60, 2500, 1500),
                                     ("bottom, to top right corner", 960, 60, 2000, 2200), ("right, left", 1860, 560, -2500, 100),
                                     ("right, down", 1860, 560, 0, -2500), ("right, up", 1860, 560, 200, 2500),
                                     ("middle, right", 960, 560, 2500, 0), ("bottom left corner, up", 60, 60, 0, 2500),
                                     ("bottom left corner, right", 60, 60, 2500, 0), ("bottom at an ordinary drag speed", 960, 60, 1200, 0)] as [(String, CGFloat, CGFloat, CGFloat, CGFloat)] {
            print("thrown from \(name):", Dock.thrown(NSPoint(x: x, y: y), NSPoint(x: vx, y: vy), in: v)?.rawValue ?? "not a throw")
        }
        let held = ToolbarPanel()
        for (name, step, pause) in [("flick", 40.0, 0.0), ("drag then stop", 40.0, 0.3), ("ordinary drag", 18.0, 0.0)] {
            held.grab(NSPoint(x: 700, y: 500))
            for i in 1...12 { held.pull(NSPoint(x: 700 + Double(i) * step, y: 500), at: 100 + Double(i) / 60) }
            let end = NSPoint(x: 700 + 12 * step, y: 500)
            if pause > 0 { held.pull(end, at: 100.2 + pause) }
            _ = held.letGo(at: 100.2 + pause)
            print("\(name): \(held.bar.edge)")
        }

        // The laser: two strokes with nothing joining them, the second still held long after the first has gone.
        s.board = .white
        s.colorIndex = 0
        stroke(.laser, (0...40).map { (CGPoint(x: 100 + CGFloat($0) * 8, y: 600), nil) })
        canvas.press(CGPoint(x: 600, y: 200), pressure: nil)
        for i in 1...40 { canvas.drag(CGPoint(x: 600 + CGFloat(i) * 8, y: 200 + CGFloat(i) * 4), pressure: nil, shift: false) }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
        write(canvas, size, dir + "/laser-both.png")
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.5))
        write(canvas, size, dir + "/laser-held.png")
        canvas.release(CGPoint(x: 920, y: 360), shift: false)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.2))
        write(canvas, size, dir + "/laser-gone.png")

        s.colorIndex = 4
        for (name, tool, dark, edge) in [("small", Tool.pen, false, Dock.bottom), ("small-colours", .laser, true, .bottom),
                                         ("small-side", .eraser, false, .left), ("small-pen-options", .pen, false, .bottom),
                                         ("small-marker-options", .marker, true, .right), ("small-left-options", .marker, true, .left), ("small-eraser-options", .eraser, false, .bottom),
                                         ("small-laser-options", .laser, false, .bottom), ("line-options", .line, false, .bottom),
                                         ("arrow-options", .arrow, false, .bottom), ("rect-options", .rect, false, .bottom),
                                         ("oval-options", .oval, true, .bottom), ("text-options", .text, false, .bottom),
                                         ("number-options", .number, false, .bottom), ("spotlight-options", .spotlight, false, .bottom),
                                         ("toolbar-light", .pen, false, .bottom), ("toolbar-dark", .sticker, true, .bottom),
                                         ("toolbar-side", .pen, false, .left), ("toolbar-side-dark", .sticker, true, .right),
                                         ("toolbar-corner", .pen, false, .topRight)] {
            s.tool = tool
            let bar = ToolbarView(frame: .zero)
            bar.edge = edge
            bar.small = name.hasPrefix("small")
            bar.show(name.hasSuffix("-options") ? .options : name.hasPrefix("small-") ? .colours : .none)
            bar.arrange()
            let host = NSView(frame: NSRect(origin: .zero, size: bar.frame.size))
            host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            host.wantsLayer = true
            host.layer?.backgroundColor = (dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.96, alpha: 1)).cgColor
            host.addSubview(bar)
            let w = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.appearance = host.appearance
            w.backgroundColor = dark ? NSColor(white: 0.16, alpha: 1) : NSColor(white: 0.96, alpha: 1)
            w.contentView = host
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { continue }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/\(name).png"))
        }

        // Frames part of the way through each morph, drawn over the shape the glass would have.
        s.tool = .pen
        for (name, a, b, small) in [("left", Dock.bottom, Dock.left, true), ("right", .bottom, .right, true), ("full-left", .bottom, .left, false),
                                    ("full-right", .bottom, .right, false), ("top-right", .top, .right, true), ("corner-left", .bottom, .bottomLeft, true),
                                    ("corner-right", .bottom, .topRight, true), ("across", .left, .right, true),
                                    ("grow", .bottom, .bottom, true), ("open", .bottom, .bottom, true)] {
            for step in 0...4 {
                let bar = ToolbarView(frame: .zero)
                bar.small = small
                bar.edge = a
                bar.arrange()
                let start = bar.frame.size, t = CGFloat(step) / 4
                bar.onLayout = {}
                bar.edge = b
                if name == "grow" { bar.small = false }
                if name == "open" { bar.show(.colours) } else { bar.arrange() }
                bar.begin()
                bar.setFrameSize(NSSize(width: start.width + (bar.goal.width - start.width) * t, height: start.height + (bar.goal.height - start.height) * t))
                bar.apply(t)
                let w = NSWindow(contentRect: bar.frame, styleMask: .borderless, backing: .buffered, defer: false)
                w.appearance = NSAppearance(named: .aqua)
                w.backgroundColor = .white
                w.contentView = bar
                guard let rep = bar.bitmapImageRepForCachingDisplay(in: bar.bounds) else { continue }
                bar.cacheDisplay(in: bar.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/morph-\(name)-\(step).png"))
            }
        }

        // The highlight on its way from one tool to another.
        for (name, small, to, edge) in [("pen-eraser", true, Tool.eraser, Dock.bottom), ("pen-laser", false, .laser, .bottom),
                                       ("side", true, .laser, .right)] {
            s.tool = .pen
            let bar = ToolbarView(frame: .zero)
            bar.small = small
            bar.edge = edge
            bar.arrange()
            let w = NSWindow(contentRect: bar.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.appearance = NSAppearance(named: .aqua)
            w.contentView = bar
            s.tool = to
            for (step, x) in [0, 0.05, 0.1, 0.15, 0.2, 0.3, 0.4, 0.55, 0.75, 1].enumerated() {
                bar.slid(x)
                guard let rep = bar.bitmapImageRepForCachingDisplay(in: bar.bounds) else { continue }
                bar.cacheDisplay(in: bar.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/slide-\(name)-\(step).png"))
            }
        }

        // Double tap goes back to the tool before the eraser, whatever it was.
        for t in [Tool.laser, .rect, .pen] {
            s.tool = t
            s.toggleEraser()
            let there = s.tool
            s.toggleEraser()
            print("double tap: \(t) -> \(there) -> \(s.tool)")
        }
    }

    private static func write(_ canvas: Canvas, _ size: NSSize, _ path: String) {
        let w = Int(size.width) * 2, h = Int(size.height) * 2
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.setFillColor(NSColor(white: 0.5, alpha: 1).cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.scaleBy(x: 2, y: 2)
        CATransaction.flush()
        canvas.layer?.render(in: ctx)
        guard let img = ctx.makeImage() else { return }
        let rep = NSBitmapImageRep(cgImage: img)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
