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
    var showHiddenItems = false
    var showKeyboardMap = false
    var copyFeedbackMessage: String?
    var hiddenKeys: Set<String> = []
    var pinnedKeys: [String] = []
    var frequentKeys: [String] = []
    var systemShortcuts: [ShortcutCombo: String] = [:]
    var selectedItemID: UUID?
    var focusToken = 0
    var isAccessibilityTrusted = true
    var isLoading = false
    var isRefreshing = false
    var targetAppName = ""
    var targetBundleID = ""
    var targetRawBundleID = ""
    var targetAppIcon: NSImage?
    var hotKeyDisplay = HotKeyConfig.default.displayString
    var shortcutGroups: [ShortcutGroup] = []

    var totalShortcutCount: Int {
        shortcutGroups.reduce(0) { $0 + $1.items.count }
    }

    var filterOptions: FilterOptions {
        FilterOptions(
            availableOnly: availableOnly,
            requiredModifiers: requiredModifiers,
            hiddenKeys: showHiddenItems ? [] : hiddenKeys
        )
    }

    var pinnedItems: [ShortcutItem] {
        resolveItems(forStableKeys: pinnedKeys)
    }

    var frequentItems: [ShortcutItem] {
        resolveItems(forStableKeys: frequentKeys)
    }

    private func resolveItems(forStableKeys keys: [String]) -> [ShortcutItem] {
        guard !keys.isEmpty else { return [] }
        let itemsByKey = Dictionary(
            flatFilteredItems.map { ($0.stableKey, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        return keys.compactMap { itemsByKey[$0] }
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
    private let preferencesStore = ShortcutPreferencesStore()
    private let coachToast = CoachToastController()
    private var axElementsByID: [UUID: AXUIElement] = [:]
    private var cachedMenuGroupsByPID: [pid_t: [ShortcutGroup]] = [:]
    private var cachedLocalGroupsByBundleID: [String: [ShortcutGroup]] = [:]
    private var cachedSystemShortcuts: [ShortcutCombo: String] = [:]
    private var requestToken = 0
    private var activeCollectionTask: Task<Void, Never>?
    private var localKeyMonitor: Any?
    private var globalClickMonitor: Any?
    private var copyFeedbackWorkItem: DispatchWorkItem?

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

        panel.contentView = visualEffect
        self.panel = panel

        super.init()

        let hostingView = NSHostingView(
            rootView: HUDView(
                state: state,
                onTogglePin: { [weak self] item in self?.togglePin(item) },
                onToggleHide: { [weak self] item in self?.toggleHide(item) },
                onUnhideAll: { [weak self] in self?.unhideAll() },
                onEditKeyClu: { [weak self] in self?.editCurrentAppKeyClu() }
            )
        )
        hostingView.translatesAutoresizingMaskIntoConstraints = false
        visualEffect.addSubview(hostingView)
        NSLayoutConstraint.activate([
            hostingView.leadingAnchor.constraint(equalTo: visualEffect.leadingAnchor),
            hostingView.trailingAnchor.constraint(equalTo: visualEffect.trailingAnchor),
            hostingView.topAnchor.constraint(equalTo: visualEffect.topAnchor),
            hostingView.bottomAnchor.constraint(equalTo: visualEffect.bottomAnchor),
        ])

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
        state.showHiddenItems = false
        state.showKeyboardMap = false
        clearCopyFeedback()
        state.isAccessibilityTrusted = trusted
        axElementsByID = [:]

        var pidToRefresh: pid_t?
        var bundleIDToRefresh = ""
        if trusted, let targetApp, targetApp.processIdentifier != currentPID {
            let pid = targetApp.processIdentifier
            let rawBundleID = targetApp.bundleIdentifier ?? ""
            let bundleID = targetApp.bundleIdentifier ?? targetApp.localizedName ?? ""
            state.targetAppName = targetApp.localizedName ?? ""
            state.targetBundleID = bundleID
            state.targetRawBundleID = rawBundleID
            state.targetAppIcon = targetApp.icon
            syncPreferences(for: bundleID)
            let cachedMenu = cachedMenuGroupsByPID[pid]
            let cachedLocal = cachedLocalGroupsByBundleID[bundleID]
            if cachedMenu != nil || cachedLocal != nil {
                let merged = (cachedMenu ?? []) + (cachedLocal ?? [])
                state.shortcutGroups = SystemShortcutReader.annotateConflicts(
                    merged,
                    systemShortcuts: cachedSystemShortcuts
                )
                state.isLoading = false
            } else {
                state.shortcutGroups = []
                state.isLoading = true
            }
            state.isRefreshing = true
            pidToRefresh = pid
            bundleIDToRefresh = rawBundleID
        } else if let targetApp, targetApp.processIdentifier != currentPID {
            state.targetAppName = targetApp.localizedName ?? ""
            state.targetBundleID = targetApp.bundleIdentifier ?? ""
            state.targetRawBundleID = targetApp.bundleIdentifier ?? ""
            state.targetAppIcon = targetApp.icon
            syncPreferences(for: "")
            state.shortcutGroups = []
            state.isLoading = false
            state.isRefreshing = false
        } else {
            state.targetAppName = ""
            state.targetBundleID = ""
            state.targetRawBundleID = ""
            state.targetAppIcon = nil
            syncPreferences(for: "")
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
            let bundleID = bundleIDToRefresh
            activeCollectionTask = Task.detached(priority: .userInitiated) { [weak self] in
                let result = MenuShortcutReader.readShortcuts(forPID: pidToRefresh)
                let localGroups = LocalKeymapLoader.shared.loadGroups(forBundleID: bundleID)
                let systemShortcuts = SystemShortcutReader.loadSystemShortcuts()
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self, self.requestToken == token, self.isVisible else {
                        return
                    }
                    self.applyCollectionResult(
                        result,
                        localGroups: localGroups,
                        systemShortcuts: systemShortcuts,
                        forPID: pidToRefresh,
                        bundleID: bundleIDToRefresh
                    )
                }

                Task.detached(priority: .utility) { [weak self] in
                    guard await LocalKeymapLoader.shared.syncKeyCluExtensionIfNeeded(forBundleID: bundleID) else {
                        return
                    }
                    let updatedLocalGroups = LocalKeymapLoader.shared.loadGroups(forBundleID: bundleID)
                    await MainActor.run {
                        guard let self, self.requestToken == token, self.isVisible else {
                            return
                        }
                        self.applyCollectionResult(
                            result,
                            localGroups: updatedLocalGroups,
                            systemShortcuts: systemShortcuts,
                            forPID: pidToRefresh,
                            bundleID: bundleID
                        )
                    }
                }
            }
        }
    }

    func close() {
        requestToken += 1
        activeCollectionTask?.cancel()
        activeCollectionTask = nil
        removeEventMonitors()
        clearCopyFeedback()
        axElementsByID = [:]
        state.isLoading = false
        state.isRefreshing = false
        guard panel.isVisible else { return }
        panel.orderOut(nil)
    }

    private func applyCollectionResult(
        _ result: MenuCollectionResult,
        localGroups: [ShortcutGroup],
        systemShortcuts: [ShortcutCombo: String],
        forPID pid: pid_t,
        bundleID: String
    ) {
        state.isLoading = false
        state.isRefreshing = false
        cachedSystemShortcuts = systemShortcuts
        state.systemShortcuts = systemShortcuts

        if result.isComplete {
            cachedMenuGroupsByPID[pid] = result.groups
        }
        if !bundleID.isEmpty {
            cachedLocalGroupsByBundleID[bundleID] = localGroups
        }

        let menuGroups = cachedMenuGroupsByPID[pid] ?? []
        let mergedGroups = menuGroups + localGroups
        let annotatedGroups = SystemShortcutReader.annotateConflicts(
            mergedGroups,
            systemShortcuts: systemShortcuts
        )
        let previousSelected = state.selectedItem.map { ($0.fullPath, $0.shortcut) }
        state.shortcutGroups = annotatedGroups
        axElementsByID = result.isComplete ? result.elementsByID : [:]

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
        let bundleID = state.targetBundleID
        close()
        DispatchQueue.main.async { [weak self] in
            if MenuShortcutReader.performPress(element: element) {
                self?.preferencesStore.recordExecution(stableKey: item.stableKey, bundleID: bundleID)
                self?.coachToast.show(title: item.title, shortcut: item.shortcut)
            } else {
                Self.logger.warning("Failed to perform AXPress for '\(item.title, privacy: .public)'")
                NSSound.beep()
            }
        }
    }

    private func syncPreferences(for bundleID: String) {
        state.hiddenKeys = preferencesStore.hiddenKeys(for: bundleID)
        state.pinnedKeys = preferencesStore.pinnedKeys(for: bundleID)
        state.frequentKeys = preferencesStore.frequentKeys(for: bundleID)
    }

    private func togglePin(_ item: ShortcutItem) {
        guard !state.targetBundleID.isEmpty else { return }
        preferencesStore.togglePin(stableKey: item.stableKey, bundleID: state.targetBundleID)
        syncPreferences(for: state.targetBundleID)
        state.syncSelection()
    }

    private func toggleHide(_ item: ShortcutItem) {
        guard !state.targetBundleID.isEmpty else { return }
        preferencesStore.toggleHide(stableKey: item.stableKey, bundleID: state.targetBundleID)
        syncPreferences(for: state.targetBundleID)
        state.syncSelection()
    }

    private func unhideAll() {
        guard !state.targetBundleID.isEmpty else { return }
        preferencesStore.unhideAll(for: state.targetBundleID)
        state.showHiddenItems = false
        syncPreferences(for: state.targetBundleID)
        state.syncSelection()
    }

    private func editCurrentAppKeyClu() {
        let bundleID = state.targetRawBundleID
        let appName = state.targetAppName
        guard !bundleID.isEmpty else { return }

        do {
            let fileURL = try LocalKeymapLoader.ensureKeyCluTemplate(
                forBundleID: bundleID,
                appName: appName
            )
            cachedLocalGroupsByBundleID.removeValue(forKey: bundleID)
            close()
            Self.openKeyCluFileInEditor(fileURL)
        } catch {
            showFeedback("확장 파일 생성 실패: \(error.localizedDescription)")
        }
    }

    private static func openKeyCluFileInEditor(_ fileURL: URL) {
        let workspace = NSWorkspace.shared
        if workspace.urlForApplication(toOpen: fileURL) != nil, workspace.open(fileURL) {
            return
        }
        let textEditURL = URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        if FileManager.default.fileExists(atPath: textEditURL.path) {
            let config = NSWorkspace.OpenConfiguration()
            workspace.open([fileURL], withApplicationAt: textEditURL, configuration: config) { _, error in
                if error != nil {
                    DispatchQueue.main.async {
                        NSWorkspace.shared.activateFileViewerSelecting([fileURL])
                    }
                }
            }
            return
        }
        workspace.activateFileViewerSelecting([fileURL])
    }

    private func isComposingMarkedText() -> Bool {
        guard let textView = panel.firstResponder as? NSTextView else {
            return false
        }
        return textView.hasMarkedText()
    }

    private func hasSelectedTextInSearchField() -> Bool {
        guard let textView = panel.firstResponder as? NSTextView else {
            return false
        }
        return textView.selectedRange().length > 0
    }

    private func copyFilteredAsMarkdown() {
        let markdown = MarkdownExporter.export(
            appName: state.targetAppName,
            groups: state.filteredGroups
        )
        guard !markdown.isEmpty else {
            NSSound.beep()
            return
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)

        showFeedback("Markdown 표 복사됨")
    }

    private func showFeedback(_ message: String) {
        copyFeedbackWorkItem?.cancel()
        state.copyFeedbackMessage = message
        let workItem = DispatchWorkItem { [weak self] in
            self?.state.copyFeedbackMessage = nil
        }
        copyFeedbackWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.8, execute: workItem)
    }

    private func clearCopyFeedback() {
        copyFeedbackWorkItem?.cancel()
        copyFeedbackWorkItem = nil
        state.copyFeedbackMessage = nil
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
            let modifierMask: NSEvent.ModifierFlags = [.command, .shift, .option, .control]
            let flags = event.modifierFlags.intersection(modifierMask)
            if flags == .command && (event.keyCode == 8 || event.charactersIgnoringModifiers?.lowercased() == "c") {
                if self.hasSelectedTextInSearchField() {
                    return event
                }
                self.copyFilteredAsMarkdown()
                return nil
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
