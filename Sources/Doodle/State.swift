import AppKit

enum Tool: String, CaseIterable {
    case cursor, pen, marker, eraser, line, arrow, rect, oval, text, sticker, number, spotlight, laser, move
}

/// constant keeps one width. pressure follows the Pencil. brush does too, with thin ends, and thins as it speeds up.
enum PenKind: Int, CaseIterable { case constant, pressure, brush }
enum MarkerKind: Int, CaseIterable { case round, chisel, straight }
/// whole takes out everything it touches. rub only takes the part it passes over.
enum EraserKind: Int, CaseIterable { case whole, rub }
enum LaserKind: Int, CaseIterable { case trail, dot }
enum Dash: Int, CaseIterable { case solid, dashed, dotted }
enum Fill: Int, CaseIterable { case none, tint, solid }
enum Face: Int, CaseIterable { case rounded, serif, mono }

enum Board: Int { case none, white, dark }

extension Notification.Name {
    static let stateChanged = Notification.Name("DoodleStateChanged")
    static let strokeEnded = Notification.Name("DoodleStrokeEnded")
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
            if tool != .cursor, tool != .eraser { beforeEraser = tool }
            post()
        }
    }
    private(set) var lastTool: Tool = .pen
    private var beforeEraser: Tool = .pen
    var colorIndex: Int {
        didSet {
            // A colour picked elsewhere that is also a preset puts that preset in use.
            if !presetInUse, let i = presets.firstIndex(of: colorIndex) { preset = i }
            save("color", colorIndex)
        }
    }
    /// Three colours kept to hand in the small toolbar.
    private(set) var presets: [Int] { didSet { save("presets", presets) } }
    private(set) var preset: Int { didSet { save("preset", preset) } }
    var sticker: String { didSet { save("sticker", sticker) } }
    var fade = false { didSet { post() } }
    var board: Board = .none { didSet { post() } }

    private init() {
        let d = UserDefaults.standard
        colorIndex = min(max(d.integer(forKey: "color"), 0), State.colors.count - 1)
        var three = (d.array(forKey: "presets") as? [Int] ?? []).filter { State.colors.indices.contains($0) }
        if three.count != 3 {
            three = [0, 4, 7]
            if !three.contains(colorIndex) { three[0] = colorIndex }
        }
        presets = three
        preset = min(max(d.object(forKey: "preset") as? Int ?? three.firstIndex(of: colorIndex) ?? 0, 0), 2)
        sticker = d.string(forKey: "sticker") ?? State.stickers[0]
    }

    /// Pencil double tap: to the eraser, and from it back to whatever was used before it.
    func toggleEraser() { tool = tool == .eraser ? beforeEraser : .eraser }

    var presetInUse: Bool { presets[preset] == colorIndex }

    func usePreset(_ i: Int) {
        preset = i
        colorIndex = presets[i]
    }

    /// Changes the colour of the preset in use.
    func setPreset(_ color: Int) {
        presets[preset] = color
        colorIndex = color
    }

    var color: NSColor { State.colors[colorIndex] }

    // MARK: Options

    private var options: [String: Int] = [:]

    /// A tool's setting: the one picked, or the one kept from last time.
    private func option(_ key: String, _ usual: Int) -> Int {
        options[key] ?? (State.persist ? UserDefaults.standard.object(forKey: key) as? Int : nil) ?? usual
    }

    private func setOption(_ key: String, _ value: Int) {
        options[key] = value
        save(key, value)
    }

    private func kind<K: RawRepresentable>(_ key: String, _ usual: K) -> K where K.RawValue == Int {
        K(rawValue: option(key, usual.rawValue)) ?? usual
    }

    /// The Pencil always draws. Fingers and the pointer draw unless they are left to the Mac.
    var touchDraws: Bool {
        get { option("touchDraws", othersDraw) == 1 }
        set { setOption("touchDraws", newValue ? 1 : 0) }
    }
    var pointerDraws: Bool {
        get { option("pointerDraws", othersDraw) == 1 }
        set { setOption("pointerDraws", newValue ? 1 : 0) }
    }
    /// Before there were two settings there was one for both.
    private var othersDraw: Int { State.persist && UserDefaults.standard.bool(forKey: "pencilOnly") ? 0 : 1 }

    var penKind: PenKind { get { kind("penKind", .pressure) } set { setOption("penKind", newValue.rawValue) } }
    var markerKind: MarkerKind { get { kind("markerKind", .round) } set { setOption("markerKind", newValue.rawValue) } }
    var eraserKind: EraserKind { get { kind("eraserKind", .whole) } set { setOption("eraserKind", newValue.rawValue) } }
    var laserKind: LaserKind { get { kind("laserKind", .trail) } set { setOption("laserKind", newValue.rawValue) } }
    var laserFade: Int { get { min(max(option("laserFade", 1), 0), 2) } set { setOption("laserFade", newValue) } }
    var dash: Dash { get { kind("dash", .solid) } set { setOption("dash", newValue.rawValue) } }
    var twoHeads: Bool { get { option("twoHeads", 0) == 1 } set { setOption("twoHeads", newValue ? 1 : 0) } }
    var fill: Fill { get { kind("fill", .none) } set { setOption("fill", newValue.rawValue) } }
    var face: Face { get { kind("face", .rounded) } set { setOption("face", newValue.rawValue) } }
    var boxed: Bool { get { option("boxed", 0) == 1 } set { setOption("boxed", newValue ? 1 : 0) } }
    var letters: Bool { get { option("letters", 0) == 1 } set { setOption("letters", newValue ? 1 : 0) } }
    var spotOval: Bool { get { option("spotOval", 0) == 1 } set { setOption("spotOval", newValue ? 1 : 0) } }
    var dim: Int { get { min(max(option("dim", 1), 0), 2) } set { setOption("dim", newValue) } }

    /// Every tool remembers its own size, from 0 to 4. The shapes share one.
    private func sizeKey(_ t: Tool) -> String {
        switch t {
        case .line, .arrow, .rect, .oval: return "shapeSize"
        default: return t.rawValue + "Size"
        }
    }
    func size(_ t: Tool) -> Int { min(max(option(sizeKey(t), 2), 0), 4) }
    func setSize(_ t: Tool, _ i: Int) { setOption(sizeKey(t), i) }

    var penWidth: CGFloat { [2, 3, 6, 11, 18][size(.pen)] }
    var markerWidth: CGFloat { [8, 14, 22, 34, 50][size(.marker)] }
    var lineWidth: CGFloat { [2, 3, 6, 11, 18][size(.line)] }
    var eraserWidth: CGFloat { [6, 11, 18, 36, 72][size(.eraser)] }
    var laserRadius: CGFloat { [2, 3, 4.6, 7.5, 12][size(.laser)] }
    var laserLife: Double { [0.4, 0.8, 2.5][laserFade] }
    var fontSize: CGFloat { [15, 22, 34, 56, 84][size(.text)] }
    var stickerSize: CGFloat { [26, 40, 64, 104, 150][size(.sticker)] }
    var badgeSize: CGFloat { [20, 28, 38, 54, 76][size(.number)] }
    var dimness: CGFloat { [0.38, 0.62, 0.85][dim] }

    private func save(_ key: String, _ value: Any) {
        if State.persist { UserDefaults.standard.set(value, forKey: key) }
        post()
    }

    private func post() {
        NotificationCenter.default.post(name: .stateChanged, object: nil)
    }
}
