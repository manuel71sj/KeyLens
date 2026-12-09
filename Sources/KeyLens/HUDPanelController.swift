import AppKit
@preconcurrency import ApplicationServices
import Observation
import os
import SwiftUI

@Observable
final class HUDState {
    var searchText = ""
    var availableOnly = false
    var requiredModifiers: ShortcutModifiers = []
    var selectedItemID: UUID?
    var focusToken = 0
    var isAccessibilityTrusted = true
    var isLoading = false
    var isRefreshing = false
    var targetAppName = ""
    var targetAppIcon: NSImage?
    var hotKeyDisplay = HotKeyConfig.default.displayString
    var shortcutGroups: [ShortcutGroup] = []

    var totalShortcutCount: Int {
        shortcutGroups.reduce(0) { $0 + $1.items.count }
    }

    var filterOptions: FilterOptions {
        FilterOptions(availableOnly: availableOnly, requiredModifiers: requiredModifiers)
    }

    var filteredGroups: [ShortcutGroup] {
        ShortcutFilter.filter(shortcutGroups, query: searchText, options: filterOptions)
    }

    var flatFilteredItems: [ShortcutItem] {
        filteredGroups.flatMap(\.items)
    }

    var selectedItem: ShortcutItem? {
        guard let selectedItemID else { return nil }
        return flatFilteredItems.first { $0.id == selectedItemID }
    }

    func syncSelection() {
        let items = flatFilteredItems
        guard !items.isEmpty else {
            selectedItemID = nil
            return
        }
        if let selectedItemID, items.contains(where: { $0.id == selectedItemID }) {
            return
        }
        selectedItemID = items.first?.id
    }

    func moveSelection(delta: Int) {
        let items = flatFilteredItems
        guard !items.isEmpty else {
            selectedItemID = nil
            return
        }
        guard let selectedItemID,
              let currentIndex = items.firstIndex(where: { $0.id == selectedItemID }) else {
            self.selectedItemID = delta >= 0 ? items.first?.id : items.last?.id
            return
        }
        let nextIndex = (currentIndex + delta + items.count) % items.count
        self.selectedItemID = items[nextIndex].id
    }
}

private final class KeyableHUDPanel: NSPanel {
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

final class HUDPanelController: NSObject, NSWindowDelegate {
    private static let logger = Logger(subsystem: "com.manuel71.KeyLens", category: "HUD")
    private let state = HUDState()
    private let panel: KeyableHUDPanel
    private var axElementsByID: [UUID: AXUIElement] = [:]
    private var cachedGroupsByPID: [pid_t: [ShortcutGroup]] = [:]
    private var requestToken = 0
    private var activeCollectionTask: Task<Void, Never>?
    private var localKeyMonitor: Any?
    private var globalClickMonitor: Any?

    override init() {
        let contentRect = NSRect(x: 0, y: 0, width: 760, height: 480)
        let panel = KeyableHUDPanel(
            contentRect: contentRect,
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true

        let visualEffect = NSVisualEffectView(frame: contentRect)
        visualEffect.material = .hudWindow
        visualEffect.blendingMode = .behindWindow
        visualEffect.state = .active
        visualEffect.wantsLayer = true
        visualEffect.layer?.cornerRadius = 14
        visualEffect.layer?.masksToBounds = true

        let hostingView = NSHostingView(rootView: HUDView(state: state))
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        visualEffect.addSubview(hostingView)
        NSLayoutConstraint.activate([
            hostingView.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: visualEffect.topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: visualEffect.bottomAnchor),
        ])

        panel.contentView = visualEffect
        self.panel = panel

        super.init()

        panel.delegate = self
        panel.onEscape = { [weak self] in
            self?.close()
        }
    }

    var isVisible: Bool {
        panel.isVisible
    }

    func updateHotKeyDisplay(_ display: String) {
        state.hotKeyDisplay = display
    }

    func toggle() {
        if isVisible {
            close()
        } else {
            show()
        }
    }

    func show() {
        let targetApp = NSWorkspace.shared.frontmostApplication
        let trusted = MenuShortcutReader.isAccessibilityTrusted
        let currentPID = ProcessInfo.processInfo.processIdentifier

        requestToken += 1
        let token = requestToken
        activeCollectionTask?.cancel()
        activeCollectionTask = nil

        state.searchText = ""
        state.requiredModifiers = []
        state.isAccessibilityTrusted = trusted
        axElementsByID = [:]

        var pidToRefresh: pid_t?
        if trusted, let targetApp, targetApp.processIdentifier != currentPID {
            let pid = targetApp.processIdentifier
            state.targetAppName = targetApp.localizedName ?? ""
            state.targetAppIcon = targetApp.icon
            if let cachedGroups = cachedGroupsByPID[pid] {
                state.shortcutGroups = cachedGroups
                state.isLoading = false
            } else {
                state.shortcutGroups = []
                state.isLoading = true
            }
            state.isRefreshing = true
            pidToRefresh = pid
        } else if let targetApp, targetApp.processIdentifier != currentPID {
            state.targetAppName = targetApp.localizedName ?? ""
            state.targetAppIcon = targetApp.icon
            state.shortcutGroups = []
            state.isLoading = false
            state.isRefreshing = false
        } else {
            state.targetAppName = ""
            state.targetAppIcon = nil
            state.shortcutGroups = []
            state.isLoading = false
            state.isRefreshing = false
        }
        state.selectedItemID = nil
        state.syncSelection()

        centerOnActiveScreen()
        panel.makeKeyAndOrderFront(nil)
        if trusted {
            state.focusToken += 1
            focusSearchField()
        }
        installEventMonitors()

        if let pidToRefresh {
            activeCollectionTask = Task.detached(priority: .userInitiated) { [weak self] in
                let result = MenuShortcutReader.readShortcuts(forPID: pidToRefresh)
                let systemShortcuts = SystemShortcutReader.loadSystemShortcuts()
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self, self.requestToken == token, self.isVisible else {
                        return
                    }
                    self.applyCollectionResult(result, systemShortcuts: systemShortcuts, forPID: pidToRefresh)
                }
            }
        }
    }

    func close() {
        requestToken += 1
        activeCollectionTask?.cancel()
        activeCollectionTask = nil
        removeEventMonitors()
        axElementsByID = [:]
        state.isLoading = false
        state.isRefreshing = false
        guard panel.isVisible else { return }
        panel.orderOut(nil)
    }

    private func applyCollectionResult(
        _ result: MenuCollectionResult,
        systemShortcuts: [ShortcutCombo: String],
        forPID pid: pid_t
    ) {
        state.isLoading = false
        state.isRefreshing = false
        guard result.isComplete else { return }

        let annotatedGroups = SystemShortcutReader.annotateConflicts(
            result.groups,
            systemShortcuts: systemShortcuts
        )
        let previousSelected = state.selectedItem.map { ($0.fullPath, $0.shortcut) }
        cachedGroupsByPID[pid] = annotatedGroups
        state.shortcutGroups = annotatedGroups
        axElementsByID = result.elementsByID

        if let previousSelected,
           let matched = state.flatFilteredItems.first(where: {
               $0.fullPath == previousSelected.0 && $0.shortcut == previousSelected.1
           }) {
            state.selectedItemID = matched.id
        } else {
            state.syncSelection()
        }
    }

    private func executeSelectedItem() {
        guard let item = state.selectedItem, item.isEnabled else {
            return
        }
        guard let element = axElementsByID[item.id] else {
            NSSound.beep()
            return
        }
        close()
        DispatchQueue.main.async {
            if !MenuShortcutReader.performPress(element: element) {
                Self.logger.warning("Failed to perform AXPress for '\(item.title, privacy: .public)'")
                NSSound.beep()
            }
        }
    }

    private func isComposingMarkedText() -> Bool {
        guard let textView = panel.firstResponder as? NSTextView else {
            return false
        }
        return textView.hasMarkedText()
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }

    private func centerOnActiveScreen() {
        let screen = NSScreen.main
            ?? NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
            ?? NSScreen.screens.first
        guard let visibleFrame = screen?.visibleFrame else { return }

        let size = panel.frame.size
        let origin = NSPoint(
            x: visibleFrame.midX - size.width / 2,
            y: visibleFrame.midY - size.height / 2
        )
        panel.setFrameOrigin(origin)
    }

    private func focusSearchField() {
        guard let rootView = panel.contentView,
              let textField = firstTextField(in: rootView) else {
            return
        }
        panel.makeFirstResponder(textField)
    }

    private func firstTextField(in view: NSView) -> NSTextField? {
        if let field = view as? NSTextField, field.isEditable {
            return field
        }
        for subview in view.subviews {
            if let found = firstTextField(in: subview) {
                return found
            }
        }
        return nil
    }

    private func installEventMonitors() {
        removeEventMonitors()

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible else {
                return event
            }
            switch event.keyCode {
            case 53: // Escape
                self.close()
                return nil
            case 125: // Down Arrow
                guard !self.isComposingMarkedText() else { return event }
                self.state.moveSelection(delta: 1)
                return nil
            case 126: // Up Arrow
                guard !self.isComposingMarkedText() else { return event }
                self.state.moveSelection(delta: -1)
                return nil
            case 36, 76: // Return / Keypad Enter
                guard !self.isComposingMarkedText() else { return event }
                self.executeSelectedItem()
                return nil
            default:
                return event
            }
        }

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.close()
            }
        }
    }

    private func removeEventMonitors() {
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
            self.globalClickMonitor = nil
        }
    }
}
