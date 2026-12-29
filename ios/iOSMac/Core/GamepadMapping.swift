import Foundation

/// How a game controller works the Mac: the left stick is the pointer (or W A S D), the right stick scrolls (or looks).
enum GamepadMode: String, CaseIterable, Identifiable {
    case off, pointer, game
    static let key = "iosmac.gamepad.mode"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .off: return "Off"
        case .pointer: return "Pointer"
        case .game: return "Game"
        }
    }
}

enum GamepadMapping {
    enum Control: String, CaseIterable {
        case a, b, x, y, l1, r1, l2, r2, up, down, left, right, menu, options, l3, r3
    }
    enum Action: Equatable { case mouse(Int32), key(UInt16) }

    /// What a button does. Codes are Linux key codes.
    static func action(_ c: Control, mode: GamepadMode) -> Action? {
        guard mode != .off else { return nil }
        switch c { // the same in both
        case .up: return .key(103)
        case .down: return .key(108)
        case .left: return .key(105)
        case .right: return .key(106)
        case .menu: return .key(1)      // esc
        case .r2: return .mouse(0)
        case .l2: return .mouse(1)
        default: break
        }
        if mode == .pointer {
            switch c {
            case .a: return .mouse(0)
            case .b: return .mouse(1)
            case .x: return .key(57)    // space
            case .y: return .key(28)    // return
            case .l1: return .key(56)   // option
            case .r1: return .key(125)  // command
            case .options: return .key(15)
            case .l3: return .key(42)
            case .r3: return .mouse(2)
            default: return nil
            }
        }
        switch c {
        case .a: return .key(57)        // space: jump
        case .b: return .key(29)        // control: crouch
        case .x: return .key(19)        // R: reload
        case .y: return .key(33)        // F: use
        case .l1: return .key(16)       // Q
        case .r1: return .key(18)       // E
        case .options: return .key(15)  // tab
        case .l3: return .key(42)       // shift: run
        case .r3: return .key(46)       // C
        default: return nil
        }
    }

    /// W A S D for a stick, as Linux key codes.
    static func walkKeys(x: Float, y: Float) -> Set<UInt16> {
        var keys = Set<UInt16>()
        if y > 0.4 { keys.insert(17) }
        if y < -0.4 { keys.insert(31) }
        if x < -0.4 { keys.insert(30) }
        if x > 0.4 { keys.insert(32) }
        return keys
    }

    /// A stick's push as a speed, 0 inside the dead zone and growing with its square, in the stick's direction. NaN is rest.
    static func speed(x: Float, y: Float, full: Float, deadZone: Float = 0.12) -> (x: Float, y: Float) {
        let length = (x * x + y * y).squareRoot()
        guard length.isFinite, length > deadZone else { return (0, 0) }
        let push = min((length - deadZone) / (1 - deadZone), 1)
        let scale = push * push * full / length
        return (x * scale, y * scale)
    }
}

/// Whole steps out of small moves: what doesn't make one yet waits for the next.
struct StepAccumulator {
    private var x: Float = 0, y: Float = 0
    mutating func add(_ dx: Float, _ dy: Float) -> (x: Int32, y: Int32) {
        guard dx.isFinite, dy.isFinite else { return (0, 0) }
        x += dx
        y += dy
        let wholeX = x.rounded(.towardZero), wholeY = y.rounded(.towardZero)
        x -= wholeX
        y -= wholeY
        return (Int32(max(min(wholeX, 4000), -4000)), Int32(max(min(wholeY, 4000), -4000)))
    }
    mutating func reset() { x = 0; y = 0 }
}
