import AppKit

/// One finger on the iPad's screen. From macOS 27, Sidecar sends touches only to gesture recognisers, apart from the
/// mouse and the Pencil. A second finger calls the first one off.
final class Finger: NSGestureRecognizer, NSGestureRecognizerDelegate {
    enum Phase { case down, move, up, cancel }

    private let act: (Phase, NSPoint) -> Bool  // a place in the view; on the way down, false turns the finger away
    private var id: AnyObject?
    private var last = NSPoint.zero

    init(on view: NSView, _ act: @escaping (Phase, NSPoint) -> Bool) {
        self.act = act
        super.init(target: nil, action: nil)
        allowedTouchTypes = .direct
        delegate = self
        view.addGestureRecognizer(self)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func location(in view: NSView?) -> NSPoint { self.view?.convert(last, to: view) ?? last }

    /// The mouse and the Pencil go to the view itself.
    func gestureRecognizer(_ g: NSGestureRecognizer, shouldAttemptToRecognizeWith event: NSEvent) -> Bool { false }

    private func mine(_ e: NSEvent, _ phase: NSTouch.Phase) -> NSTouch? {
        guard let view, let id else { return nil }
        return e.touches(matching: phase, in: view).first { $0.identity.isEqual(id) }
    }

    override func touchesBegan(with e: NSEvent) {
        guard let view, let t = e.touches(matching: .began, in: view).first else { return }
        guard id == nil else { return drop() }
        last = t.location(in: view)
        guard act(.down, last) else {
            state = .failed
            return
        }
        id = t.identity as AnyObject
        state = .began
    }

    override func touchesMoved(with e: NSEvent) {
        guard let t = mine(e, .moved) else { return }
        last = t.location(in: view)
        _ = act(.move, last)
        state = .changed
    }

    override func touchesEnded(with e: NSEvent) {
        guard let t = mine(e, .ended) else { return }
        last = t.location(in: view)
        id = nil
        _ = act(.up, last)
        state = .ended
    }

    override func touchesCancelled(with e: NSEvent) { drop() }

    override func reset() {
        super.reset()
        id = nil
    }

    func drop() {
        guard id != nil else { return }
        id = nil
        _ = act(.cancel, last)
        state = .cancelled
    }
}
