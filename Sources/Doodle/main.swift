import AppKit

final class OverlayPanel: NSPanel {
    let canvas: Canvas

    init(screen: NSScreen) {
        canvas = Canvas(frame: NSRect(origin: .zero, size: screen.frame.size))
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isFloatingPanel = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        ignoresMouseEvents = true
        acceptsMouseMovedEvents = true
        contentView = canvas
        setFrame(screen.frame, display: true)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Never shown. Taking the keyboard and letting go of it hands typing back to the app in front.
final class KeyDrop: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static let shared = App()

    private var overlays: [CGDirectDisplayID: OverlayPanel] = [:]
    private var toolbar: ToolbarPanel!
    private var status: NSStatusItem!
    private let keyDrop = KeyDrop(contentRect: NSRect(x: -100, y: -100, width: 1, height: 1),
                                  styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private var drawing = false
    private let pencil = PencilTap()
    private var pencilReady = false
    private var waiting: Timer?
    private let updater = Updater()
    private var installed = false

    func applicationDidFinishLaunching(_ note: Notification) {
        Gfx.scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        NSEvent.isMouseCoalescingEnabled = false
        allowBackgroundCursor()

        toolbar = ToolbarPanel()
        syncScreens()
        Canvas.active = overlays.values.first?.canvas

        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "scribble.variable", accessibilityDescription: "Doodle")
        let menu = NSMenu()
        menu.delegate = self
        status.menu = menu

        let c = NotificationCenter.default
        c.addObserver(self, selector: #selector(stateChanged), name: .stateChanged, object: nil)
        c.addObserver(self, selector: #selector(screensChanged),
                      name: NSApplication.didChangeScreenParametersNotification, object: nil)
        pencil.target = { [weak self] p in
            guard let self, !(self.toolbar.isVisible && self.toolbar.frame.contains(p)) else { return nil }
            return self.overlays.values.first { $0.frame.contains(p) }?.canvas
        }
        pencil.pointerUsed = { [weak self] in self?.pointerUsed() ?? false }
        PencilTap.watchDoubleTap()

        if CommandLine.arguments.contains("--cursor") { State.shared.tool = .cursor }
        if CommandLine.arguments.contains("--hidden") {
            State.shared.tool = .cursor
        } else {
            toolbar.orderFrontRegardless()
        }
        stateChanged()

        updater.start()
        let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in self?.updateIfIdle() }
        RunLoop.main.add(t, forMode: .common)
    }

    func applicationDidBecomeActive(_ note: Notification) {
        if drawing { Canvas.active?.window?.makeKey() }
    }

    func applicationWillTerminate(_ note: Notification) {
        if !installed { _ = updater.install() }
    }

    /// A downloaded update goes in while nothing is drawn and the Mac has the mouse; Doodle reopens as it was.
    private func updateIfIdle() {
        guard updater.hasUpdate, !drawing, overlays.values.allSatisfy({ $0.canvas.items.isEmpty }),
              updater.install() else { return }
        installed = true
        updater.relaunchAfterExit(args: [toolbar.isVisible ? "--cursor" : "--hidden"])
        NSApp.terminate(nil)
    }

    @objc private func checkForUpdates() {
        updater.check { [weak self] in self?.updateIfIdle() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        toolbar.orderFrontRegardless()
        State.shared.tool = State.shared.lastTool
        return false
    }

    // MARK: Screens

    @objc private func screensChanged() {
        Gfx.scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
        syncScreens()
        toolbar.keepOnScreen()
    }

    private func syncScreens() {
        var seen = Set<CGDirectDisplayID>()
        for screen in NSScreen.screens {
            guard let n = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { continue }
            let id = CGDirectDisplayID(n.uint32Value)
            seen.insert(id)
            if let panel = overlays[id] {
                panel.setFrame(screen.frame, display: true)
            } else {
                let panel = OverlayPanel(screen: screen)
                panel.ignoresMouseEvents = passesMouse
                panel.canvas.capturing = drawing
                panel.orderFrontRegardless()
                overlays[id] = panel
            }
        }
        for (id, panel) in overlays where !seen.contains(id) {
            panel.orderOut(nil)
            overlays[id] = nil
        }
    }

    // MARK: Modes

    @objc private func stateChanged() {
        let want = State.shared.tool != .cursor && toolbar.isVisible
        if sorts != sorting {
            sorting = sorts
            if sorts { startPencil() } else { waiting?.invalidate() }
        }
        pencil.enabled = want && sorts
        shareMouse()
        guard want != drawing else { return }
        drawing = want
        PencilTap.drawing = want
        shareMouse()
        for panel in overlays.values { panel.canvas.capturing = drawing }
        if drawing {
            let mouse = NSEvent.mouseLocation
            let panel = overlays.values.first { $0.frame.contains(mouse) } ?? overlays.values.first
            panel?.makeKeyAndOrderFront(nil)
            panel?.makeFirstResponder(panel?.canvas)
            Canvas.active = panel?.canvas
            toolbar.orderFrontRegardless()
        } else {
            keyDrop.makeKeyAndOrderFront(nil)
            keyDrop.orderOut(nil)
            Front.giveBack()
        }
    }

    /// Fingers and the pointer can't both draw unless everything does, so PencilTap has to sort them.
    private var sorts: Bool { !(State.shared.touchDraws && State.shared.pointerDraws) }
    private var sorting = false

    /// Touches only reach a window that takes the mouse. When fingers draw and the pointer doesn't, the overlays
    /// take it but step aside while the pointer is in use. When fingers don't draw, PencilTap hands over the strokes.
    private var passesMouse: Bool {
        guard drawing else { return true }
        guard sorts, pencilReady else { return false }
        return !State.shared.touchDraws || pointerBusy
    }
    private var pointerBusy = false
    private var lastPointer: CFTimeInterval = 0

    private func shareMouse() {
        Canvas.takesPointer = State.shared.pointerDraws || !pencilReady
        for panel in overlays.values where panel.ignoresMouseEvents != passesMouse { panel.ignoresMouseEvents = passesMouse }
    }

    private func pointerUsed() -> Bool {
        guard drawing, State.shared.touchDraws else { return false }
        lastPointer = CACurrentMediaTime()
        guard !pointerBusy else { return false }
        pointerBusy = true
        shareMouse()
        waitForPointer()
        return true
    }

    private func waitForPointer() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [self] in
            if CACurrentMediaTime() - lastPointer < 0.5 || NSEvent.pressedMouseButtons != 0 { return waitForPointer() }
            pointerBusy = false
            shareMouse()
        }
    }

    @objc private func toggleTouch() { State.shared.touchDraws.toggle() }
    @objc private func togglePointer() { State.shared.pointerDraws.toggle() }

    /// Asks for Accessibility if needed. Until it is granted everything draws, as before.
    private func startPencil() {
        waiting?.invalidate()
        pencilReady = pencil.start()
        if pencilReady { return }
        AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] t in
            guard let self, self.pencil.start() else { return }
            t.invalidate()
            self.pencilReady = true
            self.shareMouse()
        }
        RunLoop.main.add(t, forMode: .common)
        waiting = t
    }

    func toggleDrawing() {
        let s = State.shared
        if !toolbar.isVisible {
            toolbar.orderFrontRegardless()
            s.tool = s.lastTool
        } else {
            s.tool = s.tool == .cursor ? s.lastTool : .cursor
        }
    }

    @objc private func toggleDrawingItem() { toggleDrawing() }

    @objc private func toggleToolbar() {
        if toolbar.isVisible {
            toolbar.orderOut(nil)
            State.shared.tool = .cursor
        } else {
            toolbar.orderFrontRegardless()
        }
        stateChanged()
    }

    @objc func clearAll() {
        for panel in overlays.values { panel.canvas.clear() }
    }

    @objc func screenshot() {
        let screen = toolbar.screen ?? NSScreen.main
        let index = (screen.flatMap { NSScreen.screens.firstIndex(of: $0) } ?? 0) + 1
        let shown = toolbar.isVisible
        toolbar.orderOut(nil)
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let path = NSHomeDirectory() + "/Desktop/Doodle \(f.string(from: Date())).png"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            p.arguments = ["-D", "\(index)", path]
            p.terminationHandler = { _ in
                DispatchQueue.main.async { if shown { self.toolbar.orderFrontRegardless() } }
            }
            do { try p.run() } catch { if shown { self.toolbar.orderFrontRegardless() } }
        }
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let draw = NSMenuItem(title: "Draw", action: #selector(toggleDrawingItem), keyEquivalent: "")
        draw.state = drawing ? .on : .off
        let bar = NSMenuItem(title: "Toolbar", action: #selector(toggleToolbar), keyEquivalent: "")
        bar.state = toolbar.isVisible ? .on : .off
        let touch = NSMenuItem(title: "Draw with Touch", action: #selector(toggleTouch), keyEquivalent: "")
        touch.state = State.shared.touchDraws ? .on : .off
        let pointer = NSMenuItem(title: "Draw with Pointer", action: #selector(togglePointer), keyEquivalent: "")
        pointer.state = State.shared.pointerDraws ? .on : .off
        let quit = NSMenuItem(title: "Quit Doodle", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        quit.target = NSApp
        let version = NSMenuItem(title: "Doodle \(appVersion)" + (updater.status.isEmpty ? "" : " (\(updater.status))"),
                                 action: nil, keyEquivalent: "")
        version.isEnabled = false
        for item in [
            draw, bar, .separator(), touch, pointer, .separator(),
            NSMenuItem(title: "Clear", action: #selector(clearAll), keyEquivalent: ""),
            NSMenuItem(title: "Save Picture", action: #selector(screenshot), keyEquivalent: ""),
            .separator(), version,
            NSMenuItem(title: "Check for Updates", action: #selector(checkForUpdates), keyEquivalent: ""),
            quit,
        ] {
            if item.target == nil, item.action != nil { item.target = self }
            menu.addItem(item)
        }
    }

    // MARK: System hooks

    /// Lets Doodle set the pointer while another app is in front.
    private func allowBackgroundCursor() {
        typealias Conn = @convention(c) () -> Int32
        typealias SetProp = @convention(c) (Int32, Int32, CFString, CFTypeRef) -> Int32
        guard let h = dlopen(nil, RTLD_NOW), let a = dlsym(h, "_CGSDefaultConnection"),
              let b = dlsym(h, "CGSSetConnectionProperty") else { return }
        let cid = unsafeBitCast(a, to: Conn.self)()
        _ = unsafeBitCast(b, to: SetProp.self)(cid, cid, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
    }
}

if let dir = ProcessInfo.processInfo.environment["DOODLE_SNAPSHOT"] {
    Snapshot.run(into: dir)
    exit(0)
}

let app = NSApplication.shared
app.delegate = App.shared
app.setActivationPolicy(.accessory)
app.run()
