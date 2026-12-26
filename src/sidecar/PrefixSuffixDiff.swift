import Foundation
import CoreFoundation

struct TextDiffResult: Equatable, Sendable {
    let insertedText: String
    let deletedText: String
    let charCount: Int
    let insertedUTF16Range: NSRange
    let replacedOriginalSelection: Bool
    /// True only when surrounding text outside `beforeRange` and (if known) `afterRange`
    /// satisfy strict in-place insertion invariants. When `false`, caller MUST NOT backspace!
    let isIntegrityValid: Bool
    let integrityFailureReason: String?

    var expectedCaretUTF16: Int {
        insertedUTF16Range.location + insertedUTF16Range.length
    }

    static let empty = TextDiffResult(
        insertedText: "",
        deletedText: "",
        charCount: 0,
        insertedUTF16Range: NSRange(location: 0, length: 0),
        replacedOriginalSelection: false,
        isIntegrityValid: true,
        integrityFailureReason: nil
    )

    static func invalid(_ reason: String) -> TextDiffResult {
        TextDiffResult(
            insertedText: "",
            deletedText: "",
            charCount: 0,
            insertedUTF16Range: NSRange(location: 0, length: 0),
            replacedOriginalSelection: false,
            isIntegrityValid: false,
            integrityFailureReason: reason
        )
    }
}

enum PrefixSuffixDiff {
    /// Extracts the exact substring `insertedText` that WeType committed between `beforeValue`
    /// (captured at `Fn Down`) and `afterValue` (captured after WeType stabilization).
    ///
    /// P0-2 Strict Invariants:
    /// 1. When `beforeRange` is known (whether empty caret `length == 0` OR non-empty selection `length > 0`),
    ///    the text strictly BEFORE `beforeRange.location` (`expectedLeft`) and strictly AFTER
    ///    `beforeRange.location + beforeRange.length` (`expectedRight`) MUST remain intact in `afterValue`.
    ///    If the user moved the cursor mid-utterance (e.g. `abc|abc` -> cursor moved to end -> `abcabc粘贴。`),
    ///    `expectedRight` (`"abc"`) does NOT match the suffix of `afterValue`, so diff returns
    ///    `isIntegrityValid = false ("surrounding_text_mismatch")` instead of hallucinating a deletion!
    /// 2. When `afterRange` is provided, the post-commit caret MUST be collapsed (`length == 0`)
    ///    and sit immediately at the end of the inserted span (`location == insertedUTF16Range.location + length`).
    /// 3. When `beforeRange == nil` (AX control didn't expose range), any unexpected deletion fails closed.
    static func matchesPlaceholder(beforeValue: String, candidates: [String]) -> Bool {
        let normalizedBefore = normalizePlaceholder(beforeValue)
        guard !normalizedBefore.isEmpty else { return false }
        return candidates.contains { normalizePlaceholder($0) == normalizedBefore }
    }

    private static func normalizePlaceholder(_ s: String) -> String {
        s.replacingOccurrences(of: "\u{00A0}", with: " ")
         .replacingOccurrences(of: "\r\n", with: "\n")
         .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func compute(
        beforeValue: String,
        beforeRange: CFRange?,
        afterValue: String,
        afterRange: CFRange? = nil,
        placeholderCandidates: [String] = []
    ) -> TextDiffResult {
        // Fast path: unchanged text -> nothing inserted.
        if beforeValue == afterValue {
            return .empty
        }

        let strictResult = computeStrict(
            beforeValue: beforeValue,
            beforeRange: beforeRange,
            afterValue: afterValue,
            afterRange: afterRange
        )

        if strictResult.isIntegrityValid {
            return strictResult
        }

        // Chromium/Electron `contenteditable` fields (e.g. Orca composer) may expose empty-box
        // placeholder text in `kAXValueAttribute` (matching `AXPlaceholderValue` or `AXDescription`).
        // When WeType writes into such a box, the placeholder vanishes and `afterValue` replaces it.
        // Only fall back to an empty baseline when strict invariants failed, `beforeValue` matches a
        // real AX placeholder candidate, and there was no active selection (`location == 0, length == 0`
        // or `beforeRange == nil`).
        let isReplacementFailure =
            strictResult.integrityFailureReason == "surrounding_text_mismatch" ||
            strictResult.integrityFailureReason == "unexpected_deletion_without_before_range"
        let hasCollapsedStartOrUnknownRange: Bool
        if let r = beforeRange {
            hasCollapsedStartOrUnknownRange = (r.location == 0 && r.length == 0)
        } else {
            hasCollapsedStartOrUnknownRange = true
        }

        if isReplacementFailure,
           hasCollapsedStartOrUnknownRange,
           matchesPlaceholder(beforeValue: beforeValue, candidates: placeholderCandidates) {
            if afterValue.isEmpty {
                return .empty
            }
            return computeStrict(
                beforeValue: "",
                beforeRange: CFRange(location: 0, length: 0),
                afterValue: afterValue,
                afterRange: afterRange
            )
        }

        return strictResult
    }

    private static func computeStrict(
        beforeValue: String,
        beforeRange: CFRange?,
        afterValue: String,
        afterRange: CFRange? = nil
    ) -> TextDiffResult {

        // Case 1: `beforeRange` is known (works identically for caret length == 0 and selection length > 0!)
        if let range = beforeRange {
            guard range.location >= 0, range.length >= 0 else {
                return .invalid("invalid_before_range")
            }
            let beforeUTF16 = beforeValue.utf16
            let totalUTF16 = beforeUTF16.count
            let startLoc = range.location
            let endLoc = range.location + range.length
            guard startLoc <= totalUTF16 && endLoc <= totalUTF16 else {
                return .invalid("before_range_out_of_bounds")
            }

            let startIdx = beforeUTF16.index(beforeUTF16.startIndex, offsetBy: startLoc)
            let endIdx = beforeUTF16.index(beforeUTF16.startIndex, offsetBy: endLoc)
            guard let expectedLeft = String(beforeUTF16[..<startIdx]),
                  let deletedStr = String(beforeUTF16[startIdx..<endIdx]),
                  let expectedRight = String(beforeUTF16[endIdx...]) else {
                return .invalid("before_range_utf16_boundary_error")
            }

            // Strict surrounding-context match: left & right of original range MUST be untouched!
            let minRequiredUTF16 = expectedLeft.utf16.count + expectedRight.utf16.count
            guard afterValue.hasPrefix(expectedLeft),
                  afterValue.hasSuffix(expectedRight),
                  afterValue.utf16.count >= minRequiredUTF16 else {
                return .invalid("surrounding_text_mismatch")
            }

            let afterUTF16 = afterValue.utf16
            let afterStart = afterUTF16.index(afterUTF16.startIndex, offsetBy: expectedLeft.utf16.count)
            let afterEnd = afterUTF16.index(afterUTF16.endIndex, offsetBy: -expectedRight.utf16.count)
            guard let insertedStr = String(afterUTF16[afterStart..<afterEnd]) else {
                return .invalid("after_value_utf16_boundary_error")
            }

            let insertedRange = NSRange(location: expectedLeft.utf16.count, length: insertedStr.utf16.count)

            // If post-commit caret range is known, it MUST be collapsed at the exact end of `insertedStr`!
            if let ar = afterRange {
                let expectedCaret = insertedRange.location + insertedRange.length
                if ar.length != 0 || ar.location != expectedCaret {
                    return .invalid("caret_position_mismatch:expected=\(expectedCaret),actual=\(ar.location)+\(ar.length)")
                }
            }

            return TextDiffResult(
                insertedText: insertedStr,
                deletedText: deletedStr,
                charCount: insertedStr.count,
                insertedUTF16Range: insertedRange,
                replacedOriginalSelection: range.length > 0,
                isIntegrityValid: true,
                integrityFailureReason: nil
            )
        }

        // Case 2: Fallback when `beforeRange == nil` (control exposed AXValue but not AXSelectedTextRange).
        let beforeChars = Array(beforeValue)
        let afterChars = Array(afterValue)

        var prefixLen = 0
        let maxPrefix = min(beforeChars.count, afterChars.count)
        while prefixLen < maxPrefix && beforeChars[prefixLen] == afterChars[prefixLen] {
            prefixLen += 1
        }

        var suffixLen = 0
        let maxSuffix = min(beforeChars.count - prefixLen, afterChars.count - prefixLen)
        while suffixLen < maxSuffix &&
              beforeChars[beforeChars.count - 1 - suffixLen] == afterChars[afterChars.count - 1 - suffixLen] {
            suffixLen += 1
        }

        let deletedSlice = beforeChars[prefixLen ..< (beforeChars.count - suffixLen)]
        let insertedSlice = afterChars[prefixLen ..< (afterChars.count - suffixLen)]

        let prefixString = String(afterChars[0 ..< prefixLen])
        let insertedText = String(insertedSlice)
        let deletedText = String(deletedSlice)

        // Without a known `beforeRange`, never allow unexpected deletions of existing text.
        if !deletedText.isEmpty {
            return .invalid("unexpected_deletion_without_before_range")
        }

        let insertedRange = NSRange(location: prefixString.utf16.count, length: insertedText.utf16.count)

        if let ar = afterRange {
            let expectedCaret = insertedRange.location + insertedRange.length
            if ar.length != 0 || ar.location != expectedCaret {
                return .invalid("caret_position_mismatch:expected=\(expectedCaret),actual=\(ar.location)+\(ar.length)")
            }
        }

        return TextDiffResult(
            insertedText: insertedText,
            deletedText: "",
            charCount: insertedText.count,
            insertedUTF16Range: insertedRange,
            replacedOriginalSelection: false,
            isIntegrityValid: true,
            integrityFailureReason: nil
        )
    }

    /// Safe UTF-16 slice helper used as fallback when `kAXSelectedTextAttribute` is unavailable
    /// but `kAXValueAttribute` + `kAXSelectedTextRangeAttribute` are available.
    static func extractSelectedText(from value: String, range: CFRange) -> String? {
        guard range.length > 0, range.location >= 0 else { return nil }
        let u16 = value.utf16
        let end = range.location + range.length
        guard end <= u16.count else { return nil }
        let startIdx = u16.index(u16.startIndex, offsetBy: range.location)
        let endIdx = u16.index(u16.startIndex, offsetBy: end)
        return String(u16[startIdx..<endIdx])
    }
}
