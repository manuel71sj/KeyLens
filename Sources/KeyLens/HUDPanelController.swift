import AppKit
import Observation
import SwiftUI

@Observable
final class HUDState {
    var searchText = ""
    var availableOnly = false
    var requiredModifiers: ShortcutModifiers = []
    var focusToken = 0
    var isAccessibilityTrusted = true
    var targetAppName = ""
    var targetAppIcon: NSImage?
    var shortcutGroups: [ShortcutGroup] = []

    var totalShortcutCount: Int {
        shortcutGroups.reduce(0) { $0 + $1.items.count }
    }

    var filterOptions: FilterOptions {
        FilterOptions(availableOnly: availableOnly, requiredModifiers: requiredModifiers)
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
    private let state = HUDState()
    private let panel: KeyableHUDPanel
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

        state.searchText = ""
        state.requiredModifiers = []
        state.isAccessibilityTrusted = trusted

        if trusted, let targetApp, targetApp.processIdentifier != currentPID {
            state.targetAppName = targetApp.localizedName ?? ""
            state.targetAppIcon = targetApp.icon
            state.shortcutGroups = MenuShortcutReader.readShortcuts(from: targetApp)
        } else if let targetApp, targetApp.processIdentifier != currentPID {
            state.targetAppName = targetApp.localizedName ?? ""
            state.targetAppIcon = targetApp.icon
            state.shortcutGroups = []
        } else {
            state.targetAppName = ""
            state.targetAppIcon = nil
            state.shortcutGroups = []
        }

        centerOnActiveScreen()
        panel.makeKeyAndOrderFront(nil)
        if trusted {
            state.focusToken += 1
            focusSearchField()
        }
        installEventMonitors()
    }

    func close() {
        removeEventMonitors()
        guard panel.isVisible else { return }
        panel.orderOut(nil)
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
            guard let self, self.isVisible, event.keyCode == 53 else {
                return event
            }
            self.close()
            return nil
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
