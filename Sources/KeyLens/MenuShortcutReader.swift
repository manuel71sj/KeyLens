import AppKit
@preconcurrency import ApplicationServices

/// Collected menu shortcuts paired with their executable Accessibility elements.
nonisolated struct MenuCollectionResult: @unchecked Sendable {
    let groups: [ShortcutGroup]
    let elementsByID: [UUID: AXUIElement]
    let isComplete: Bool
}

/// Reads menu bar shortcuts from a running application via the macOS Accessibility API.
nonisolated enum MenuShortcutReader {
    private static let maxDepth = 5
    private static let messagingTimeoutSeconds: Float = 1.0

    static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// Prompts macOS to register KeyLens in Accessibility settings and opens the Accessibility privacy pane.
    @MainActor
    static func openAccessibilitySettings() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)

        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Collects categorized keyboard shortcuts from the given running application's menu bar.
    @MainActor
    static func readShortcuts(from application: NSRunningApplication) -> MenuCollectionResult {
        readShortcuts(forPID: application.processIdentifier)
    }

    /// Collects categorized keyboard shortcuts for a process identifier (safe to call off main actor).
    static func readShortcuts(forPID pid: pid_t) -> MenuCollectionResult {
        guard !Task.isCancelled else {
            return MenuCollectionResult(groups: [], elementsByID: [:], isComplete: false)
        }
        let appElement = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appElement, messagingTimeoutSeconds)
        var hadError = false
        guard let menuBar = axElementAttribute(kAXMenuBarAttribute, from: appElement, hadError: &hadError) else {
            return MenuCollectionResult(groups: [], elementsByID: [:], isComplete: false)
        }

        var groups: [ShortcutGroup] = []
        var elementsByID: [UUID: AXUIElement] = [:]
        for menuBarItem in children(of: menuBar, hadError: &hadError) {
            if Task.isCancelled {
                return MenuCollectionResult(groups: [], elementsByID: [:], isComplete: false)
            }
            guard let rawTitle = stringAttribute(kAXTitleAttribute, from: menuBarItem, hadError: &hadError) else {
                continue
            }
            let categoryTitle = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !categoryTitle.isEmpty,
                  categoryTitle != "Apple",
                  categoryTitle != "\u{F8FF}" else {
                continue
            }

            var items: [ShortcutItem] = []
            for child in children(of: menuBarItem, hadError: &hadError) {
                if Task.isCancelled {
                    return MenuCollectionResult(groups: [], elementsByID: [:], isComplete: false)
                }
                if stringAttribute(kAXRoleAttribute, from: child, hadError: &hadError) == kAXMenuRole {
                    collectItems(
                        from: child,
                        path: [categoryTitle],
                        depth: 0,
                        into: &items,
                        elementsByID: &elementsByID,
                        hadError: &hadError
                    )
                }
            }

            if !items.isEmpty {
                groups.append(ShortcutGroup(title: categoryTitle, items: items))
            }
        }
        return MenuCollectionResult(
            groups: groups,
            elementsByID: elementsByID,
            isComplete: !Task.isCancelled && !hadError
        )
    }

    /// Triggers the menu item's press action via the Accessibility API.
    @discardableResult
    static func performPress(element: AXUIElement) -> Bool {
        AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
    }

    private static func collectItems(
        from menu: AXUIElement,
        path: [String],
        depth: Int,
        into items: inout [ShortcutItem],
        elementsByID: inout [UUID: AXUIElement],
        hadError: inout Bool
    ) {
        guard depth <= maxDepth, !Task.isCancelled else { return }

        for child in children(of: menu, hadError: &hadError) {
            if Task.isCancelled { return }
            guard stringAttribute(kAXRoleAttribute, from: child, hadError: &hadError) == kAXMenuItemRole else {
                continue
            }
            guard let rawTitle = stringAttribute(kAXTitleAttribute, from: child, hadError: &hadError) else {
                continue
            }
            let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else {
                continue
            }

            if let modifiers = intAttribute(kAXMenuItemCmdModifiersAttribute, from: child, hadError: &hadError) {
                let char = stringAttribute(kAXMenuItemCmdCharAttribute, from: child, hadError: &hadError)
                let virtualKey = intAttribute(kAXMenuItemCmdVirtualKeyAttribute, from: child, hadError: &hadError)
                let glyph = intAttribute(kAXMenuItemCmdGlyphAttribute, from: child, hadError: &hadError)

                if let formatted = ShortcutFormatter.formatDetailed(
                    modifiers: modifiers,
                    char: char,
                    virtualKey: virtualKey,
                    glyph: glyph
                ) {
                    let isEnabled = boolAttribute(kAXEnabledAttribute, from: child, hadError: &hadError) ?? true
                    let item = ShortcutItem(
                        title: title,
                        path: path,
                        shortcut: formatted.shortcut,
                        modifiers: formatted.modifiers,
                        keyLabel: formatted.keyLabel,
                        isEnabled: isEnabled
                    )
                    items.append(item)
                    elementsByID[item.id] = child
                }
            }

            // Recurse even when the parent item itself has no shortcut so nested submenu items are collected.
            for subchild in children(of: child, hadError: &hadError) {
                if Task.isCancelled { return }
                if stringAttribute(kAXRoleAttribute, from: subchild, hadError: &hadError) == kAXMenuRole {
                    collectItems(
                        from: subchild,
                        path: path + [title],
                        depth: depth + 1,
                        into: &items,
                        elementsByID: &elementsByID,
                        hadError: &hadError
                    )
                }
            }
        }
    }

    private static func copyAttribute(
        _ attribute: String,
        from element: AXUIElement,
        hadError: inout Bool
    ) -> CFTypeRef? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        switch status {
        case .success:
            return value
        case .noValue, .attributeUnsupported:
            return nil
        default:
            hadError = true
            return nil
        }
    }

    private static func axElementAttribute(
        _ attribute: String,
        from element: AXUIElement,
        hadError: inout Bool
    ) -> AXUIElement? {
        guard let value = copyAttribute(attribute, from: element, hadError: &hadError),
              CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return (value as! AXUIElement)
    }

    private static func children(of element: AXUIElement, hadError: inout Bool) -> [AXUIElement] {
        guard let value = copyAttribute(kAXChildrenAttribute, from: element, hadError: &hadError),
              CFGetTypeID(value) == CFArrayGetTypeID(),
              let rawChildren = value as? [AnyObject] else {
            return []
        }

        return rawChildren.compactMap { child in
            let cfValue = child as CFTypeRef
            guard CFGetTypeID(cfValue) == AXUIElementGetTypeID() else {
                return nil
            }
            return (cfValue as! AXUIElement)
        }
    }

    private static func stringAttribute(
        _ attribute: String,
        from element: AXUIElement,
        hadError: inout Bool
    ) -> String? {
        copyAttribute(attribute, from: element, hadError: &hadError) as? String
    }

    private static func intAttribute(
        _ attribute: String,
        from element: AXUIElement,
        hadError: inout Bool
    ) -> Int? {
        (copyAttribute(attribute, from: element, hadError: &hadError) as? NSNumber)?.intValue
    }

    private static func boolAttribute(
        _ attribute: String,
        from element: AXUIElement,
        hadError: inout Bool
    ) -> Bool? {
        (copyAttribute(attribute, from: element, hadError: &hadError) as? NSNumber)?.boolValue
    }
}
