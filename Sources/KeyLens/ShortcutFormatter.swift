import ApplicationServices
import Carbon.HIToolbox

/// Formats Accessibility menu shortcut attributes into human-readable symbol strings.
nonisolated enum ShortcutFormatter {
    private static let glyphMap: [Int: String] = [
        kMenuReturnGlyph: "↩",
        kMenuEnterGlyph: "⌤",
        kMenuTabRightGlyph: "⇥",
        kMenuSpaceGlyph: "Space",
        kMenuDeleteLeftGlyph: "⌫",
        kMenuDeleteRightGlyph: "⌦",
        kMenuEscapeGlyph: "⎋",
        kMenuNorthwestArrowGlyph: "↖",
        kMenuSoutheastArrowGlyph: "↘",
        kMenuPageUpGlyph: "⇞",
        kMenuPageDownGlyph: "⇟",
        kMenuLeftArrowGlyph: "←",
        kMenuRightArrowGlyph: "→",
        kMenuUpArrowGlyph: "↑",
        kMenuDownArrowGlyph: "↓",
        kMenuF1Glyph: "F1",
        kMenuF2Glyph: "F2",
        kMenuF3Glyph: "F3",
        kMenuF4Glyph: "F4",
        kMenuF5Glyph: "F5",
        kMenuF6Glyph: "F6",
        kMenuF7Glyph: "F7",
        kMenuF8Glyph: "F8",
        kMenuF9Glyph: "F9",
        kMenuF10Glyph: "F10",
        kMenuF11Glyph: "F11",
        kMenuF12Glyph: "F12",
        kMenuF13Glyph: "F13",
        kMenuF14Glyph: "F14",
        kMenuF15Glyph: "F15",
        kMenuF16Glyph: "F16",
        kMenuF17Glyph: "F17",
        kMenuF18Glyph: "F18",
        kMenuF19Glyph: "F19",
    ]

    private static let virtualKeyMap: [Int: String] = [
        kVK_Return: "↩",
        kVK_ANSI_KeypadEnter: "⌤",
        kVK_Tab: "⇥",
        kVK_Space: "Space",
        kVK_Delete: "⌫",
        kVK_ForwardDelete: "⌦",
        kVK_Escape: "⎋",
        kVK_Home: "↖",
        kVK_End: "↘",
        kVK_PageUp: "⇞",
        kVK_PageDown: "⇟",
        kVK_LeftArrow: "←",
        kVK_RightArrow: "→",
        kVK_UpArrow: "↑",
        kVK_DownArrow: "↓",
        kVK_F1: "F1",
        kVK_F2: "F2",
        kVK_F3: "F3",
        kVK_F4: "F4",
        kVK_F5: "F5",
        kVK_F6: "F6",
        kVK_F7: "F7",
        kVK_F8: "F8",
        kVK_F9: "F9",
        kVK_F10: "F10",
        kVK_F11: "F11",
        kVK_F12: "F12",
        kVK_F13: "F13",
        kVK_F14: "F14",
        kVK_F15: "F15",
        kVK_F16: "F16",
        kVK_F17: "F17",
        kVK_F18: "F18",
        kVK_F19: "F19",
    ]

    private static let specialCharMap: [String: String] = [
        " ": "Space",
        "\t": "⇥",
        "\r": "↩",
        "\n": "↩",
        "\u{1B}": "⎋",
        "\u{08}": "⌫",
        "\u{7F}": "⌫",
    ]

    /// Parses `AXMenuItemModifiers` bitmask values into `ShortcutModifiers`.
    static func parseModifiers(_ rawModifiers: Int) -> ShortcutModifiers {
        let modifiers = AXMenuItemModifiers(rawValue: UInt32(truncatingIfNeeded: rawModifiers))
        var result: ShortcutModifiers = []
        if modifiers.contains(.control) { result.insert(.control) }
        if modifiers.contains(.option) { result.insert(.option) }
        if modifiers.contains(.shift) { result.insert(.shift) }
        if !modifiers.contains(.noCommand) { result.insert(.command) }
        return result
    }

    /// Formats `AXMenuItemModifiers` bitmask values into `⌃⌥⇧⌘` order.
    static func formatModifiers(_ rawModifiers: Int) -> String {
        parseModifiers(rawModifiers).symbolString
    }

    /// Splits a formatted shortcut string (e.g. `⇧⌘T`) into normalized modifiers and key label.
    static func parseShortcut(_ shortcut: String) -> (modifiers: ShortcutModifiers, keyLabel: String) {
        var modifiers: ShortcutModifiers = []
        var remainder = ""
        for ch in shortcut {
            switch ch {
            case "⌃": modifiers.insert(.control)
            case "⌥": modifiers.insert(.option)
            case "⇧": modifiers.insert(.shift)
            case "⌘": modifiers.insert(.command)
            default: remainder.append(ch)
            }
        }
        return (modifiers, remainder)
    }

    /// Formats the key component of a shortcut from glyph, virtual key code, or character attributes.
    static func formatKey(char: String?, virtualKey: Int?, glyph: Int?) -> String? {
        if let glyph, glyph != kMenuNullGlyph, let mapped = glyphMap[glyph] {
            return mapped
        }

        if let virtualKey, let mapped = virtualKeyMap[virtualKey] {
            return mapped
        }

        guard let char, !char.isEmpty else {
            return nil
        }

        if let mapped = specialCharMap[char] {
            return mapped
        }

        let visibleScalars = char.unicodeScalars.filter { !isIgnoredScalar($0) }
        guard !visibleScalars.isEmpty else {
            return nil
        }

        var result = ""
        result.unicodeScalars.reserveCapacity(visibleScalars.count)
        for scalar in visibleScalars {
            if (0x61...0x7A).contains(scalar.value),
               let upper = UnicodeScalar(scalar.value - 32) {
                result.unicodeScalars.append(upper)
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
        return result
    }

    /// Combines modifier symbols and the formatted key into a display shortcut string and components.
    static func formatDetailed(
        modifiers: Int,
        char: String?,
        virtualKey: Int?,
        glyph: Int?
    ) -> (shortcut: String, modifiers: ShortcutModifiers, keyLabel: String)? {
        guard let key = formatKey(char: char, virtualKey: virtualKey, glyph: glyph) else {
            return nil
        }
        let parsedModifiers = parseModifiers(modifiers)
        return (parsedModifiers.symbolString + key, parsedModifiers, key)
    }

    /// Combines modifier symbols and the formatted key into a display shortcut string.
    static func format(
        modifiers: Int,
        char: String?,
        virtualKey: Int?,
        glyph: Int?
    ) -> String? {
        formatDetailed(modifiers: modifiers, char: char, virtualKey: virtualKey, glyph: glyph)?.shortcut
    }

    private static func isIgnoredScalar(_ scalar: UnicodeScalar) -> Bool {
        let value = scalar.value
        let isControl = value < 0x20 || (0x7F...0x9F).contains(value)
        let isPUA = (0xF700...0xF8FF).contains(value)
        return isControl || isPUA
    }
}
