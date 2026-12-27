import AppKit

/// A double tap only goes to the app in front, so Doodle comes to the front when the Pencil touches
/// and gives the front back when anything else is used.
enum Front {
    private static var previous: NSRunningApplication?

    /// NSApp.isActive won't do: it is also true while a floating panel only has the keyboard.
    static var ours: Bool { NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid() }

    static func take() {
        guard !ours else { return }
        previous = NSWorkspace.shared.frontmostApplication
        NSApp.activate(ignoringOtherApps: true)
        // macOS may turn that down without a click on one of our windows. Accessibility is allowed to insist.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            if !ours, previous != nil {
                AXUIElementSetAttributeValue(AXUIElementCreateApplication(getpid()), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
            }
        }
    }

    /// True if there was something to give back.
    @discardableResult static func giveBack() -> Bool {
        guard let app = previous else { return false }
        previous = nil
        guard ours, !app.isTerminated else { return false }
        if #available(macOS 14, *) { NSApp.yieldActivation(to: app) }
        app.activate(options: [])
        return true
    }
}

/// Tells the Apple Pencil and the pointer apart when only one of them draws, or when fingers don't. Takes the strokes of
/// those that draw out of the event stream; everything else carries on to the app underneath. Needs Accessibility.
final class PencilTap {
    /// The canvas for a Pencil press at this screen point, or nil to let the press through (the toolbar).
    var target: (NSPoint) -> Canvas? = { _ in nil }
    /// Called when a pointer that doesn't draw is used. True if the canvas had to get out of its way.
    var pointerUsed: () -> Bool = { false }
    private var overCanvas = false
    var enabled = false {
        didSet {
            if let port, enabled != oldValue { CGEvent.tapEnable(tap: port, enable: enabled) }
            if !enabled { Front.giveBack() }
        }
    }

    private var port: CFMachPort?
    private var canvas: Canvas?  // the one being drawn on, from press to lift
    private var held: [CGEvent]?  // a click waiting for the app underneath to be in front again
    private static let ours: Int64 = 0x646F6F64
    static var drawing = false

    private static func doubleTap(_ e: NSEvent) {
        guard drawing else { return }
        State.shared.toggleEraser()
    }

    static func watchDoubleTap() {
        NSEvent.addLocalMonitorForEvents(matching: .changeMode) { doubleTap($0); return $0 }
    }

    /// False until Accessibility is granted.
    func start() -> Bool {
        if port != nil { return true }
        guard AXIsProcessTrusted() else { return false }
        let types = [CGEventType.leftMouseDown.rawValue, CGEventType.leftMouseDragged.rawValue,
                     CGEventType.leftMouseUp.rawValue, CGEventType.mouseMoved.rawValue,
                     CGEventType.rightMouseDown.rawValue, CGEventType.scrollWheel.rawValue]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << CGEventMask($1)) }
        port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, me in
                let tap = Unmanaged<PencilTap>.fromOpaque(me!).takeUnretainedValue()
                return tap.take(type, event) ? nil : Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque())
        guard let port else { return false }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        CGEvent.tapEnable(tap: port, enable: enabled)
        return true
    }

    /// True when the event was the Pencil's and is used up.
    func take(_ type: CGEventType, _ e: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let port, enabled { CGEvent.tapEnable(tap: port, enable: true) }
            return false
        }
        if e.getIntegerValueField(.eventSourceUserData) == PencilTap.ours { return false }
        let p = NSPoint(x: e.location.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - e.location.y)
        let kind = type == .scrollWheel ? 0 : e.getIntegerValueField(.mouseEventSubtype)
        if type == .mouseMoved, kind == Int64(NSEvent.EventSubtype.tabletProximity.rawValue) { return false }
        guard kind == Int64(NSEvent.EventSubtype.tabletPoint.rawValue) else { return other(type, e, p) }
        if type == .mouseMoved { return false }
        if type == .leftMouseDown { Front.take() }
        if type == .leftMouseDown { canvas = target(p) }
        guard let canvas else { return false }
        canvas.pencil(type, at: p, pressure: CGFloat(e.getDoubleValueField(.mouseEventPressure)),
                      shift: e.flags.contains(.maskShift))
        if type == .leftMouseUp {
            self.canvas = nil
        }
        return true
    }

    /// A finger or the trackpad. The app underneath gets the front back first, so that a click there works
    /// straight away instead of only bringing that app forward.
    private func other(_ type: CGEventType, _ e: CGEvent, _ p: NSPoint) -> Bool {
        if held != nil, type == .leftMouseDragged || type == .leftMouseUp || type == .leftMouseDown {
            if let copy = e.copy() { held?.append(copy) }
            return true
        }
        if State.shared.pointerDraws { return draw(type, e, p) }
        let moved = type != .mouseMoved || e.getIntegerValueField(.mouseEventDeltaX) != 0 || e.getIntegerValueField(.mouseEventDeltaY) != 0
        let cleared = moved && pointerUsed()
        switch type {
        case .leftMouseDown:
            guard target(p) != nil else { return false }
            let gave = Front.giveBack()
            guard gave || cleared, let copy = e.copy() else { return false }
            held = [copy]
            release(tries: 15, after: cleared ? 0.05 : 0.02)
            return true
        case .mouseMoved:
            if moved { Front.giveBack() }
        case .rightMouseDown, .scrollWheel:
            Front.giveBack()
        default:
            break
        }
        return false
    }

    /// The pointer, while it draws and fingers don't.
    private func draw(_ type: CGEventType, _ e: CGEvent, _ p: NSPoint) -> Bool {
        switch type {
        case .leftMouseDown, .leftMouseDragged, .leftMouseUp:
            if type == .leftMouseDown { canvas = target(p) }
            guard let canvas else { return false }
            canvas.pencil(type, at: p, pressure: nil, shift: e.flags.contains(.maskShift))
            if type == .leftMouseUp { self.canvas = nil }
            return true
        case .mouseMoved:
            // The app underneath would change the cursor. The first move off the toolbar goes through, so its buttons see it leave.
            let over = target(p), was = overCanvas
            overCanvas = over != nil
            over?.hover(screen: p)
            return over != nil && was
        default:
            Front.giveBack()
            return false
        }
    }

    /// Lets the held click go once Doodle is no longer in front, or after 0.3 seconds at most.
    private func release(tries: Int, after wait: Double = 0.02) {
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [self] in
            if Front.ours, tries > 1 { return release(tries: tries - 1) }
            let events = held ?? []
            held = nil
            for event in events {
                event.setIntegerValueField(.eventSourceUserData, value: PencilTap.ours)
                event.post(tap: .cgSessionEventTap)
            }
        }
    }
}
