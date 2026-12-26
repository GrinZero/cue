import Carbon
import Foundation

/// Action emitted by safe global Carbon hotkeys.
/// Uses `RegisterEventHotKey` exclusively — NO `CGEventTap`, NO Accessibility requirement,
/// ZERO interference with mouse button 2 or the live `m575-voice-helper` daemon, and NO bare ESC!
public enum MagnifierHotkeyAction: UInt32, CaseIterable, Sendable {
    case toggleEnabled = 1       // ⌥⌘Z
    case zoomIn = 2              // ⌥⌘=
    case zoomOut = 3             // ⌥⌘-
    case enlargeArea = 4         // ⌥⌘]
    case shrinkArea = 5          // ⌥⌘[
    case toggleControlPanel = 6  // ⌥⌘,

    public var keyCode: UInt32 {
        switch self {
        case .toggleEnabled: return UInt32(kVK_ANSI_Z)
        case .zoomIn: return UInt32(kVK_ANSI_Equal)
        case .zoomOut: return UInt32(kVK_ANSI_Minus)
        case .enlargeArea: return UInt32(kVK_ANSI_RightBracket)
        case .shrinkArea: return UInt32(kVK_ANSI_LeftBracket)
        case .toggleControlPanel: return UInt32(kVK_ANSI_Comma)
        }
    }

    public var modifiers: UInt32 {
        UInt32(optionKey | cmdKey)
    }

    public var shortcutLabel: String {
        switch self {
        case .toggleEnabled: return "⌥⌘Z"
        case .zoomIn: return "⌥⌘="
        case .zoomOut: return "⌥⌘-"
        case .enlargeArea: return "⌥⌘]"
        case .shrinkArea: return "⌥⌘["
        case .toggleControlPanel: return "⌥⌘,"
        }
    }
}

public final class MagnifierHotkeyManager {
    private static let signature: OSType = 0x4D41474E // 'MAGN'

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [EventHotKeyRef] = []
    public var onAction: ((MagnifierHotkeyAction) -> Void)?

    public init() {}

    deinit {
        unregisterAll()
    }

    public func registerAll() {
        unregisterAll()

        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let event = event, let userData = userData else {
                    return OSStatus(eventNotHandledErr)
                }
                var hotKeyID = EventHotKeyID()
                let err = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard err == noErr,
                      hotKeyID.signature == MagnifierHotkeyManager.signature,
                      let action = MagnifierHotkeyAction(rawValue: hotKeyID.id) else {
                    return OSStatus(eventNotHandledErr)
                }
                let manager = Unmanaged<MagnifierHotkeyManager>.fromOpaque(userData).takeUnretainedValue()
                DispatchQueue.main.async {
                    manager.onAction?(action)
                }
                return noErr
            },
            1,
            &eventSpec,
            selfPtr,
            &eventHandlerRef
        )

        guard status == noErr else { return }

        for action in MagnifierHotkeyAction.allCases {
            var ref: EventHotKeyRef?
            let hotKeyID = EventHotKeyID(signature: Self.signature, id: action.rawValue)
            let regErr = RegisterEventHotKey(
                action.keyCode,
                action.modifiers,
                hotKeyID,
                GetApplicationEventTarget(),
                0,
                &ref
            )
            if regErr == noErr, let r = ref {
                hotKeyRefs.append(r)
            }
        }
    }

    public func unregisterAll() {
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
    }
}
