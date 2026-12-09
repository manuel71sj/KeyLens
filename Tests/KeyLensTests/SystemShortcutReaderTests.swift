import AppKit
import Carbon.HIToolbox
import Testing
@testable import KeyLens

struct SystemShortcutReaderTests {
    @Test func parsesEnabledStandardSymbolicHotKeysAndIgnoresDisabled() {
        let plist: [String: Any] = [
            "AppleSymbolicHotKeys": [
                "64": [
                    "enabled": true,
                    "value": [
                        "type": "standard",
                        "parameters": [32, kVK_Space, Int(NSEvent.ModifierFlags.command.rawValue)],
                    ],
                ],
                "60": [
                    "enabled": true,
                    "value": [
                        "type": "standard",
                        "parameters": [32, kVK_Space, Int(NSEvent.ModifierFlags.control.rawValue)],
                    ],
                ],
                "30": [
                    "enabled": false,
                    "value": [
                        "type": "standard",
                        "parameters": [52, kVK_ANSI_4, Int((NSEvent.ModifierFlags.command.union(.shift)).rawValue)],
                    ],
                ],
                "36": [
                    "enabled": true,
                    "value": [
                        "type": "standard",
                        "parameters": [65535, kVK_F11, 0],
                    ],
                ],
                "999": [
                    "enabled": true,
                    "value": [
                        "type": "standard",
                        "parameters": [65535, kVK_ANSI_K, Int((NSEvent.ModifierFlags.command.union(.option)).rawValue)],
                    ],
                ],
            ],
        ]

        let parsed = SystemShortcutReader.parse(plistDictionary: plist)

        #expect(parsed[ShortcutCombo(modifiers: [.command], keyLabel: "Space")] == "Spotlight")
        #expect(parsed[ShortcutCombo(modifiers: [.control], keyLabel: "Space")] == "이전 입력 소스")
        #expect(parsed[ShortcutCombo(modifiers: [.command, .shift], keyLabel: "4")] == nil)
        #expect(parsed[ShortcutCombo(modifiers: [], keyLabel: "F11")] == "데스크탑 보기")
        #expect(parsed[ShortcutCombo(modifiers: [.command, .option], keyLabel: "K")] == "시스템 단축키 (#999)")
    }

    @Test func annotatesMatchingShortcutItemsWithConflictDescription() {
        let groups = [
            ShortcutGroup(
                title: "편집",
                items: [
                    ShortcutItem(title: "빠른 열기", path: ["편집"], shortcut: "⌘Space"),
                    ShortcutItem(title: "복사", path: ["편집"], shortcut: "⌘C"),
                ]
            ),
        ]
        let systemShortcuts: [ShortcutCombo: String] = [
            ShortcutCombo(modifiers: [.command], keyLabel: "Space"): "Spotlight",
        ]

        let annotated = SystemShortcutReader.annotateConflicts(groups, systemShortcuts: systemShortcuts)
        let items = annotated.flatMap(\.items)

        #expect(items[0].conflictDescription == "Spotlight")
        #expect(items[1].conflictDescription == nil)
    }
}
