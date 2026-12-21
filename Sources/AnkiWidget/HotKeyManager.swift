import Carbon
import Foundation

enum StudyHotKeyAction: Sendable {
    case toggleVisibility
    case revealAnswer
    case submitEase(Int)
    case undo
}

final class HotKeyManager {
    private var bossHotKeyRef: EventHotKeyRef?
    private var studyHotKeyRefs: [EventHotKeyRef] = []
    private var eventHandlerRef: EventHandlerRef?
    private let onAction: @MainActor (StudyHotKeyAction) -> Void

    init(onAction: @escaping @MainActor (StudyHotKeyAction) -> Void) {
        self.onAction = onAction
    }

    deinit {
        unregisterAll()
    }

    func installHandlerIfNeeded() {
        guard eventHandlerRef == nil else { return }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let userData, let event else { return noErr }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr else { return noErr }

                let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                let action: StudyHotKeyAction?
                switch hotKeyID.id {
                case 1: action = .toggleVisibility
                case 2, 10: action = .revealAnswer
                case 3, 8: action = .submitEase(1)
                case 4: action = .submitEase(2)
                case 5, 9: action = .submitEase(3)
                case 6: action = .submitEase(4)
                case 7: action = .undo
                default: action = nil
                }

                if let action {
                    Task { @MainActor in
                        manager.onAction(action)
                    }
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )
    }

    /// Registers Option + Space as global Boss Key
    func registerBossHotKey() {
        installHandlerIfNeeded()
        if let bossHotKeyRef {
            UnregisterEventHotKey(bossHotKeyRef)
            self.bossHotKeyRef = nil
        }

        let hotKeyID = EventHotKeyID(signature: OSType(0x414E4B49), id: 1) // 'ANKI'
        RegisterEventHotKey(
            UInt32(kVK_Space),
            UInt32(optionKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &bossHotKeyRef
        )
    }

    /// Registers 1, 2, 3 (incl. keypad) and Cmd+Z globally while widget is visible
    func registerStudyHotKeys() {
        unregisterStudyHotKeys()
        installHandlerIfNeeded()

        let mappings: [(UInt32, UInt32, UInt32)] = [
            (2, UInt32(kVK_ANSI_2), 0),
            (10, UInt32(kVK_ANSI_Keypad2), 0),
            (3, UInt32(kVK_ANSI_1), 0),
            (5, UInt32(kVK_ANSI_3), 0),
            (7, UInt32(kVK_ANSI_Z), UInt32(cmdKey)),
            (8, UInt32(kVK_ANSI_Keypad1), 0),
            (9, UInt32(kVK_ANSI_Keypad3), 0)
        ]

        for (id, keyCode, modifiers) in mappings {
            var ref: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: OSType(0x414E4B49), id: id)
            let status = RegisterEventHotKey(
                keyCode,
                modifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &ref
            )
            if status == noErr, let ref {
                studyHotKeyRefs.append(ref)
            }
        }
    }

    func unregisterStudyHotKeys() {
        for ref in studyHotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        studyHotKeyRefs.removeAll()
    }

    func unregisterAll() {
        unregisterStudyHotKeys()
        if let bossHotKeyRef {
            UnregisterEventHotKey(bossHotKeyRef)
            self.bossHotKeyRef = nil
        }
        if let eventHandlerRef {
            RemoveEventHandler(eventHandlerRef)
            self.eventHandlerRef = nil
        }
    }
}
