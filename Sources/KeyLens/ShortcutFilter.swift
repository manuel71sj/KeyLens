import Foundation

/// Filters categorized shortcuts by menu title, menu path, and shortcut symbols or aliases.
nonisolated enum ShortcutFilter {
    private static let aliasToSymbols: [String: [String]] = [
        "cmd": ["⌘"],
        "command": ["⌘"],
        "shift": ["⇧"],
        "opt": ["⌥"],
        "option": ["⌥"],
        "alt": ["⌥"],
        "ctrl": ["⌃"],
        "control": ["⌃"],
        "return": ["↩"],
        "enter": ["↩", "⌤"],
        "tab": ["⇥"],
        "delete": ["⌫"],
        "backspace": ["⌫"],
        "forwarddelete": ["⌦"],
        "del": ["⌦"],
        "esc": ["⎋"],
        "escape": ["⎋"],
    ]

    static func filter(_ groups: [ShortcutGroup], query: String) -> [ShortcutGroup] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return groups }

        let tokens = trimmed
            .split(whereSeparator: { $0.isWhitespace })
            .map { String($0) }

        return groups.compactMap { group in
            let matchedItems = group.items.filter { item in
                matchesMenuText(item, groupTitle: group.title, tokens: tokens)
                    || matchesShortcut(item.shortcut, trimmedQuery: trimmed, tokens: tokens)
            }
            guard !matchedItems.isEmpty else { return nil }
            return ShortcutGroup(title: group.title, items: matchedItems)
        }
    }

    private static func matchesMenuText(
        _ item: ShortcutItem,
        groupTitle: String,
        tokens: [String]
    ) -> Bool {
        let text = "\(groupTitle) \(item.fullPath)"
        return tokens.allSatisfy { token in
            text.localizedCaseInsensitiveContains(token)
        }
    }

    private static func matchesShortcut(
        _ shortcut: String,
        trimmedQuery: String,
        tokens: [String]
    ) -> Bool {
        if shortcut.localizedCaseInsensitiveContains(trimmedQuery) {
            return true
        }

        return tokens.allSatisfy { token in
            let candidates = aliasToSymbols[token.lowercased()] ?? [token]
            return candidates.contains { shortcut.localizedCaseInsensitiveContains($0) }
        }
    }
}
