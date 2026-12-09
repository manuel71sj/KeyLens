import Foundation

/// A single menu item shortcut collected from an application's menu bar.
nonisolated struct ShortcutItem: Identifiable {
    let id = UUID()
    let title: String
    let path: [String]
    let shortcut: String

    init(title: String, path: [String] = [], shortcut: String) {
        self.title = title
        self.path = path
        self.shortcut = shortcut
    }

    /// Submenu path beneath the top-level menu category (excluding the category title itself).
    var submenuPath: String {
        guard path.count > 1 else { return "" }
        return path.dropFirst().joined(separator: " > ")
    }

    /// Full menu path including category, intermediate submenus, and item title.
    var fullPath: String {
        (path + [title]).joined(separator: " > ")
    }
}

/// A top-level menu category containing collected shortcuts.
nonisolated struct ShortcutGroup: Identifiable {
    let id = UUID()
    let title: String
    let items: [ShortcutItem]
}
