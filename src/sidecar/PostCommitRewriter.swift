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
    let changeCount: Int
    let items: [[NSPasteboard.PasteboardType: Data]]
    let wasTruncated: Bool
    let totalBytes: Int

    init(
        items: [[NSPasteboard.PasteboardType: Data]],
        changeCount: Int = 0,
        wasTruncated: Bool = false,
        totalBytes: Int? = nil
    ) {
        self.changeCount = changeCount
        self.items = items
        self.wasTruncated = wasTruncated
        self.totalBytes = totalBytes ?? items.reduce(0) { sum, dict in
            sum + dict.values.reduce(0) { $0 + $1.count }
        }
    }

    var isEmpty: Bool { items.isEmpty }
    /// Never wipe a user's clipboard back to empty if the snapshot skipped oversized payloads.
    var canRestoreSafely: Bool { !items.isEmpty || !wasTruncated }
}

protocol KeyEventPosting {
    func postKeyTap(keyCode: CGKeyCode, flags: CGEventFlags)
    func sleepMs(_ ms: Int)
}

protocol PasteboardControlling {
    var changeCount: Int { get }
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
    /// Bounded limits so `t=0ms` `Fn Down` snapshots stay fast (`<1ms` for typical text/URL/image payloads)
    /// while preserving multi-UTI fidelity (text, file URLs, PNG/JPEG/TIFF, RTF, HTML).
    static let maxItems = 16
    static let maxPerTypeBytes = 4 * 1024 * 1024
    static let maxTotalBytes = 8 * 1024 * 1024

    private static let priorityTypes: [NSPasteboard.PasteboardType] = [
        .string,
        .fileURL,
        .URL,
        .png,
        NSPasteboard.PasteboardType("public.jpeg"),
        .rtf,
        .html,
        .tiff,
    ]

    var changeCount: Int {
        NSPasteboard.general.changeCount
    }

    func setString(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    func getString() -> String? {
        NSPasteboard.general.string(forType: .string)
    }

    func saveSnapshot() -> PasteboardSnapshot {
        let start = ProcessInfo.processInfo.systemUptime
        let pb = NSPasteboard.general
        let cc = pb.changeCount
        var captured: [[NSPasteboard.PasteboardType: Data]] = []
        var totalBytes = 0
        var wasTruncated = false

        if let items = pb.pasteboardItems {
            if items.count > Self.maxItems {
                wasTruncated = true
            }
            for item in items.prefix(Self.maxItems) {
                if totalBytes >= Self.maxTotalBytes {
                    wasTruncated = true
                    break
                }
                let dict = autoreleasepool { () -> [NSPasteboard.PasteboardType: Data] in
                    var result: [NSPasteboard.PasteboardType: Data] = [:]
                    let orderedTypes = Self.orderedSnapshotTypes(item.types)
                    var hasPNG = false
                    for t in orderedTypes {
                        let raw = t.rawValue.lowercased()
                        // Skip lazy/promised representations that could block IPC on Finder/Mail items.
                        if raw.contains("promise") || raw.contains("file-contents") {
                            wasTruncated = true
                            continue
                        }
                        if t == .tiff && hasPNG && (totalBytes + 1_048_576 > Self.maxTotalBytes) {
                            wasTruncated = true
                            continue
                        }
                        if totalBytes >= Self.maxTotalBytes {
                            wasTruncated = true
                            break
                        }
                        if let d = item.data(forType: t) {
                            if d.count > Self.maxPerTypeBytes || (totalBytes + d.count) > Self.maxTotalBytes {
                                wasTruncated = true
                                continue
                            }
                            result[t] = d
                            totalBytes += d.count
                            if t == .png { hasPNG = true }
                        }
                    }
                    return result
                }
                if !dict.isEmpty {
                    captured.append(dict)
                }
            }
        }

        let elapsedMs = (ProcessInfo.processInfo.systemUptime - start) * 1000.0
        if elapsedMs > 5.0 {
            SidecarLogger.shared.debug(String(format: "Pasteboard snapshot took %.2fms (%d bytes, truncated=%@)", elapsedMs, totalBytes, wasTruncated ? "true" : "false"))
        }
        return PasteboardSnapshot(
            items: captured,
            changeCount: cc,
            wasTruncated: wasTruncated,
            totalBytes: totalBytes
        )
    }

    func restoreSnapshot(_ snapshot: PasteboardSnapshot) {
        guard snapshot.canRestoreSafely else {
            SidecarLogger.shared.warn("Skipped clipboard restore because snapshot was truncated with no captured payloads.")
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        guard !snapshot.items.isEmpty else { return }
        var newItems: [NSPasteboardItem] = []
        newItems.reserveCapacity(snapshot.items.count)
        for dict in snapshot.items {
            let item = NSPasteboardItem()
            for (t, d) in dict {
                item.setData(d, forType: t)
            }
            newItems.append(item)
        }
        pb.writeObjects(newItems)
    }

    private static func orderedSnapshotTypes(_ types: [NSPasteboard.PasteboardType]) -> [NSPasteboard.PasteboardType] {
        var seen = Set<NSPasteboard.PasteboardType>()
        var ordered: [NSPasteboard.PasteboardType] = []
        ordered.reserveCapacity(types.count)
        for p in priorityTypes where types.contains(p) && seen.insert(p).inserted {
            ordered.append(p)
        }
        for t in types where seen.insert(t).inserted {
            ordered.append(t)
        }
        return ordered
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
    let restoredClipboard: Bool
    let hudMessage: String?
    let abortReason: String?

    init(
        executed: Bool,
        command: VoiceCommand,
        backspacesSent: Int,
        restoredSelection: Bool,
        restoredClipboard: Bool = false,
        hudMessage: String?,
        abortReason: String?
    ) {
        self.executed = executed
        self.command = command
        self.backspacesSent = backspacesSent
        self.restoredSelection = restoredSelection
        self.restoredClipboard = restoredClipboard
        self.hudMessage = hudMessage
        self.abortReason = abortReason
    }
}

struct AtomicPasteOutcome: Equatable, Sendable {
    let executed: Bool
    let backspacesSent: Int
    let pastedText: String
    let submitted: Bool
    /// Invariant: ALWAYS `false` for both GUI and Terminal/TUI atomic replacement (never emits `Cmd+Z`).
    let usedCmdZ: Bool
    let restoredClipboard: Bool
    let surfaceType: SurfaceType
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
        expectedAfterValue: String?,
        initialClipboard: PasteboardSnapshot? = nil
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
        var restoredClipboard = false
        var hudMsg = command.hudLabel

        let clipboardMutatedSinceDown: Bool = {
            guard let initial = initialClipboard else { return false }
            return pasteboard.changeCount != initial.changeCount
        }()
        let canUseInitialClipboard = clipboardMutatedSinceDown && (initialClipboard?.canRestoreSafely == true)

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
                    restoredClipboard: false,
                    hudMessage: hudMsg,
                    abortReason: nil
                )
            } else {
                // Non-COPY, non-replacing command (SAVE, PIN_IMAGE, SCREENSHOT, SELECT_ALL, UNDO, REDO, ENTER, NEWLINE):
                // Preserve user's clipboard (preferring clean t=0ms snapshot if WeType mutated it!),
                // paste back original selection, read-back verify FULL document restoration,
                // restore user's clipboard, and ONLY THEN fire shortcut!
                let savedClip: PasteboardSnapshot
                if canUseInitialClipboard, let initial = initialClipboard {
                    savedClip = initial
                    restoredClipboard = true
                } else {
                    savedClip = pasteboard.saveSnapshot()
                }
                pasteboard.setString(origSel)
                keyPoster.sleepMs(15)
                keyPoster.postKeyTap(keyCode: VirtualKey.ansiV, flags: [.maskCommand])

                let verified = verifyRestoredValue(snapshot: snapshot)
                // Always restore user's original clipboard before either proceeding or aborting!
                pasteboard.restoreSnapshot(savedClip)
                if restoredClipboard {
                    SidecarLogger.shared.info(
                        "Restored t=0ms clipboard (changeCount \(savedClip.changeCount)->\(pasteboard.changeCount)) before \(command.canonicalName)"
                    )
                }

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
                        restoredClipboard: restoredClipboard,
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
        } else if canUseInitialClipboard, let initial = initialClipboard, command != .cut {
            // WeType mutated NSPasteboard during this voice session (e.g. injected spoken command text
            // like "粘贴。"). Restore the clean t=0ms snapshot BEFORE dispatching ⌘V / ⌘V+↵ / F3 / etc.
            let mutatedChangeCount = pasteboard.changeCount
            pasteboard.restoreSnapshot(initial)
            keyPoster.sleepMs(15)
            restoredClipboard = true
            SidecarLogger.shared.info(
                "Restored t=0ms clipboard (changeCount \(initial.changeCount)->\(mutatedChangeCount)) before \(command.canonicalName)"
            )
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
            restoredClipboard: restoredClipboard,
            hudMessage: hudMsg,
            abortReason: nil
        )
    }

    /// Safely executes an extended `SystemVoiceIntent` with full P0-2 target verification,
    /// P0-3 selection restoration + read-back verification, and `t=0ms` clipboard protection.
    func executeSystemIntent(
        _ intent: SystemVoiceIntent,
        snapshot: AXTextSnapshot,
        diff: TextDiffResult,
        expectedAfterValue: String?,
        initialClipboard: PasteboardSnapshot? = nil
    ) -> RewriteOutcome {
        let deleteCount = diff.charCount

        // P0-2 Gate 1: Refuse to rewrite if diff failed integrity check
        if !diff.isIntegrityValid {
            let reason = diff.integrityFailureReason ?? "diff_integrity_invalid"
            SidecarLogger.shared.warn("Aborting rewrite(\(intent.canonicalName)): \(reason)")
            return RewriteOutcome(
                executed: false, command: .passDictation,
                backspacesSent: 0, restoredSelection: false,
                hudMessage: nil, abortReason: reason
            )
        }

        // P0-2 Gate 2: Four-way live verification BEFORE sending any backspace
        if deleteCount > 0 {
            guard let expectedVal = expectedAfterValue else {
                return RewriteOutcome(
                    executed: false, command: .passDictation,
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
                SidecarLogger.shared.warn("Aborting rewrite(\(intent.canonicalName)): target verification failed (\(reason))")
                return RewriteOutcome(
                    executed: false, command: .passDictation,
                    backspacesSent: 0, restoredSelection: false,
                    hudMessage: nil, abortReason: reason
                )
            }
        }

        // Step 1: Erase WeType's committed command characters
        if deleteCount > 0 {
            for i in 0..<deleteCount {
                keyPoster.postKeyTap(keyCode: VirtualKey.deleteKey, flags: [])
                if i + 1 < deleteCount {
                    keyPoster.sleepMs(backspaceDelayMs)
                }
            }
            keyPoster.sleepMs(postBackspaceSettleMs)
        }

        // Step 2 (P0-3): Restore overwritten original selection + read-back verify + protect clipboard
        var restoredSelection = false
        var restoredClipboard = false
        var hudMsg = intent.hudLabel

        let clipboardMutatedSinceDown: Bool = {
            guard let initial = initialClipboard else { return false }
            return pasteboard.changeCount != initial.changeCount
        }()
        let canUseInitialClipboard = clipboardMutatedSinceDown && (initialClipboard?.canRestoreSafely == true)

        let origSelection = snapshot.beforeSelectedText
        let hasOverwrittenSelection = (deleteCount > 0) && (origSelection?.isEmpty == false)

        if hasOverwrittenSelection, let origSel = origSelection, !intent.replacesOriginalSelection {
            let savedClip: PasteboardSnapshot
            if canUseInitialClipboard, let initial = initialClipboard {
                savedClip = initial
                restoredClipboard = true
            } else {
                savedClip = pasteboard.saveSnapshot()
            }
            pasteboard.setString(origSel)
            keyPoster.sleepMs(15)
            keyPoster.postKeyTap(keyCode: VirtualKey.ansiV, flags: [.maskCommand])

            let verified = verifyRestoredValue(snapshot: snapshot)
            pasteboard.restoreSnapshot(savedClip)

            guard verified else {
                SidecarLogger.shared.error(
                    "ABORTING \(intent.canonicalName): failed to verify original selection restore!"
                )
                return RewriteOutcome(
                    executed: false,
                    command: .passDictation,
                    backspacesSent: deleteCount,
                    restoredSelection: false,
                    restoredClipboard: restoredClipboard,
                    hudMessage: nil,
                    abortReason: "selection_restore_verification_failed"
                )
            }

            if let origRange = snapshot.beforeRange {
                targetVerifier.restoreSelectedRange(origRange, for: snapshot)
            }
            restoredSelection = true
            hudMsg = "\(intent.hudLabel) · 已复原选区"
        } else if canUseInitialClipboard, let initial = initialClipboard {
            pasteboard.restoreSnapshot(initial)
            keyPoster.sleepMs(15)
            restoredClipboard = true
        }

        // Step 3: Dispatch action key sequence
        for step in intent.keySteps {
            keyPoster.postKeyTap(keyCode: step.keyCode, flags: step.flags)
            if step.delayAfterMs > 0 {
                keyPoster.sleepMs(step.delayAfterMs)
            }
        }

        return RewriteOutcome(
            executed: true,
            command: .passDictation,
            backspacesSent: deleteCount,
            restoredSelection: restoredSelection,
            restoredClipboard: restoredClipboard,
            hudMessage: hudMsg,
            abortReason: nil
        )
    }

    /// Safely erases WeType's committed command text (with full P0-2 / P0-3 verification, selection restore,
    /// and t=0ms clipboard protection) without dispatching any system shortcut — used for in-app intents
    /// such as controlling the Boundless Magnifier.
    func eraseCommittedUtteranceOnly(
        snapshot: AXTextSnapshot,
        diff: TextDiffResult,
        expectedAfterValue: String?,
        initialClipboard: PasteboardSnapshot? = nil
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

        let clipboardMutated = initialClipboard.map { pasteboard.changeCount != $0.changeCount } ?? false
        let canUseInitial = clipboardMutated && (initialClipboard?.canRestoreSafely == true)

        if let origSel = snapshot.beforeSelectedText, !origSel.isEmpty {
            let savedClip = (canUseInitial ? initialClipboard : nil) ?? pasteboard.saveSnapshot()
            pasteboard.setString(origSel)
            keyPoster.sleepMs(15)
            keyPoster.postKeyTap(keyCode: VirtualKey.ansiV, flags: [.maskCommand])
            let verified = verifyRestoredValue(snapshot: snapshot)
            pasteboard.restoreSnapshot(savedClip)
            if verified, let origRange = snapshot.beforeRange {
                targetVerifier.restoreSelectedRange(origRange, for: snapshot)
            }
        } else if canUseInitial, let initial = initialClipboard {
            pasteboard.restoreSnapshot(initial)
            SidecarLogger.shared.info(
                "Restored t=0ms clipboard (changeCount \(initial.changeCount)->\(pasteboard.changeCount)) after magnifier intent erase"
            )
        }
        return (true, deleteCount, nil)
    }

    /// WeType & Terminal/TUI safe atomic replacement for Context Command Routing:
    /// - Strictly NEVER emits `Cmd+Z` (for both GUI composers and Terminal/TUI surfaces).
    /// - Verifies diff integrity & live AX target when `deleteCount > 0` and `verifyLiveTarget == true`.
    /// - Sends exact `N × Backspace` (`keyCode 51`, clean `[]` flags) matching grapheme count.
    /// - Saves/protects user clipboard (preferring clean `t=0ms` snapshot if WeType mutated it),
    ///   atomically pastes the entire slash command via `Cmd+V` (preventing `/` popup Enter-swallow),
    ///   and immediately restores the original clipboard.
    /// - Only emits `Return` after ~70ms when `submitAfter == true && !isDestructive`.
    func replaceWithAtomicPaste(
        text: String,
        submitAfter: Bool,
        isDestructive: Bool = false,
        surfaceType: SurfaceType = .guiComposer,
        snapshot: AXTextSnapshot,
        diff: TextDiffResult,
        expectedAfterValue: String?,
        initialClipboard: PasteboardSnapshot? = nil,
        verifyLiveTarget: Bool = true
    ) -> AtomicPasteOutcome {
        let effectiveSubmit = submitAfter && !isDestructive
        let deleteCount = diff.charCount

        if verifyLiveTarget && deleteCount > 0 {
            guard diff.isIntegrityValid else {
                let reason = diff.integrityFailureReason ?? "diff_integrity_invalid"
                SidecarLogger.shared.warn("Aborting atomic paste(\(text)): \(reason)")
                return AtomicPasteOutcome(
                    executed: false,
                    backspacesSent: 0,
                    pastedText: text,
                    submitted: false,
                    usedCmdZ: false,
                    restoredClipboard: false,
                    surfaceType: surfaceType,
                    abortReason: reason
                )
            }
            guard let expectedVal = expectedAfterValue else {
                return AtomicPasteOutcome(
                    executed: false,
                    backspacesSent: 0,
                    pastedText: text,
                    submitted: false,
                    usedCmdZ: false,
                    restoredClipboard: false,
                    surfaceType: surfaceType,
                    abortReason: "missing_expected_after_value"
                )
            }
            let verification = targetVerifier.verifyTarget(
                snapshot: snapshot,
                expectedValue: expectedVal,
                expectedCaretUTF16: diff.expectedCaretUTF16
            )
            if case .failed(let reason) = verification {
                SidecarLogger.shared.warn("Aborting atomic paste(\(text)): target verification failed (\(reason))")
                return AtomicPasteOutcome(
                    executed: false,
                    backspacesSent: 0,
                    pastedText: text,
                    submitted: false,
                    usedCmdZ: false,
                    restoredClipboard: false,
                    surfaceType: surfaceType,
                    abortReason: reason
                )
            }
        }

        // Step 1: Exact N × Backspace (NEVER Cmd+Z, both GUI and Terminal/TUI).
        if deleteCount > 0 {
            for i in 0..<deleteCount {
                keyPoster.postKeyTap(keyCode: VirtualKey.deleteKey, flags: [])
                if i + 1 < deleteCount {
                    keyPoster.sleepMs(backspaceDelayMs)
                }
            }
            keyPoster.sleepMs(postBackspaceSettleMs)
        }

        // Step 2: Snapshot clipboard (preferring clean t=0ms snapshot if WeType mutated it).
        let clipboardMutatedSinceDown: Bool = {
            guard let initial = initialClipboard else { return false }
            return pasteboard.changeCount != initial.changeCount
        }()
        let savedClip: PasteboardSnapshot
        if clipboardMutatedSinceDown, let initial = initialClipboard, initial.canRestoreSafely {
            savedClip = initial
        } else {
            savedClip = pasteboard.saveSnapshot()
        }

        // Step 3: Atomic paste of the entire command string (avoids char-by-char `/` completion popup swallowing Return).
        pasteboard.setString(text)
        keyPoster.sleepMs(15)
        keyPoster.postKeyTap(keyCode: VirtualKey.ansiV, flags: [.maskCommand])
        keyPoster.sleepMs(35)

        // Immediately restore user's original clipboard.
        var restoredClipboard = false
        if savedClip.canRestoreSafely {
            pasteboard.restoreSnapshot(savedClip)
            restoredClipboard = true
        }

        // Step 4: Submit with Return ONLY when allowed and strictly non-destructive.
        if effectiveSubmit {
            keyPoster.sleepMs(70)
            keyPoster.postKeyTap(keyCode: VirtualKey.returnKey, flags: [])
        }

        return AtomicPasteOutcome(
            executed: true,
            backspacesSent: deleteCount,
            pastedText: text,
            submitted: effectiveSubmit,
            usedCmdZ: false,
            restoredClipboard: restoredClipboard,
            surfaceType: surfaceType,
            abortReason: nil
        )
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
