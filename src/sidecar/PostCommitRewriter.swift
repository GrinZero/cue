import Cocoa
import CoreGraphics

enum VirtualKey {
    static let ansiA: CGKeyCode = 0
    static let ansiS: CGKeyCode = 1
    static let ansiZ: CGKeyCode = 6
    static let ansiX: CGKeyCode = 7
    static let ansiC: CGKeyCode = 8
    static let ansiV: CGKeyCode = 9
    static let returnKey: CGKeyCode = 36
    static let deleteKey: CGKeyCode = 51
    static let f3Key: CGKeyCode = 99
    static let f1Key: CGKeyCode = 122
}

struct KeyStrokeRecord: Equatable, Sendable {
    let keyCode: CGKeyCode
    let flagsRaw: UInt64

    var flags: CGEventFlags { CGEventFlags(rawValue: flagsRaw) }
}

protocol KeyEventPosting {
    func postKeyTap(keyCode: CGKeyCode, flags: CGEventFlags)
    func sleepMs(_ ms: Int)
}

protocol PasteboardControlling {
    func setString(_ text: String)
    func getString() -> String?
}

protocol FrontmostAppQuerying {
    func currentFrontmostPid() -> pid_t
}

final class SystemKeyEventPoster: KeyEventPosting {
    private let source = CGEventSource(stateID: .hidSystemState)

    func postKeyTap(keyCode: CGKeyCode, flags: CGEventFlags) {
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            return
        }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        usleep(4_000)
        up.post(tap: .cghidEventTap)
    }

    func sleepMs(_ ms: Int) {
        guard ms > 0 else { return }
        usleep(useconds_t(ms) * 1000)
    }
}

final class SystemPasteboardController: PasteboardControlling {
    func setString(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    func getString() -> String? {
        NSPasteboard.general.string(forType: .string)
    }
}

final class SystemFrontmostAppProvider: FrontmostAppQuerying {
    func currentFrontmostPid() -> pid_t {
        AXHelper.currentFrontmostPid()
    }
}

struct RewriteOutcome: Equatable, Sendable {
    let executed: Bool
    let command: VoiceCommand
    let backspacesSent: Int
    let restoredSelection: Bool
    let hudMessage: String?
    let abortReason: String?
}

/// Post-Commit Rewriter:
/// 1. If `PASS_DICTATION`: completely silent, touches nothing.
/// 2. If high-confidence command:
///    - Re-verifies frontmost app PID still matches `t = 0ms` snapshot when erasing text.
///    - Sends exact `insertedText.count` clean `⌫ Backspace` taps (with empty modifiers!) so
///      WeType's committed command text is erased cleanly in both native Cocoa and Chromium/Electron.
///    - Executes the target command (including lossless selection copy/restore for `COPY` and
///      selection capture for `CUT`).
final class PostCommitRewriter {
    private let keyPoster: KeyEventPosting
    private let pasteboard: PasteboardControlling
    private let appQuery: FrontmostAppQuerying
    private let backspaceDelayMs: Int
    private let postBackspaceSettleMs: Int

    init(
        keyPoster: KeyEventPosting = SystemKeyEventPoster(),
        pasteboard: PasteboardControlling = SystemPasteboardController(),
        appQuery: FrontmostAppQuerying = SystemFrontmostAppProvider(),
        backspaceDelayMs: Int = 12,
        postBackspaceSettleMs: Int = 35
    ) {
        self.keyPoster = keyPoster
        self.pasteboard = pasteboard
        self.appQuery = appQuery
        self.backspaceDelayMs = backspaceDelayMs
        self.postBackspaceSettleMs = postBackspaceSettleMs
    }

    func execute(
        command: VoiceCommand,
        snapshotPid: pid_t,
        beforeSelectedText: String?,
        insertedText: String
    ) -> RewriteOutcome {
        guard command != .passDictation else {
            return RewriteOutcome(
                executed: false, command: .passDictation,
                backspacesSent: 0, restoredSelection: false,
                hudMessage: nil, abortReason: nil
            )
        }

        let deleteCount = insertedText.count

        // Safety gate: when erasing characters from an input field, verify the frontmost app has not changed!
        if deleteCount > 0 && snapshotPid > 0 {
            let currentPid = appQuery.currentFrontmostPid()
            if currentPid != snapshotPid {
                SidecarLogger.shared.warn("Aborting rewrite(\(command.canonicalName)): frontmost PID changed \(snapshotPid) -> \(currentPid)")
                return RewriteOutcome(
                    executed: false, command: command,
                    backspacesSent: 0, restoredSelection: false,
                    hudMessage: nil, abortReason: "frontmost_app_changed"
                )
            }
        }

        // Step 1: Erase WeType's committed command characters with exact N × ⌫ Backspace (clean [] flags).
        if deleteCount > 0 {
            for i in 0..<deleteCount {
                keyPoster.postKeyTap(keyCode: VirtualKey.deleteKey, flags: [])
                if i + 1 < deleteCount {
                    keyPoster.sleepMs(backspaceDelayMs)
                }
            }
            keyPoster.sleepMs(postBackspaceSettleMs)
        }

        // Step 2: Execute command-specific action.
        var restoredSelection = false
        var hudMsg = command.hudLabel

        switch command {
        case .passDictation:
            break

        case .paste:
            keyPoster.postKeyTap(keyCode: VirtualKey.ansiV, flags: [.maskCommand])

        case .pasteAndSend:
            keyPoster.postKeyTap(keyCode: VirtualKey.ansiV, flags: [.maskCommand])
            keyPoster.sleepMs(70)
            keyPoster.postKeyTap(keyCode: VirtualKey.returnKey, flags: [])

        case .copy:
            if let origSelection = beforeSelectedText, !origSelection.isEmpty {
                // User had selected text before Fn Down; WeType overwrote it with e.g. "复制。".
                // 1) Write original selection directly to NSPasteboard (Copy completed!)
                // 2) After erasing "复制。", paste original selection cleanly back into place!
                pasteboard.setString(origSelection)
                if deleteCount > 0 {
                    keyPoster.sleepMs(15)
                    keyPoster.postKeyTap(keyCode: VirtualKey.ansiV, flags: [.maskCommand])
                    restoredSelection = true
                    hudMsg = "⚡ 复制 ⌘C · 已恢复选区"
                }
            } else {
                // No captured pre-selection (e.g. non-AX surface or desktop): directly send ⌘C.
                keyPoster.postKeyTap(keyCode: VirtualKey.ansiC, flags: [.maskCommand])
            }

        case .cut:
            if let origSelection = beforeSelectedText, !origSelection.isEmpty {
                // Write original selection to pasteboard. Since WeType replaced it and we just
                // backspaced WeType's text away, the original selection is cleanly cut!
                pasteboard.setString(origSelection)
                if deleteCount == 0 {
                    // Selection wasn't overwritten by WeType (e.g. no text inserted): also send ⌘X
                    keyPoster.postKeyTap(keyCode: VirtualKey.ansiX, flags: [.maskCommand])
                }
            } else {
                keyPoster.postKeyTap(keyCode: VirtualKey.ansiX, flags: [.maskCommand])
            }

        case .selectAll:
            keyPoster.postKeyTap(keyCode: VirtualKey.ansiA, flags: [.maskCommand])

        case .undo:
            keyPoster.postKeyTap(keyCode: VirtualKey.ansiZ, flags: [.maskCommand])

        case .redo:
            keyPoster.postKeyTap(keyCode: VirtualKey.ansiZ, flags: [.maskCommand, .maskShift])

        case .pinImage:
            keyPoster.postKeyTap(keyCode: VirtualKey.f3Key, flags: [.maskSecondaryFn])

        case .screenshot:
            keyPoster.postKeyTap(keyCode: VirtualKey.f1Key, flags: [.maskSecondaryFn])

        case .enter:
            keyPoster.postKeyTap(keyCode: VirtualKey.returnKey, flags: [])

        case .newline:
            keyPoster.postKeyTap(keyCode: VirtualKey.returnKey, flags: [.maskShift])

        case .save:
            keyPoster.postKeyTap(keyCode: VirtualKey.ansiS, flags: [.maskCommand])
        }

        return RewriteOutcome(
            executed: true,
            command: command,
            backspacesSent: deleteCount,
            restoredSelection: restoredSelection,
            hudMessage: hudMsg,
            abortReason: nil
        )
    }
}
