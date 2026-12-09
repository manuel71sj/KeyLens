import AppKit
import Observation
import SwiftUI

@Observable
final class HUDState {
    var searchText = ""
    var focusToken = 0
    var isAccessibilityTrusted = true
    var targetAppName = ""
    var shortcutGroups: [ShortcutGroup] = []

    var totalShortcutCount: Int {
        shortcutGroups.reduce(0) { $0 + $1.items.count }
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

private struct HUDShellView: View {
    @Bindable var state: HUDState
    @FocusState private var isSearchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("단축키 검색...", text: $state.searchText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($isSearchFocused)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider()

            if state.isAccessibilityTrusted {
                shortcutListView
            } else {
                permissionPromptView
            }

            Divider()

            HStack {
                Text("Esc · ⌘⇧/ · 외부 클릭으로 닫기")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .frame(width: 680, height: 420)
        .onChange(of: state.focusToken) {
            isSearchFocused = true
        }
    }

    private var permissionPromptView: some View {
        VStack(spacing: 12) {
            Image(systemName: "lock.shield")
                .font(.system(size: 28))
                .foregroundStyle(.secondary)
            Text("손쉬운 사용 권한이 필요합니다")
                .font(.headline)
            Text("시스템 설정 > 개인정보 보호 및 보안 > 손쉬운 사용에서 KeyLens를 허용해 주세요. 목록에 없으면 + 버튼으로 추가할 수 있습니다.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
            Button("손쉬운 사용 설정 열기") {
                MenuShortcutReader.openAccessibilitySettings()
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }

    private var shortcutListView: some View {
        VStack(spacing: 0) {
            HStack {
                Text(state.targetAppName.isEmpty ? "활성 앱 없음" : state.targetAppName)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(state.totalShortcutCount)개 단축키")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)

            Divider()

            if state.shortcutGroups.isEmpty {
                Text(state.targetAppName.isEmpty ? "단축키를 읽어올 활성 앱이 없습니다." : "수집된 메뉴 단축키가 없습니다.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(24)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(state.shortcutGroups) { group in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(group.title)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)

                                ForEach(group.items) { item in
                                    HStack(spacing: 12) {
                                        Text(item.title)
                                            .font(.system(size: 13))
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                        Spacer()
                                        Text(item.shortcut)
                                            .font(.system(size: 12, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                    .padding(16)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

final class HUDPanelController: NSObject, NSWindowDelegate {
    private let state = HUDState()
    private let panel: KeyableHUDPanel
    private var localKeyMonitor: Any?
    private var globalClickMonitor: Any?

    override init() {
        let contentRect = NSRect(x: 0, y: 0, width: 680, height: 420)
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

        let hostingView = NSHostingView(rootView: HUDShellView(state: state))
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
        state.isAccessibilityTrusted = trusted

        if trusted, let targetApp, targetApp.processIdentifier != currentPID {
            state.targetAppName = targetApp.localizedName ?? ""
            state.shortcutGroups = MenuShortcutReader.readShortcuts(from: targetApp)
        } else {
            state.targetAppName = targetApp?.localizedName ?? ""
            state.shortcutGroups = []
        }

        centerOnActiveScreen()
        panel.makeKeyAndOrderFront(nil)
        state.focusToken += 1
        focusSearchField()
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
