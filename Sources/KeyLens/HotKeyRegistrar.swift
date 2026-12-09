import Carbon.HIToolbox
import Foundation
import os

final class HotKeyRegistrar {
    private static let logger = Logger(subsystem: "com.manuel71.KeyLens", category: "HotKey")
    private static let signature: OSType = 0x4B4C_4E53 // 'KLNS'
    private static let hotKeyID: UInt32 = 1

    private let onTrigger: () -> Void
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?

    init(onTrigger: @escaping () -> Void) {
        self.onTrigger = onTrigger
    }

    @discardableResult
    func register(config: HotKeyConfig = .default) -> Bool {
        unregister()

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let userData = Unmanaged.passUnretained(self).toOpaque()
        let handlerStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let event, let userData else {
                    return OSStatus(eventNotHandledErr)
                }

                var triggeredID = EventHotKeyID()
                let paramStatus = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &triggeredID
                )
                guard paramStatus == noErr,
                      triggeredID.signature == HotKeyRegistrar.signature,
                      triggeredID.id == HotKeyRegistrar.hotKeyID else {
                    return OSStatus(eventNotHandledErr)
                }

                let registrar = Unmanaged<HotKeyRegistrar>.fromOpaque(userData).takeUnretainedValue()
                MainActor.assumeIsolated {
                    registrar.onTrigger()
                }
                return noErr
            },
            1,
            &eventType,
            userData,
            &eventHandlerRef
        )

        guard handlerStatus == noErr else {
            Self.logger.error("Failed to install hot key handler: \(handlerStatus)")
            return false
        }

        let id = EventHotKeyID(signature: Self.signature, id: Self.hotKeyID)
        let registerStatus = RegisterEventHotKey(
            config.keyCode,
            config.normalizedModifiers,
            id,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )

        guard registerStatus == noErr else {
            Self.logger.error("Failed to register \(config.displayString, privacy: .public) hot key: \(registerStatus)")
            unregister()
            return false
        }

        return true
    }

    func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }
}
