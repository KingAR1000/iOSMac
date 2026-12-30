import Foundation

/// A shortcut for the running Mac, as the Linux key codes its keyboard takes (Keys in Input.swift). Named keys, not
/// characters, so they work whatever the Mac's keyboard layout is, apart from the letters'.
struct MacShortcut: Identifiable, Hashable {
    let title: String
    let symbol: String
    let keys: [UInt16] // held in this order, let go in the other

    var id: String { title }

    private static let command: UInt16 = 125, shift: UInt16 = 42, option: UInt16 = 56, control: UInt16 = 29

    struct Group: Identifiable {
        let title: String
        let shortcuts: [MacShortcut]
        var id: String { title }
    }

    static let groups: [Group] = [
        Group(title: "Get around", shortcuts: [
            MacShortcut(title: "Spotlight", symbol: "magnifyingglass", keys: [command, 57]),
            MacShortcut(title: "Mission Control", symbol: "rectangle.3.group", keys: [control, 103]),
            MacShortcut(title: "App Windows", symbol: "macwindow.on.rectangle", keys: [control, 108]),
            MacShortcut(title: "Previous App", symbol: "arrow.left.arrow.right", keys: [command, 15]),
            MacShortcut(title: "Show Desktop", symbol: "menubar.dock.rectangle", keys: [87]),
            MacShortcut(title: "Space on the Left", symbol: "arrow.left.square", keys: [control, 105]),
            MacShortcut(title: "Space on the Right", symbol: "arrow.right.square", keys: [control, 106]),
        ]),
        Group(title: "Window", shortcuts: [
            MacShortcut(title: "Full Screen", symbol: "arrow.up.left.and.arrow.down.right", keys: [control, command, 33]),
            MacShortcut(title: "Minimize", symbol: "minus.rectangle", keys: [command, 50]),
            MacShortcut(title: "Close Window", symbol: "xmark.rectangle", keys: [command, 17]),
            MacShortcut(title: "Quit App", symbol: "xmark.app", keys: [command, 16]),
        ]),
        Group(title: "Mac", shortcuts: [
            MacShortcut(title: "Force Quit…", symbol: "exclamationmark.octagon", keys: [command, option, 1]),
            MacShortcut(title: "Lock Screen", symbol: "lock", keys: [control, command, 16]),
        ]),
    ]
}

/// The keys above the on-screen keyboard, in pages the fn key turns.
enum KeyRowPage: Int, CaseIterable {
    case modifiers, functions1, functions2, navigation

    var next: KeyRowPage { KeyRowPage(rawValue: rawValue + 1) ?? .modifiers }

    struct Key: Identifiable {
        let label: String
        let code: UInt16 // Linux's
        var id: UInt16 { code }
    }

    /// The first page's come from ModifierRow itself.
    var keys: [Key] {
        switch self {
        case .modifiers: return []
        case .functions1: return (1...6).map { Key(label: "F\($0)", code: Self.function($0)) }
        case .functions2: return (7...12).map { Key(label: "F\($0)", code: Self.function($0)) }
        case .navigation: return [Key(label: "⌦", code: 111), Key(label: "home", code: 102), Key(label: "end", code: 107),
                                    Key(label: "pg↑", code: 104), Key(label: "pg↓", code: 109)]
        }
    }

    static func function(_ n: Int) -> UInt16 { n <= 10 ? UInt16(58 + n) : UInt16(76 + n) }
}
