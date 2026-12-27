import AppKit

/// DOODLE_SNAPSHOT=<folder> draws a sample with every tool and writes PNGs, without showing a window.
enum Snapshot {
    static func run(into dir: String) {
        _ = NSApplication.shared
        State.persist = false
        Gfx.scale = 2
        let s = State.shared
        s.colorIndex = 0
        s.sizeIndex = 1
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

        s.colorIndex = 4
        for (name, tool, dark) in [("toolbar-light", Tool.pen, false), ("toolbar-dark", Tool.sticker, true)] {
            s.tool = tool
            let bar = ToolbarView(frame: .zero)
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
