import Foundation

/// Classification of a single ANSI key under a selected modifier combination.
nonisolated enum KeySlotStatus: Equatable, Sendable {
    case free
    case occupied(items: [ShortcutItem])
    case systemConflict(description: String, items: [ShortcutItem])
}

/// Pure analyzer for ANSI keyboard slot occupancy, system conflicts, and reverse lookup.
nonisolated enum KeyboardSlotAnalyzer {
    static let ansiRows: [[String]] = [
        ["`", "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "="],
        ["Q", "W", "E", "R", "T", "Y", "U", "I", "O", "P", "[", "]", "\\"],
        ["A", "S", "D", "F", "G", "H", "J", "K", "L", ";", "'"],
        ["Z", "X", "C", "V", "B", "N", "M", ",", ".", "/"],
        ["Space"],
    ]

    static let allANSIKeys: [String] = ansiRows.flatMap { $0 }

    static func analyze(
        groups: [ShortcutGroup],
        modifiers: ShortcutModifiers,
        systemShortcuts: [ShortcutCombo: String] = [:]
    ) -> [String: KeySlotStatus] {
        let allItems = groups.flatMap(\.items)
        var itemsByUpperKey: [String: [ShortcutItem]] = [:]
        for item in allItems where item.modifiers == modifiers {
            itemsByUpperKey[item.keyLabel.uppercased(), default: []].append(item)
        }

        var result: [String: KeySlotStatus] = [:]
        result.reserveCapacity(allANSIKeys.count)

        for key in allANSIKeys {
            let normalized = key.uppercased()
            let matched = itemsByUpperKey[normalized] ?? []
            let combo = ShortcutCombo(modifiers: modifiers, keyLabel: key)
            let systemConflict = systemShortcuts[combo] ?? matched.compactMap(\.conflictDescription).first

            if let systemConflict {
                result[key] = .systemConflict(description: systemConflict, items: matched)
            } else if !matched.isEmpty {
                result[key] = .occupied(items: matched)
            } else {
                result[key] = .free
            }
        }
        return result
    }

    static func reverseLookup(keyLabel: String, in groups: [ShortcutGroup]) -> [ShortcutItem] {
        let target = keyLabel.uppercased()
        return groups
            .flatMap(\.items)
            .filter { $0.keyLabel.uppercased() == target }
    }
}
