import AppKit

enum Tool: String, CaseIterable {
    case cursor, pen, marker, eraser, line, arrow, rect, oval, text, sticker, number, spotlight, laser, move
}

enum Board: Int { case none, white, dark }

extension Notification.Name {
    static let stateChanged = Notification.Name("DoodleStateChanged")
}

func hex(_ v: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
            blue: CGFloat(v & 0xFF) / 255, alpha: 1)
}

/// What the toolbar has picked. Everything that draws reads from here.
final class State {
    static let shared = State()
    static var persist = true

    static let colors: [NSColor] = [
        hex(0xFF4D5E), hex(0xFF9433), hex(0xFFD23F), hex(0x3DD68C), hex(0x3B9EFF),
        hex(0xA66BFF), hex(0xFF7AC0), hex(0x1F1F24), hex(0xFFFFFF),
    ]
    static let stickers = ["⭐️", "❤️", "✅", "❌", "👍", "😀", "🎉", "👀", "🔥", "💡", "❓", "❗️"]

    var tool: Tool = .pen {
        didSet {
            if tool != .cursor { lastTool = tool }
            post()
        }
    }
    private(set) var lastTool: Tool = .pen
    var colorIndex: Int { didSet { save("color", colorIndex) } }
    var sizeIndex: Int { didSet { save("size", sizeIndex) } }
    var sticker: String { didSet { save("sticker", sticker) } }
    var fade = false { didSet { post() } }
    var board: Board = .none { didSet { post() } }

    private init() {
        let d = UserDefaults.standard
        colorIndex = min(max(d.integer(forKey: "color"), 0), State.colors.count - 1)
        sizeIndex = d.object(forKey: "size") == nil ? 1 : min(max(d.integer(forKey: "size"), 0), 2)
        sticker = d.string(forKey: "sticker") ?? State.stickers[0]
    }

    var color: NSColor { State.colors[colorIndex] }
    var penWidth: CGFloat { [3, 6, 11][sizeIndex] }
    var markerWidth: CGFloat { [14, 22, 34][sizeIndex] }
    var fontSize: CGFloat { [22, 34, 56][sizeIndex] }
    var stickerSize: CGFloat { [40, 64, 104][sizeIndex] }
    var badgeSize: CGFloat { [28, 38, 54][sizeIndex] }

    private func save(_ key: String, _ value: Any) {
        if State.persist { UserDefaults.standard.set(value, forKey: key) }
        post()
    }

    private func post() {
        NotificationCenter.default.post(name: .stateChanged, object: nil)
    }
}
