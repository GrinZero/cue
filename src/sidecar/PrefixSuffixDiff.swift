import Foundation
import CoreFoundation

struct TextDiffResult: Equatable, Sendable {
    let insertedText: String
    let deletedText: String
    let charCount: Int
    let insertedUTF16Range: NSRange
    let replacedOriginalSelection: Bool

    static let empty = TextDiffResult(
        insertedText: "",
        deletedText: "",
        charCount: 0,
        insertedUTF16Range: NSRange(location: 0, length: 0),
        replacedOriginalSelection: false
    )
}

enum PrefixSuffixDiff {
    /// Extracts the exact substring `insertedText` that WeType committed between `beforeValue`
    /// (captured at `Fn Down`) and `afterValue` (captured after WeType stabilization).
    ///
    /// Supports both:
    /// 1. Plain insertion / append / mid-string insertion (cursor range length == 0 or nil)
    /// 2. Selection replacement (user selected text `beforeRange` before `Fn Down`, and WeType
    ///    overwrote that selection with its recognized text like `"复制。"` or `"剪切。"`).
    static func compute(
        beforeValue: String,
        beforeRange: CFRange?,
        afterValue: String
    ) -> TextDiffResult {
        // Fast path: unchanged text -> nothing inserted.
        if beforeValue == afterValue {
            return .empty
        }

        // Case 1: Selection-aware baseline reconstruction when `beforeRange` had non-empty selection.
        if let range = beforeRange, range.length > 0, range.location >= 0 {
            let beforeUTF16 = beforeValue.utf16
            let totalUTF16 = beforeUTF16.count
            let startLoc = range.location
            let endLoc = range.location + range.length
            if startLoc <= totalUTF16 && endLoc <= totalUTF16 {
                let startIdx = beforeUTF16.index(beforeUTF16.startIndex, offsetBy: startLoc)
                let endIdx = beforeUTF16.index(beforeUTF16.startIndex, offsetBy: endLoc)
                if let prefixStr = String(beforeUTF16[..<startIdx]),
                   let deletedStr = String(beforeUTF16[startIdx..<endIdx]),
                   let suffixStr = String(beforeUTF16[endIdx...]) {
                    if afterValue.hasPrefix(prefixStr) && afterValue.hasSuffix(suffixStr) {
                        let minRequired = prefixStr.utf16.count + suffixStr.utf16.count
                        if afterValue.utf16.count >= minRequired {
                            let afterUTF16 = afterValue.utf16
                            let afterStart = afterUTF16.index(afterUTF16.startIndex, offsetBy: prefixStr.utf16.count)
                            let afterEnd = afterUTF16.index(afterUTF16.endIndex, offsetBy: -suffixStr.utf16.count)
                            if let insertedStr = String(afterUTF16[afterStart..<afterEnd]) {
                                let utf16Len = insertedStr.utf16.count
                                return TextDiffResult(
                                    insertedText: insertedStr,
                                    deletedText: deletedStr,
                                    charCount: insertedStr.count,
                                    insertedUTF16Range: NSRange(location: prefixStr.utf16.count, length: utf16Len),
                                    replacedOriginalSelection: true
                                )
                            }
                        }
                    }
                }
            }
        }

        // Case 2: Standard grapheme-cluster Prefix/Suffix Diff.
        // Using Swift `Character` arrays preserves emoji, combining marks, and CJK safely so
        // `charCount` matches exact backspace count.
        let beforeChars = Array(beforeValue)
        let afterChars = Array(afterValue)

        // Optional cursor hint for repeated-character disambiguation (e.g. inserting "a" into "aaa").
        var maxPrefixChars = min(beforeChars.count, afterChars.count)
        if let range = beforeRange, range.length == 0, range.location >= 0, range.location <= beforeValue.utf16.count {
            let utf16Idx = beforeValue.utf16.index(beforeValue.utf16.startIndex, offsetBy: range.location)
            if let charIdx = utf16Idx.samePosition(in: beforeValue) {
                let cursorCharOffset = beforeValue.distance(from: beforeValue.startIndex, to: charIdx)
                maxPrefixChars = min(maxPrefixChars, cursorCharOffset)
            }
        }

        var prefixLen = 0
        while prefixLen < maxPrefixChars && beforeChars[prefixLen] == afterChars[prefixLen] {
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

        let utf16Location = prefixString.utf16.count
        let utf16Length = insertedText.utf16.count

        return TextDiffResult(
            insertedText: insertedText,
            deletedText: deletedText,
            charCount: insertedText.count,
            insertedUTF16Range: NSRange(location: utf16Location, length: utf16Length),
            replacedOriginalSelection: !deletedText.isEmpty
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
        return String(value[startIdx..<endIdx])
    }
}
