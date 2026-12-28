import Carbon
import Foundation

/// Action emitted by safe global Carbon hotkeys.
/// Uses `RegisterEventHotKey` exclusively — NO `CGEventTap`, NO Accessibility requirement,
/// ZERO interference with mouse button 2 or the live `m575-voice-helper` daemon, and NO bare ESC!
public enum MagnifierHotkeyAction: UInt32, CaseIterable, Sendable {
    case toggleEnabled = 1       // ⌥⌘Z
    case enlargeArea = 2         // ⌥⌘]  (Primary: expand reading pane)
    case shrinkArea = 3          // ⌥⌘[  (Primary: shrink reading pane)
    case togglePin = 4           // ⌥⌘P  (Primary: pin pane in place / follow cursor)
    case zoomIn = 5              // ⌥⌘=  (Secondary: zoom +0.1×)
    case zoomOut = 6             // ⌥⌘-  (Secondary: zoom -0.1×)
    case toggleControlPanel = 7  // ⌥⌘,
    case resetZoom = 8           // ⌥⌘0  (Reset zoom to default 1.25×)

    public var keyCode: UInt32 {
        switch self {
        case .toggleEnabled: return UInt32(kVK_ANSI_Z)
        case .enlargeArea: return UInt32(kVK_ANSI_RightBracket)
        case .shrinkArea: return UInt32(kVK_ANSI_LeftBracket)
        case .togglePin: return UInt32(kVK_ANSI_P)
        case .zoomIn: return UInt32(kVK_ANSI_Equal)
        case .zoomOut: return UInt32(kVK_ANSI_Minus)
        case .toggleControlPanel: return UInt32(kVK_ANSI_Comma)
        case .resetZoom: return UInt32(kVK_ANSI_0)
        }
    }

    public var modifiers: UInt32 {
        UInt32(optionKey | cmdKey)
    }

    public var isMagnifierAction: Bool {
        self != .toggleControlPanel
    }

    public var shortcutLabel: String {
        switch self {
        case .toggleEnabled: return "⌥⌘Z"
        case .enlargeArea: return "⌥⌘]"
        case .shrinkArea: return "⌥⌘["
        case .togglePin: return "⌥⌘P"
        case .zoomIn: return "⌥⌘="
        case .zoomOut: return "⌥⌘-"
        case .toggleControlPanel: return "⌥⌘,"
        case .resetZoom: return "⌥⌘0"
        }
    }
}

public final class MagnifierHotkeyManager {
    private static let signature: OSType = 0x4D41474E // 'MAGN'

    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRefs: [EventHotKeyRef] = []
    public private(set) var registeredActions: Set<MagnifierHotkeyAction> = []
    public var onAction: ((MagnifierHotkeyAction) -> Void)?

    public init() {}

    deinit {
        unregisterAll()
    }

    public func registerAll(includeMagnifierHotkeys: Bool = true) {
        unregisterAll()

        let actionsToRegister = MagnifierHotkeyAction.allCases.filter { action in
            includeMagnifierHotkeys || !action.isMagnifierAction
        }
        guard !actionsToRegister.isEmpty else { return }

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

        for action in actionsToRegister {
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
                registeredActions.insert(action)
            }
        }
    }

    public func unregisterAll() {
        for ref in hotKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        registeredActions.removeAll()
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
            eventHandlerRef = nil
        }
    }
}
