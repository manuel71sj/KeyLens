import ApplicationServices
import Carbon.HIToolbox
import Testing
@testable import KeyLens

struct ShortcutFormatterTests {
    struct KeyCase: Sendable {
        let modifiers: Int
        let char: String?
        let virtualKey: Int?
        let glyph: Int?
        let expected: String
    }

    @Test(arguments: [
        (0, "⌘"),
        (Int(AXMenuItemModifiers.shift.rawValue), "⇧⌘"),
        (Int(AXMenuItemModifiers.option.rawValue), "⌥⌘"),
        (Int(AXMenuItemModifiers.control.rawValue), "⌃⌘"),
        (
            Int(AXMenuItemModifiers.control.rawValue | AXMenuItemModifiers.option.rawValue | AXMenuItemModifiers.shift.rawValue),
            "⌃⌥⇧⌘"
        ),
        (Int(AXMenuItemModifiers.noCommand.rawValue), ""),
        (
            Int(AXMenuItemModifiers.noCommand.rawValue | AXMenuItemModifiers.control.rawValue),
            "⌃"
        ),
    ])
    func modifierBitmasks(rawModifiers: Int, expected: String) {
        #expect(ShortcutFormatter.formatModifiers(rawModifiers) == expected)
    }

    @Test(arguments: [
        KeyCase(modifiers: 0, char: nil, virtualKey: nil, glyph: kMenuReturnGlyph, expected: "⌘↩"),
        KeyCase(modifiers: 0, char: nil, virtualKey: nil, glyph: kMenuTabRightGlyph, expected: "⌘⇥"),
        KeyCase(
            modifiers: Int(AXMenuItemModifiers.noCommand.rawValue),
            char: nil,
            virtualKey: nil,
            glyph: kMenuF5Glyph,
            expected: "F5"
        ),
        KeyCase(modifiers: 0, char: nil, virtualKey: kVK_Delete, glyph: kMenuNullGlyph, expected: "⌘⌫"),
        KeyCase(modifiers: 0, char: nil, virtualKey: kVK_Escape, glyph: nil, expected: "⌘⎋"),
        KeyCase(modifiers: 0, char: nil, virtualKey: kVK_LeftArrow, glyph: nil, expected: "⌘←"),
        KeyCase(modifiers: 0, char: "c", virtualKey: kVK_ANSI_C, glyph: kMenuNullGlyph, expected: "⌘C"),
    ])
    func formatSpecialAndCharacterKeys(_ testCase: KeyCase) {
        let formatted = ShortcutFormatter.format(
            modifiers: testCase.modifiers,
            char: testCase.char,
            virtualKey: testCase.virtualKey,
            glyph: testCase.glyph
        )
        #expect(formatted == testCase.expected)
    }

    @Test(arguments: [
        ("", nil, nil) as (String?, Int?, Int?),
        (nil, nil, nil),
        ("\u{F704}", nil, nil),
        ("\u{0001}", nil, kMenuNullGlyph),
    ])
    func formatReturnsNilWithoutValidKey(char: String?, virtualKey: Int?, glyph: Int?) {
        #expect(ShortcutFormatter.format(modifiers: 0, char: char, virtualKey: virtualKey, glyph: glyph) == nil)
    }
}
