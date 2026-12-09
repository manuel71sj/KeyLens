import AppKit
import Carbon.HIToolbox
import Foundation
import Observation
import ServiceManagement

/// Persisted global hotkey combination (virtual key code + Carbon modifier flags).
nonisolated struct HotKeyConfig: Equatable, Sendable {
    let keyCode: UInt32
    let carbonModifiers: UInt32

    static let `default` = HotKeyConfig(
        keyCode: UInt32(kVK_ANSI_Slash),
        carbonModifiers: UInt32(cmdKey | shiftKey)
    )

    static let allowedCarbonModifiersMask: UInt32 = UInt32(cmdKey | shiftKey | optionKey | controlKey)

    var normalizedModifiers: UInt32 {
        carbonModifiers & Self.allowedCarbonModifiersMask
    }

    var displayString: String {
        var result = ""
        let mods = normalizedModifiers
        if mods & UInt32(controlKey) != 0 { result += "⌃" }
        if mods & UInt32(optionKey) != 0 { result += "⌥" }
        if mods & UInt32(shiftKey) != 0 { result += "⇧" }
        if mods & UInt32(cmdKey) != 0 { result += "⌘" }
        result += Self.keyLabel(for: keyCode)
        return result
    }

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.control) { result |= UInt32(controlKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        return result
    }

    static func keyLabel(for keyCode: UInt32) -> String {
        if let special = ShortcutFormatter.formatKey(char: nil, virtualKey: Int(keyCode), glyph: nil) {
            return special
        }
        return ansiKeyLabels[Int(keyCode)] ?? "Key(\(keyCode))"
    }

    private static let ansiKeyLabels: [Int: String] = [
        kVK_ANSI_A: "A", kVK_ANSI_B: "B", kVK_ANSI_C: "C", kVK_ANSI_D: "D",
        kVK_ANSI_E: "E", kVK_ANSI_F: "F", kVK_ANSI_G: "G", kVK_ANSI_H: "H",
        kVK_ANSI_I: "I", kVK_ANSI_J: "J", kVK_ANSI_K: "K", kVK_ANSI_L: "L",
        kVK_ANSI_M: "M", kVK_ANSI_N: "N", kVK_ANSI_O: "O", kVK_ANSI_P: "P",
        kVK_ANSI_Q: "Q", kVK_ANSI_R: "R", kVK_ANSI_S: "S", kVK_ANSI_T: "T",
        kVK_ANSI_U: "U", kVK_ANSI_V: "V", kVK_ANSI_W: "W", kVK_ANSI_X: "X",
        kVK_ANSI_Y: "Y", kVK_ANSI_Z: "Z",
        kVK_ANSI_0: "0", kVK_ANSI_1: "1", kVK_ANSI_2: "2", kVK_ANSI_3: "3",
        kVK_ANSI_4: "4", kVK_ANSI_5: "5", kVK_ANSI_6: "6", kVK_ANSI_7: "7",
        kVK_ANSI_8: "8", kVK_ANSI_9: "9",
        kVK_ANSI_Minus: "-", kVK_ANSI_Equal: "=",
        kVK_ANSI_LeftBracket: "[", kVK_ANSI_RightBracket: "]",
        kVK_ANSI_Backslash: "\\", kVK_ANSI_Semicolon: ";",
        kVK_ANSI_Quote: "'", kVK_ANSI_Comma: ",",
        kVK_ANSI_Period: ".", kVK_ANSI_Slash: "/", kVK_ANSI_Grave: "`",
    ]
}

/// Manages persisted hotkey configuration and login-item registration.
@Observable
final class SettingsStore {
    private static let keyCodeDefaultsKey = "hotKeyKeyCode"
    private static let modifiersDefaultsKey = "hotKeyCarbonModifiers"

    private let defaults: UserDefaults

    var hotKey: HotKeyConfig
    var hotKeyErrorMessage: String?
    var launchAtLoginEnabled: Bool
    var launchAtLoginMessage: String?

    var onApplyHotKey: ((HotKeyConfig) -> Bool)?
    var onRecordingStateChanged: ((Bool) -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if defaults.object(forKey: Self.keyCodeDefaultsKey) != nil,
           defaults.object(forKey: Self.modifiersDefaultsKey) != nil {
            let storedKeyCode = UInt32(truncatingIfNeeded: defaults.integer(forKey: Self.keyCodeDefaultsKey))
            let storedModifiers = UInt32(truncatingIfNeeded: defaults.integer(forKey: Self.modifiersDefaultsKey))
            let candidate = HotKeyConfig(keyCode: storedKeyCode, carbonModifiers: storedModifiers)
            self.hotKey = candidate.normalizedModifiers != 0 ? candidate : .default
        } else {
            self.hotKey = .default
        }

        let status = SMAppService.mainApp.status
        self.launchAtLoginEnabled = status == .enabled || status == .requiresApproval
        if status == .requiresApproval {
            self.launchAtLoginMessage = "시스템 설정 > 일반 > 로그인 항목에서 KeyLens 허용이 필요합니다."
        }
    }

    @discardableResult
    func updateHotKey(_ newConfig: HotKeyConfig) -> Bool {
        let normalized = HotKeyConfig(
            keyCode: newConfig.keyCode,
            carbonModifiers: newConfig.normalizedModifiers
        )
        guard normalized.normalizedModifiers != 0 else {
            hotKeyErrorMessage = "수정키(⌘, ⌥, ⌃, ⇧)를 하나 이상 포함해야 합니다."
            return false
        }

        let applied = onApplyHotKey?(normalized) ?? true
        guard applied else {
            hotKeyErrorMessage = "'\(normalized.displayString)' 단축키를 등록할 수 없습니다. 다른 앱과 충돌할 수 있습니다."
            _ = onApplyHotKey?(hotKey)
            return false
        }

        hotKey = normalized
        hotKeyErrorMessage = nil
        defaults.set(Int(normalized.keyCode), forKey: Self.keyCodeDefaultsKey)
        defaults.set(Int(normalized.carbonModifiers), forKey: Self.modifiersDefaultsKey)
        return true
    }

    @discardableResult
    func resetHotKeyToDefault() -> Bool {
        updateHotKey(.default)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginMessage = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            let status = SMAppService.mainApp.status
            launchAtLoginEnabled = status == .enabled || status == .requiresApproval
            if status == .requiresApproval {
                launchAtLoginMessage = "시스템 설정 > 일반 > 로그인 항목에서 KeyLens 허용이 필요합니다."
            }
        } catch {
            refreshLaunchAtLoginStatus()
            launchAtLoginMessage = "로그인 시 자동 실행 설정에 실패했습니다. /Applications/KeyLens.app 번들로 실행 중인지 확인해 주세요."
        }
    }

    func refreshLaunchAtLoginStatus() {
        let status = SMAppService.mainApp.status
        launchAtLoginEnabled = status == .enabled || status == .requiresApproval
        if status == .requiresApproval {
            launchAtLoginMessage = "시스템 설정 > 일반 > 로그인 항목에서 KeyLens 허용이 필요합니다."
        } else if status == .enabled {
            launchAtLoginMessage = nil
        }
    }
}
