import AppKit
import Foundation

/// Reads enabled macOS system shortcuts from `com.apple.symbolichotkeys.plist` (read-only).
nonisolated enum SystemShortcutReader {
    private static let unknownKeySentinel = 65535

    private static let knownSymbolicNames: [String: String] = [
        "28": "스크린샷(전체 저장)",
        "29": "스크린샷(전체 복사)",
        "30": "스크린샷(영역 저장)",
        "31": "스크린샷(영역 복사)",
        "184": "스크린샷 및 기록",
        "32": "Mission Control",
        "33": "응용 프로그램 윈도우",
        "34": "Mission Control",
        "35": "응용 프로그램 윈도우",
        "36": "데스크탑 보기",
        "60": "이전 입력 소스",
        "61": "다음 입력 소스",
        "64": "Spotlight",
        "65": "Finder 검색",
        "79": "왼쪽 스페이스",
        "81": "오른쪽 스페이스",
    ]

    static var defaultPlistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Preferences/com.apple.symbolichotkeys.plist")
    }

    static func loadSystemShortcuts(plistURL: URL = defaultPlistURL) -> [ShortcutCombo: String] {
        guard let data = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil),
              let dict = plist as? [String: Any] else {
            return [:]
        }
        return parse(plistDictionary: dict)
    }

    static func parse(plistDictionary: [String: Any]) -> [ShortcutCombo: String] {
        guard let hotKeys = plistDictionary["AppleSymbolicHotKeys"] as? [String: Any] else {
            return [:]
        }

        var result: [ShortcutCombo: String] = [:]
        for (idKey, rawEntry) in hotKeys.sorted(by: { $0.key < $1.key }) {
            guard let entry = rawEntry as? [String: Any],
                  let enabled = entry["enabled"] as? Bool,
                  enabled,
                  let value = entry["value"] as? [String: Any],
                  (value["type"] as? String) == "standard",
                  let parameters = value["parameters"] as? [Any],
                  parameters.count >= 3,
                  let ascii = intValue(parameters[0]),
                  let virtualKey = intValue(parameters[1]),
                  let rawModifierFlags = uintValue(parameters[2]) else {
                continue
            }

            guard let keyLabel = resolveKeyLabel(ascii: ascii, virtualKey: virtualKey) else {
                continue
            }

            let modifiers = modifiersFromEventFlags(NSEvent.ModifierFlags(rawValue: rawModifierFlags))
            let combo = ShortcutCombo(modifiers: modifiers, keyLabel: keyLabel)
            if result[combo] == nil {
                result[combo] = knownSymbolicNames[idKey] ?? "시스템 단축키 (#\(idKey))"
            }
        }
        return result
    }

    static func annotateConflicts(
        _ groups: [ShortcutGroup],
        systemShortcuts: [ShortcutCombo: String]
    ) -> [ShortcutGroup] {
        guard !systemShortcuts.isEmpty else { return groups }
        return groups.map { group in
            let updatedItems = group.items.map { item in
                item.withConflict(systemShortcuts[item.normalizedCombo])
            }
            return ShortcutGroup(id: group.id, title: group.title, items: updatedItems)
        }
    }

    private static func resolveKeyLabel(ascii: Int, virtualKey: Int) -> String? {
        if virtualKey >= 0, virtualKey != unknownKeySentinel {
            let label = HotKeyConfig.keyLabel(for: UInt32(virtualKey))
            if !label.hasPrefix("Key(") {
                return label
            }
        }
        if ascii > 0, ascii != unknownKeySentinel, let scalar = UnicodeScalar(ascii) {
            return ShortcutFormatter.formatKey(char: String(scalar), virtualKey: nil, glyph: nil)
        }
        return nil
    }

    private static func modifiersFromEventFlags(_ flags: NSEvent.ModifierFlags) -> ShortcutModifiers {
        var result: ShortcutModifiers = []
        if flags.contains(.control) { result.insert(.control) }
        if flags.contains(.option) { result.insert(.option) }
        if flags.contains(.shift) { result.insert(.shift) }
        if flags.contains(.command) { result.insert(.command) }
        return result
    }

    private static func intValue(_ raw: Any) -> Int? {
        (raw as? NSNumber)?.intValue
    }

    private static func uintValue(_ raw: Any) -> UInt? {
        (raw as? NSNumber)?.uintValue
    }
}
