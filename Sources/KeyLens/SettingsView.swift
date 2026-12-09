import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Bindable var store: SettingsStore
    @State private var isRecording = false
    @State private var keyMonitor: Any?
    @State private var extensionStatusMessage: String?
    @State private var extensionStatusIsError = false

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

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                Text("확장 단축키 (.keyclu)")
                    .font(.headline)

                HStack(spacing: 10) {
                    Button(".keyclu 가져오기…") {
                        importKeyCluFiles()
                    }
                    .buttonStyle(.bordered)

                    Button("확장 폴더 열기") {
                        openExtensionsFolder()
                    }
                    .buttonStyle(.bordered)
                }

                if let status = extensionStatusMessage {
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(extensionStatusIsError ? .red : .secondary)
                } else {
                    Text("KeyCluExtensions에 없는 앱은 HUD의 '확장 편집'으로 .keyclu 파일을 만들어 추가할 수 있습니다.")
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

    private func importKeyCluFiles() {
        let panel = NSOpenPanel()
        panel.title = ".keyclu 확장 파일 가져오기"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        var allowedTypes: [UTType] = [.json]
        if let keyCluType = UTType(filenameExtension: "keyclu") {
            allowedTypes.insert(keyCluType, at: 0)
        }
        panel.allowedContentTypes = allowedTypes

        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }

        var importedCount = 0
        var lastError: String?
        for url in panel.urls {
            do {
                _ = try LocalKeymapLoader.importKeyCluFile(from: url)
                importedCount += 1
            } catch {
                lastError = "\(url.lastPathComponent): \(error.localizedDescription)"
            }
        }

        if importedCount > 0, let lastError {
            extensionStatusIsError = true
            extensionStatusMessage = "\(importedCount)개 가져옴, 일부 실패 (\(lastError))"
        } else if importedCount > 0 {
            extensionStatusIsError = false
            extensionStatusMessage = "\(importedCount)개 확장 파일을 가져왔습니다."
        } else if let lastError {
            extensionStatusIsError = true
            extensionStatusMessage = "가져오기 실패: \(lastError)"
        }
    }

    private func openExtensionsFolder() {
        let dir = LocalKeymapLoader.extensionsDirectoryURL()
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            NSWorkspace.shared.open(dir)
            extensionStatusIsError = false
            extensionStatusMessage = nil
        } catch {
            extensionStatusIsError = true
            extensionStatusMessage = "확장 폴더를 열 수 없습니다: \(error.localizedDescription)"
        }
    }
}
