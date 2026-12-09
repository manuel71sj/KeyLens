import AppKit
import SwiftUI

struct SettingsView: View {
    @Bindable var store: SettingsStore
    @State private var isRecording = false
    @State private var keyMonitor: Any?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text("글로벌 호출 단축키")
                    .font(.headline)

                HStack(spacing: 10) {
                    Button {
                        toggleRecording()
                    } label: {
                        Text(isRecording ? "새 단축키 입력… (Esc 취소)" : store.hotKey.displayString)
                            .font(.system(size: 13, weight: .medium, design: isRecording ? .default : .monospaced))
                            .frame(minWidth: 168)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(isRecording ? .orange : .accentColor)

                    if store.hotKey != .default {
                        Button("기본값 (\(HotKeyConfig.default.displayString))") {
                            stopRecording(restoreHotKey: false)
                            store.resetHotKeyToDefault()
                        }
                        .buttonStyle(.bordered)
                    }
                }

                if let errorMessage = store.hotKeyErrorMessage {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                } else {
                    Text("버튼을 누른 뒤 수정키(⌘, ⌥, ⌃, ⇧)와 키 조합을 눌러 변경합니다.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Toggle(
                    "로그인 시 자동 실행",
                    isOn: Binding(
                        get: { store.launchAtLoginEnabled },
                        set: { store.setLaunchAtLogin($0) }
                    )
                )

                if let message = store.launchAtLoginMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(20)
        .frame(width: 380)
        .onAppear {
            store.refreshLaunchAtLoginStatus()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            stopRecording(restoreHotKey: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { _ in
            stopRecording(restoreHotKey: true)
        }
        .onDisappear {
            stopRecording(restoreHotKey: true)
        }
    }

    private func toggleRecording() {
        if isRecording {
            stopRecording(restoreHotKey: true)
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        store.hotKeyErrorMessage = nil
        isRecording = true
        store.onRecordingStateChanged?(true)

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = HotKeyConfig.carbonModifiers(from: event.modifierFlags)
            if event.keyCode == 53 && mods == 0 {
                stopRecording(restoreHotKey: true)
                return nil
            }
            guard mods != 0 else {
                store.hotKeyErrorMessage = "수정키(⌘, ⌥, ⌃, ⇧)를 하나 이상 함께 눌러 주세요."
                return nil
            }

            let candidate = HotKeyConfig(keyCode: UInt32(event.keyCode), carbonModifiers: mods)
            stopRecording(restoreHotKey: false)
            store.updateHotKey(candidate)
            return nil
        }
    }

    private func stopRecording(restoreHotKey: Bool) {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        guard isRecording else { return }
        isRecording = false
        if restoreHotKey {
            store.onRecordingStateChanged?(false)
        }
    }
}
