import Foundation

/// Normalized modifier flags for a keyboard shortcut.
nonisolated struct ShortcutModifiers: OptionSet, Hashable, Sendable {
    let rawValue: UInt8

    static let control = ShortcutModifiers(rawValue: 1 << 0)
    static let option  = ShortcutModifiers(rawValue: 1 << 1)
    static let shift   = ShortcutModifiers(rawValue: 1 << 2)
    static let command = ShortcutModifiers(rawValue: 1 << 3)

    static let orderedChips: [(modifier: ShortcutModifiers, symbol: String, label: String)] = [
        (.control, "⌃", "Control"),
        (.option, "⌥", "Option"),
        (.shift, "⇧", "Shift"),
        (.command, "⌘", "Command"),
    ]

    var symbolString: String {
        var result = ""
        if contains(.control) { result += "⌃" }
        if contains(.option) { result += "⌥" }
        if contains(.shift) { result += "⇧" }
        if contains(.command) { result += "⌘" }
        return result
    }
}

/// Normalized modifier+key pair for conflict lookup and keyboard slot analysis.
nonisolated struct ShortcutCombo: Hashable, Sendable {
    let modifiers: ShortcutModifiers
    let keyLabel: String

    init(modifiers: ShortcutModifiers, keyLabel: String) {
        self.modifiers = modifiers
        self.keyLabel = keyLabel.uppercased()
    }
}

/// Filtering options applied alongside the text query in `ShortcutFilter`.
nonisolated struct FilterOptions: Sendable {
    var availableOnly: Bool = false
    var requiredModifiers: ShortcutModifiers = []
    var hiddenKeys: Set<String> = []
}

/// Origin of a shortcut item shown in the HUD.
nonisolated enum ShortcutSource: Hashable, Sendable {
    case menuBar
    case localKeymap(appLabel: String)
    case customExtension
}

/// A single shortcut collected from an application's menu bar or local keymap.
nonisolated struct ShortcutItem: Identifiable, Equatable, Sendable {
    let id: UUID
    let title: String
    let path: [String]
    let shortcut: String
    let modifiers: ShortcutModifiers
    let keyLabel: String
    let isEnabled: Bool
    let conflictDescription: String?
    let source: ShortcutSource

    init(
        id: UUID = UUID(),
        title: String,
        path: [String] = [],
        shortcut: String,
        modifiers: ShortcutModifiers? = nil,
        keyLabel: String? = nil,
        isEnabled: Bool = true,
        conflictDescription: String? = nil,
        source: ShortcutSource = .menuBar
    ) {
        let parsed = ShortcutFormatter.parseShortcut(shortcut)
        self.id = id
        self.title = title
        self.path = path
        self.shortcut = shortcut
        self.modifiers = modifiers ?? parsed.modifiers
        self.keyLabel = keyLabel ?? parsed.keyLabel
        self.isEnabled = isEnabled
        self.conflictDescription = conflictDescription
        self.source = source
    }

    var normalizedCombo: ShortcutCombo {
        ShortcutCombo(modifiers: modifiers, keyLabel: keyLabel)
    }

    func withConflict(_ description: String?) -> ShortcutItem {
        ShortcutItem(
            id: id,
            title: title,
            path: path,
            shortcut: shortcut,
            modifiers: modifiers,
            keyLabel: keyLabel,
            isEnabled: isEnabled,
            conflictDescription: description,
            source: source
        )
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

    /// Stable identifier across refreshes for preference storage (pin/hide/counts).
    var stableKey: String {
        fullPath
    }
}

/// A top-level menu category containing collected shortcuts.
nonisolated struct ShortcutGroup: Identifiable, Sendable {
    let id: UUID
    let title: String
    let items: [ShortcutItem]

    init(id: UUID = UUID(), title: String, items: [ShortcutItem]) {
        self.id = id
        self.title = title
        self.items = items
    }

    var source: ShortcutSource {
        items.first?.source ?? .menuBar
    }
}
