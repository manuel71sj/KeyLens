import Foundation

/// A single menu item shortcut collected from an application's menu bar.
struct ShortcutItem: Identifiable {
    let id = UUID()
    let title: String
    let shortcut: String
}

/// A top-level menu category containing collected shortcuts.
struct ShortcutGroup: Identifiable {
    let id = UUID()
    let title: String
    let items: [ShortcutItem]
}
