import AppKit
@preconcurrency import ApplicationServices

/// Collected menu shortcuts paired with their executable Accessibility elements.
struct MenuCollectionResult {
    let groups: [ShortcutGroup]
    let elementsByID: [UUID: AXUIElement]
}

/// Reads menu bar shortcuts from a running application via the macOS Accessibility API.
enum MenuShortcutReader {
    private static let maxDepth = 5

    static var isAccessibilityTrusted: Bool {
        AXIsProcessTrusted()
    }

    /// Prompts macOS to register KeyLens in Accessibility settings and opens the Accessibility privacy pane.
    static func openAccessibilitySettings() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)

        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Collects categorized keyboard shortcuts from the given application's menu bar.
    static func readShortcuts(from application: NSRunningApplication) -> MenuCollectionResult {
        let appElement = AXUIElementCreateApplication(application.processIdentifier)
        guard let menuBar = axElementAttribute(kAXMenuBarAttribute, from: appElement) else {
            return MenuCollectionResult(groups: [], elementsByID: [:])
        }

        var groups: [ShortcutGroup] = []
        var elementsByID: [UUID: AXUIElement] = [:]
        for menuBarItem in children(of: menuBar) {
            guard let rawTitle = stringAttribute(kAXTitleAttribute, from: menuBarItem) else {
                continue
            }
            let categoryTitle = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !categoryTitle.isEmpty,
                  categoryTitle != "Apple",
                  categoryTitle != "\u{F8FF}" else {
                continue
            }

            var items: [ShortcutItem] = []
            for child in children(of: menuBarItem) {
                if stringAttribute(kAXRoleAttribute, from: child) == kAXMenuRole {
                    collectItems(
                        from: child,
                        path: [categoryTitle],
                        depth: 0,
                        into: &items,
                        elementsByID: &elementsByID
                    )
                }
            }

            if !items.isEmpty {
                groups.append(ShortcutGroup(title: categoryTitle, items: items))
            }
        }
        return MenuCollectionResult(groups: groups, elementsByID: elementsByID)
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
        elementsByID: inout [UUID: AXUIElement]
    ) {
        guard depth <= maxDepth else { return }

        for child in children(of: menu) {
            guard stringAttribute(kAXRoleAttribute, from: child) == kAXMenuItemRole else {
                continue
            }
            guard let rawTitle = stringAttribute(kAXTitleAttribute, from: child) else {
                continue
            }
            let title = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else {
                continue
            }

            if let modifiers = intAttribute(kAXMenuItemCmdModifiersAttribute, from: child) {
                let char = stringAttribute(kAXMenuItemCmdCharAttribute, from: child)
                let virtualKey = intAttribute(kAXMenuItemCmdVirtualKeyAttribute, from: child)
                let glyph = intAttribute(kAXMenuItemCmdGlyphAttribute, from: child)

                if let formatted = ShortcutFormatter.formatDetailed(
                    modifiers: modifiers,
                    char: char,
                    virtualKey: virtualKey,
                    glyph: glyph
                ) {
                    let isEnabled = boolAttribute(kAXEnabledAttribute, from: child) ?? true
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
            for subchild in children(of: child) {
                if stringAttribute(kAXRoleAttribute, from: subchild) == kAXMenuRole {
                    collectItems(
                        from: subchild,
                        path: path + [title],
                        depth: depth + 1,
                        into: &items,
                        elementsByID: &elementsByID
                    )
                }
            }
        }
    }

    private static func copyAttribute(_ attribute: String, from element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard status == .success else { return nil }
        return value
    }

    private static func axElementAttribute(_ attribute: String, from element: AXUIElement) -> AXUIElement? {
        guard let value = copyAttribute(attribute, from: element),
              CFGetTypeID(value) == AXUIElementGetTypeID() else {
            return nil
        }
        return (value as! AXUIElement)
    }

    private static func children(of element: AXUIElement) -> [AXUIElement] {
        guard let value = copyAttribute(kAXChildrenAttribute, from: element),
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

    private static func stringAttribute(_ attribute: String, from element: AXUIElement) -> String? {
        copyAttribute(attribute, from: element) as? String
    }

    private static func intAttribute(_ attribute: String, from element: AXUIElement) -> Int? {
        (copyAttribute(attribute, from: element) as? NSNumber)?.intValue
    }

    private static func boolAttribute(_ attribute: String, from element: AXUIElement) -> Bool? {
        (copyAttribute(attribute, from: element) as? NSNumber)?.boolValue
    }
}
