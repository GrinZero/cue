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

struct PasteboardSnapshot: Equatable {
    let items: [[NSPasteboard.PasteboardType: Data]]
}

protocol KeyEventPosting {
    func postKeyTap(keyCode: CGKeyCode, flags: CGEventFlags)
    func sleepMs(_ ms: Int)
}

protocol PasteboardControlling {
    func setString(_ text: String)
    func getString() -> String?
    func saveSnapshot() -> PasteboardSnapshot
    func restoreSnapshot(_ snapshot: PasteboardSnapshot)
}

protocol TargetElementVerifying {
    func verifyTarget(snapshot: AXTextSnapshot, expectedValue: String, expectedCaretUTF16: Int) -> TargetVerificationResult
    func readCurrentValue(for snapshot: AXTextSnapshot) -> String?
    func restoreSelectedRange(_ range: CFRange, for snapshot: AXTextSnapshot)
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

    func saveSnapshot() -> PasteboardSnapshot {
        let pb = NSPasteboard.general
        var captured: [[NSPasteboard.PasteboardType: Data]] = []
        if let items = pb.pasteboardItems {
            for item in items {
                var dict: [NSPasteboard.PasteboardType: Data] = [:]
                for t in item.types {
                    if let d = item.data(forType: t) {
                        dict[t] = d
                    }
                }
                if !dict.isEmpty {
                    captured.append(dict)
                }
            }
        }
        return PasteboardSnapshot(items: captured)
    }

    func restoreSnapshot(_ snapshot: PasteboardSnapshot) {
        let pb = NSPasteboard.general
        pb.clearContents()
        guard !snapshot.items.isEmpty else { return }
        var newItems: [NSPasteboardItem] = []
        for dict in snapshot.items {
            let item = NSPasteboardItem()
            for (t, d) in dict {
                item.setData(d, forType: t)
            }
            newItems.append(item)
        }
        pb.writeObjects(newItems)
    }
}

final class SystemTargetElementVerifier: TargetElementVerifying {
    func verifyTarget(snapshot: AXTextSnapshot, expectedValue: String, expectedCaretUTF16: Int) -> TargetVerificationResult {
        AXHelper.verifyTarget(
            snapshot: snapshot,
            expectedValue: expectedValue,
            expectedCaretUTF16: expectedCaretUTF16
        )
    }

    func readCurrentValue(for snapshot: AXTextSnapshot) -> String? {
        AXHelper.readCurrentValue(for: snapshot)
    }

    func restoreSelectedRange(_ range: CFRange, for snapshot: AXTextSnapshot) {
        AXHelper.restoreSelectedRange(range, for: snapshot)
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

/// Post-Commit Rewriter with full P0-2 & P0-3 safety guarantees:
/// 1. If `PASS_DICTATION`: completely silent, touches nothing.
/// 2. P0-2: Before sending ANY backspace, requires `diff.isIntegrityValid` AND re-verifies live
///    frontmost PID, focused AX element identity (`CFEqual`), complete `AXValue`, and collapsed caret position.
/// 3. P0-3: For ALL non-replacing commands (`COPY`, `SAVE`, `PIN_IMAGE`, `SCREENSHOT`, `SELECT_ALL`,
///    `UNDO`, `REDO`, `ENTER`, `NEWLINE`) when `beforeSelectedText` was overwritten by WeType:
///    - Erases WeType's command characters (`N × ⌫`),
///    - Restores `beforeSelectedText` back into the editor (preserving user's clipboard for non-COPY commands),
///    - Reads back `AXValue` to VERIFY `currentValue == snapshot.beforeValue`,
///    - If read-back verification fails, ABORTS the follow-up shortcut (`⌘S`, `F3`, `F1`, etc.) so a
///      corrupted/truncated document is NEVER saved or acted upon!
final class PostCommitRewriter {
    private let keyPoster: KeyEventPosting
    private let pasteboard: PasteboardControlling
    private let targetVerifier: TargetElementVerifying
    private let backspaceDelayMs: Int
    private let postBackspaceSettleMs: Int
    private let restorePollStepMs: Int

    init(
        keyPoster: KeyEventPosting = SystemKeyEventPoster(),
        pasteboard: PasteboardControlling = SystemPasteboardController(),
        targetVerifier: TargetElementVerifying = SystemTargetElementVerifier(),
        backspaceDelayMs: Int = 12,
        postBackspaceSettleMs: Int = 35,
        restorePollStepMs: Int = 20
    ) {
        self.keyPoster = keyPoster
        self.pasteboard = pasteboard
        self.targetVerifier = targetVerifier
        self.backspaceDelayMs = backspaceDelayMs
        self.postBackspaceSettleMs = postBackspaceSettleMs
        self.restorePollStepMs = restorePollStepMs
    }

    func execute(
        command: VoiceCommand,
        snapshot: AXTextSnapshot,
        diff: TextDiffResult,
        expectedAfterValue: String?
    ) -> RewriteOutcome {
        guard command != .passDictation else {
            return RewriteOutcome(
                executed: false, command: .passDictation,
                backspacesSent: 0, restoredSelection: false,
                hudMessage: nil, abortReason: nil
            )
        }

        let deleteCount = diff.charCount

        // P0-2 Gate 1: Refuse to rewrite if diff failed integrity check (e.g. cursor moved mid-speech!)
        if !diff.isIntegrityValid {
            let reason = diff.integrityFailureReason ?? "diff_integrity_invalid"
            SidecarLogger.shared.warn("Aborting rewrite(\(command.canonicalName)): \(reason)")
            return RewriteOutcome(
                executed: false, command: command,
                backspacesSent: 0, restoredSelection: false,
                hudMessage: nil, abortReason: reason
            )
        }

        // P0-2 Gate 2: Re-verify live frontmost PID, exact AX element, AXValue, and collapsed caret BEFORE backspacing!
        if deleteCount > 0 {
            guard let expectedVal = expectedAfterValue else {
                return RewriteOutcome(
                    executed: false, command: command,
                    backspacesSent: 0, restoredSelection: false,
                    hudMessage: nil, abortReason: "missing_expected_after_value"
                )
            }
            let verification = targetVerifier.verifyTarget(
                snapshot: snapshot,
                expectedValue: expectedVal,
                expectedCaretUTF16: diff.expectedCaretUTF16
            )
            if case .failed(let reason) = verification {
                SidecarLogger.shared.warn("Aborting rewrite(\(command.canonicalName)): target verification failed (\(reason))")
                return RewriteOutcome(
                    executed: false, command: command,
                    backspacesSent: 0, restoredSelection: false,
                    hudMessage: nil, abortReason: reason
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

        // Step 2 (P0-3): Restore overwritten `beforeSelectedText` + read-back verify for ALL non-replacing commands!
        var restoredSelection = false
        var hudMsg = command.hudLabel

        let origSelection = snapshot.beforeSelectedText
        let hasOverwrittenSelection = (deleteCount > 0) && (origSelection?.isEmpty == false)

        if hasOverwrittenSelection, let origSel = origSelection, !command.replacesOriginalSelection {
            if command == .copy {
                // COPY: put original selection on clipboard (desired result!) and paste it back into place.
                pasteboard.setString(origSel)
                keyPoster.sleepMs(15)
                keyPoster.postKeyTap(keyCode: VirtualKey.ansiV, flags: [.maskCommand])

                let verified = verifyRestoredValue(snapshot: snapshot)
                if verified {
                    if let origRange = snapshot.beforeRange {
                        targetVerifier.restoreSelectedRange(origRange, for: snapshot)
                    }
                    restoredSelection = true
                    hudMsg = "⚡ 复制 ⌘C · 已恢复选区"
                } else {
                    SidecarLogger.shared.warn("COPY wrote original selection to clipboard, but read-back verification of text restore failed.")
                }
                return RewriteOutcome(
                    executed: true,
                    command: .copy,
                    backspacesSent: deleteCount,
                    restoredSelection: restoredSelection,
                    hudMessage: hudMsg,
                    abortReason: nil
                )
            } else {
                // Non-COPY, non-replacing command (SAVE, PIN_IMAGE, SCREENSHOT, SELECT_ALL, UNDO, REDO, ENTER, NEWLINE):
                // Preserve user's clipboard (critical for F3 image pin!), paste back original selection,
                // read-back verify FULL document restoration, restore user's clipboard, and ONLY THEN fire shortcut!
                let savedClip = pasteboard.saveSnapshot()
                pasteboard.setString(origSel)
                keyPoster.sleepMs(15)
                keyPoster.postKeyTap(keyCode: VirtualKey.ansiV, flags: [.maskCommand])

                let verified = verifyRestoredValue(snapshot: snapshot)
                // Always restore user's original clipboard before either proceeding or aborting!
                pasteboard.restoreSnapshot(savedClip)

                guard verified else {
                    SidecarLogger.shared.error(
                        "ABORTING \(command.canonicalName): failed to verify original selection restore; " +
                        "refusing to fire shortcut on potentially truncated document!"
                    )
                    return RewriteOutcome(
                        executed: false,
                        command: command,
                        backspacesSent: deleteCount,
                        restoredSelection: false,
                        hudMessage: nil,
                        abortReason: "selection_restore_verification_failed"
                    )
                }

                if let origRange = snapshot.beforeRange {
                    targetVerifier.restoreSelectedRange(origRange, for: snapshot)
                }
                restoredSelection = true
                hudMsg = "\(command.hudLabel) · 已复原选区"
            }
        }

        // Step 3: Dispatch target command shortcut.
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
            if let origSel = origSelection, !origSel.isEmpty {
                // Non-overwritten selection (deleteCount == 0): write directly to pasteboard.
                pasteboard.setString(origSel)
            } else {
                keyPoster.postKeyTap(keyCode: VirtualKey.ansiC, flags: [.maskCommand])
            }

        case .cut:
            if let origSel = origSelection, !origSel.isEmpty {
                pasteboard.setString(origSel)
                if deleteCount == 0 {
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

    /// Safely erases WeType's committed command text (with full P0-2 / P0-3 verification and selection restore)
    /// without dispatching any system shortcut — used for in-app intents such as controlling the Boundless Magnifier.
    func eraseCommittedUtteranceOnly(
        snapshot: AXTextSnapshot,
        diff: TextDiffResult,
        expectedAfterValue: String?
    ) -> (ok: Bool, backspacesSent: Int, abortReason: String?) {
        let deleteCount = diff.charCount
        guard deleteCount > 0 else {
            return (true, 0, nil)
        }
        guard diff.isIntegrityValid else {
            return (false, 0, diff.integrityFailureReason ?? "diff_integrity_invalid")
        }
        guard let expectedVal = expectedAfterValue else {
            return (false, 0, "missing_expected_after_value")
        }
        let verification = targetVerifier.verifyTarget(
            snapshot: snapshot,
            expectedValue: expectedVal,
            expectedCaretUTF16: diff.expectedCaretUTF16
        )
        if case .failed(let reason) = verification {
            return (false, 0, reason)
        }

        for i in 0..<deleteCount {
            keyPoster.postKeyTap(keyCode: VirtualKey.deleteKey, flags: [])
            if i + 1 < deleteCount {
                keyPoster.sleepMs(backspaceDelayMs)
            }
        }
        keyPoster.sleepMs(postBackspaceSettleMs)

        if let origSel = snapshot.beforeSelectedText, !origSel.isEmpty {
            let savedClip = pasteboard.saveSnapshot()
            pasteboard.setString(origSel)
            keyPoster.sleepMs(15)
            keyPoster.postKeyTap(keyCode: VirtualKey.ansiV, flags: [.maskCommand])
            let verified = verifyRestoredValue(snapshot: snapshot)
            pasteboard.restoreSnapshot(savedClip)
            if verified, let origRange = snapshot.beforeRange {
                targetVerifier.restoreSelectedRange(origRange, for: snapshot)
            }
        }
        return (true, deleteCount, nil)
    }

    /// Polls `targetVerifier.readCurrentValue` (up to 6 × 20ms = 120ms) to confirm `beforeValue`
    /// has been losslessly restored before firing any follow-up shortcut like `⌘S`.
    private func verifyRestoredValue(snapshot: AXTextSnapshot) -> Bool {
        guard let expectedOriginal = snapshot.beforeValue else { return false }
        for attempt in 0..<6 {
            if attempt > 0 {
                keyPoster.sleepMs(restorePollStepMs)
            }
            if let current = targetVerifier.readCurrentValue(for: snapshot), current == expectedOriginal {
                return true
            }
        }
        return false
    }
}
