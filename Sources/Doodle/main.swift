import AppKit
import Carbon.HIToolbox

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
    private var hotKey: EventHotKeyRef?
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
        registerHotKey()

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
                panel.ignoresMouseEvents = !drawing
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
        guard want != drawing else { return }
        drawing = want
        for panel in overlays.values {
            panel.ignoresMouseEvents = !drawing
            panel.canvas.capturing = drawing
        }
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
        }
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
        let draw = NSMenuItem(title: "Draw", action: #selector(toggleDrawingItem), keyEquivalent: "d")
        draw.keyEquivalentModifierMask = [.control, .option]
        draw.state = drawing ? .on : .off
        let bar = NSMenuItem(title: "Toolbar", action: #selector(toggleToolbar), keyEquivalent: "")
        bar.state = toolbar.isVisible ? .on : .off
        let quit = NSMenuItem(title: "Quit Doodle", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        let version = NSMenuItem(title: "Doodle \(appVersion)" + (updater.status.isEmpty ? "" : " (\(updater.status))"),
                                 action: nil, keyEquivalent: "")
        version.isEnabled = false
        for item in [
            draw, bar, .separator(),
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

    /// ⌃⌥D from anywhere.
    private func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            App.shared.toggleDrawing()
            return noErr
        }, 1, &spec, nil, nil)
        RegisterEventHotKey(UInt32(kVK_ANSI_D), UInt32(controlKey | optionKey),
                            EventHotKeyID(signature: OSType(0x444F_4F44), id: 1),
                            GetApplicationEventTarget(), 0, &hotKey)
    }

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
