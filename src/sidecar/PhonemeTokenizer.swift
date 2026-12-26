import Foundation

/// 263-token tone-marked Mandarin + English ARPAbet phoneme tokenizer and 8-dim context extractor.
/// Matches `training/vocab_263.py` 100% bit-for-bit.
final class PhonemeTokenizer: Sendable {
    static let vocabSize = 263
    static let contextDim = 8
    static let maxPhonemeLen = 64
    static let unkId = 2
    static let cjkStart: UInt32 = 0x4E00
    static let cjkEnd: UInt32 = 0x9FA5
    static let cjkCount = Int(cjkEnd - cjkStart + 1) // 20,902

    static let vocab263: [String] = [
        "<blk>", "<sos/eos>", "<unk>",
        "AA0", "AA1", "AA2", "AE0", "AE1", "AE2", "AH0", "AH1", "AH2",
        "AO0", "AO1", "AO2", "AW0", "AW1", "AW2", "AY0", "AY1", "AY2",
        "B", "CH", "D", "DH", "EH0", "EH1", "EH2", "ER0", "ER1", "ER2",
        "EY0", "EY1", "EY2", "F", "G", "HH", "IH0", "IH1", "IH2",
        "IY0", "IY1", "IY2", "JH", "K", "L", "M", "N", "NG",
        "OW0", "OW1", "OW2", "OY0", "OY1", "OY2", "P", "R", "S", "SH",
        "T", "TH", "UH0", "UH1", "UH2", "UW0", "UW1", "UW2", "V", "W", "Y", "Z", "ZH",
        "a", "ai", "an", "ang", "ao", "b", "c", "ch", "d", "e", "ei", "en", "eng", "er",
        "f", "g", "h", "hm", "i", "ia", "ian", "iang", "iao", "ie", "in", "ing", "iu",
        "ià", "iàn", "iàng", "iào", "iá", "ián", "iáng", "iáo", "iè", "ié", "iòng", "ióng",
        "iù", "iú", "iā", "iān", "iāng", "iāo", "iē", "iě", "iōng", "iū", "iǎ", "iǎn",
        "iǎng", "iǎo", "iǒng", "iǔ", "j", "k", "l", "m", "n", "o", "ong", "ou", "p", "q",
        "r", "s", "sh", "t", "u", "ua", "uai", "uan", "uang", "ue", "ui", "un", "uo",
        "uà", "uài", "uàn", "uàng", "uá", "uái", "uán", "uáng", "uè", "ué", "uì", "uí",
        "uò", "uó", "uā", "uāi", "uān", "uāng", "uē", "uě", "uī", "uō", "uǎ", "uǎi",
        "uǎn", "uǎng", "uǐ", "uǒ", "w", "x", "y", "z", "zh",
        "à", "ài", "àn", "àng", "ào", "á", "ái", "án", "áng", "áo",
        "è", "èi", "èn", "èng", "èr", "é", "éi", "én", "éng", "ér",
        "ì", "ìn", "ìng", "í", "ín", "íng",
        "ò", "òng", "òu", "ó", "óng", "óu",
        "ù", "ùn", "ú", "ún", "üè", "üě",
        "ā", "āi", "ān", "āng", "āo",
        "ē", "ēi", "ēn", "ēng", "ě", "ěi", "ěn", "ěng", "ěr",
        "ī", "īn", "īng", "ń", "ň", "ō", "ōng", "ōu", "ū", "ūn",
        "ǎ", "ǎi", "ǎn", "ǎng", "ǎo", "ǐ", "ǐn", "ǐng", "ǒ", "ǒng", "ǒu", "ǔ", "ǔn",
        "ǘ", "ǚ", "ǜ", "ǹ", "ḿ",
    ]

    static let vocabToId: [String: Int] = {
        var map = [String: Int](minimumCapacity: vocab263.count)
        for (idx, sym) in vocab263.enumerated() {
            map[sym] = idx
        }
        return map
    }()

    static let mandarinInitialIds: [Int] = {
        let initials = [
            "b", "p", "m", "f", "d", "t", "n", "l", "g", "k", "h",
            "j", "q", "x", "zh", "ch", "sh", "r", "z", "c", "s", "y", "w",
        ]
        return initials.map { vocabToId[$0]! }
    }()

    static let englishWordPhonemes: [String: [Int]] = {
        let raw: [String: [String]] = [
            "paste": ["P", "EY1", "S", "T"],
            "copy": ["K", "AA1", "P", "IY0"],
            "cut": ["K", "AH1", "T"],
            "undo": ["AH0", "N", "D", "UW1"],
            "redo": ["R", "IY0", "D", "UW1"],
            "save": ["S", "EY1", "V"],
            "enter": ["EH1", "N", "T", "ER0"],
            "return": ["R", "IH0", "T", "ER1", "N"],
            "send": ["S", "EH1", "N", "D"],
            "select": ["S", "AH0", "L", "EH1", "K", "T"],
            "all": ["AO1", "L"],
            "screenshot": ["S", "K", "R", "IY1", "N", "SH", "AA2", "T"],
            "screen": ["S", "K", "R", "IY1", "N"],
            "shot": ["SH", "AA1", "T"],
            "pin": ["P", "IH1", "N"],
            "image": ["IH1", "M", "IH0", "JH"],
            "newline": ["N", "UW1", "L", "AY2", "N"],
            "line": ["L", "AY1", "N"],
            "one": ["W", "AH1", "N"],
            "two": ["T", "UW1"],
            "three": ["TH", "R", "IY1"],
            "cmd": ["K", "AH0", "M", "AE1", "N", "D"],
            "command": ["K", "AH0", "M", "AE1", "N", "D"],
            "ctrl": ["K", "AH0", "N", "T", "R", "OW1", "L"],
            "shift": ["SH", "IH1", "F", "T"],
            "delete": ["D", "IH0", "L", "IY1", "T"],
            "backspace": ["B", "AE1", "K", "S", "P", "EY2", "S"],
            "escape": ["IH0", "S", "K", "EY1", "P"],
            "esc": ["EH1", "S", "K"],
            "ok": ["OW2", "K", "EY1"],
            "cancel": ["K", "AE1", "N", "S", "AH0", "L"],
            "stop": ["S", "T", "AA1", "P"],
            "please": ["P", "L", "IY1", "Z"],
            "it": ["IH1", "T"],
            "this": ["DH", "IH1", "S"],
            "that": ["DH", "AE1", "T"],
            "and": ["AE1", "N", "D"],
            "code": ["K", "OW1", "D"],
            "text": ["T", "EH1", "K", "S", "T"],
            "error": ["EH1", "R", "ER0"],
            "bug": ["B", "AH1", "G"],
            "file": ["F", "AY1", "L"],
            "app": ["AE1", "P"],
            "mac": ["M", "AE1", "K"],
            "orca": ["AO1", "R", "K", "AH0"],
        ]
        var mapped = [String: [Int]](minimumCapacity: raw.count)
        for (k, syms) in raw {
            mapped[k] = syms.map { vocabToId[$0] ?? unkId }
        }
        return mapped
    }()

    static let englishLetterPhonemes: [Character: [Int]] = {
        let raw: [Character: [String]] = [
            "a": ["EY1"], "b": ["B", "IY1"], "c": ["S", "IY1"], "d": ["D", "IY1"],
            "e": ["IY1"], "f": ["EH1", "F"], "g": ["JH", "IY1"], "h": ["EY1", "CH"],
            "i": ["AY1"], "j": ["JH", "EY1"], "k": ["K", "EY1"], "l": ["EH1", "L"],
            "m": ["EH1", "M"], "n": ["EH1", "N"], "o": ["OW1"], "p": ["P", "IY1"],
            "q": ["K", "Y", "UW1"], "r": ["AA1", "R"], "s": ["EH1", "S"], "t": ["T", "IY1"],
            "u": ["Y", "UW1"], "v": ["V", "IY1"], "w": ["D", "AH1", "B", "AH0", "L", "Y", "UW0"],
            "x": ["EH1", "K", "S"], "y": ["W", "AY1"], "z": ["Z", "IY1"],
        ]
        var mapped = [Character: [Int]](minimumCapacity: raw.count)
        for (k, syms) in raw {
            mapped[k] = syms.map { vocabToId[$0] ?? unkId }
        }
        return mapped
    }()

    static let digitSyllableIds: [Character: [Int]] = {
        let raw: [Character: [String]] = [
            "0": ["l", "íng"],
            "1": ["y", "ī"],
            "2": ["èr"],
            "3": ["s", "ān"],
            "4": ["s", "ì"],
            "5": ["w", "ǔ"],
            "6": ["l", "iù"],
            "7": ["q", "ī"],
            "8": ["b", "ā"],
            "9": ["j", "iǔ"],
        ]
        var mapped = [Character: [Int]](minimumCapacity: raw.count)
        for (k, syms) in raw {
            mapped[k] = syms.map { vocabToId[$0]! }
        }
        return mapped
    }()

    private let cjkTable: [UInt16]

    init(cjkTable: [UInt16]) {
        self.cjkTable = cjkTable
    }

    private static func ids(_ ini: String?, _ fin: String) -> [Int] {
        var res: [Int] = []
        if let ini = ini, let id = vocabToId[ini] {
            res.append(id)
        }
        if let fid = vocabToId[fin] {
            res.append(fid)
        }
        return res
    }

    private static let hangPrevChars: Set<Unicode.Scalar> = Set(["换", "起", "一", "下", "空", "新", "整", "首", "尾", "多", "单", "个", "每", "这", "那"].compactMap { $0.unicodeScalars.first })
    private static let chongNextChars: Set<Unicode.Scalar> = Set(["新", "启", "置", "复", "播", "做", "写", "试", "来", "命"].compactMap { $0.unicodeScalars.first })
    private static let changNextChars: Set<Unicode.Scalar> = Set(["度", "期", "按", "时"].compactMap { $0.unicodeScalars.first })
    private static let changPrevChars: Set<Unicode.Scalar> = Set(["波", "时"].compactMap { $0.unicodeScalars.first })
    private static let tiaoNextChars: Set<Unicode.Scalar> = Set(["高", "低", "大", "小", "到", "节", "整", "成", "为", "一", "试"].compactMap { $0.unicodeScalars.first })
    private static let buSecondToneNext: Set<Unicode.Scalar> = Set(["要", "用", "对", "是", "会", "够", "动", "看", "放", "算", "必", "去", "让", "错"].compactMap { $0.unicodeScalars.first })
    private static let haiNextChars: Set<Unicode.Scalar> = Set(["是", "有", "要", "没", "在", "能", "不", "行"].compactMap { $0.unicodeScalars.first })

    private static func polyphoneOverride(_ ch: Unicode.Scalar, prev: Unicode.Scalar?, next: Unicode.Scalar?) -> [Int]? {
        switch ch {
        case "粘": return ids("zh", "ān")
        case "行":
            if let p = prev, hangPrevChars.contains(p) { return ids("h", "áng") }
            return ids("x", "íng")
        case "重":
            if let n = next, chongNextChars.contains(n) { return ids("ch", "óng") }
            return ids("zh", "òng")
        case "切": return ids("q", "iē")
        case "长":
            if (next.map { changNextChars.contains($0) } ?? false) || (prev.map { changPrevChars.contains($0) } ?? false) {
                return ids("ch", "áng")
            }
            return ids("zh", "ǎng")
        case "调":
            if let n = next, tiaoNextChars.contains(n) { return ids("t", "iáo") }
            return ids("d", "iào")
        case "不":
            if let n = next, buSecondToneNext.contains(n) { return ids("b", "ú") }
            return ids("b", "ù")
        case "还":
            if let n = next, haiNextChars.contains(n) { return ids("h", "ái") }
            return ids("h", "uán")
        case "的": return ids("d", "e")
        case "了": return ids("l", "e")
        case "吗": return ids("m", "a")
        case "呢": return ids("n", "e")
        case "吧": return ids("b", "a")
        case "啊": return ids(nil, "a")
        case "么": return ids("m", "e")
        case "把": return ids("b", "ǎ")
        case "给": return ids("g", "ěi")
        case "别": return ids("b", "ié")
        case "没": return ids("m", "éi")
        case "和": return ids("h", "é")
        case "着": return ids("zh", "e")
        case "都": return ids("d", "ōu")
        case "得": return ids("d", "e")
        case "发": return ids("f", "ā")
        case "钉": return ids("d", "īng")
        default: return nil
        }
    }

    func textToPhonemes(_ text: String, maxLen: Int = PhonemeTokenizer.maxPhonemeLen) -> [Int] {
        // Operate on Unicode scalars to match Python's `list(text)` 1:1.
        let scalars = Array(text.unicodeScalars)
        let n = scalars.count
        var out: [Int] = []
        out.reserveCapacity(min(maxLen, n * 2 + 2))

        var i = 0
        while i < n && out.count < maxLen {
            let sc = scalars[i]
            let v = sc.value

            // ASCII alphabetic word
            if (v >= 65 && v <= 90) || (v >= 97 && v <= 122) {
                let start = i
                while i < n {
                    let cv = scalars[i].value
                    if (cv >= 65 && cv <= 90) || (cv >= 97 && cv <= 122) {
                        i += 1
                    } else {
                        break
                    }
                }
                var word = ""
                word.unicodeScalars.append(contentsOf: scalars[start..<i])
                let lower = word.lowercased()
                if let wordIds = Self.englishWordPhonemes[lower] {
                    for id in wordIds {
                        out.append(id)
                        if out.count >= maxLen { break }
                    }
                } else {
                    for c in lower {
                        let letterIds = Self.englishLetterPhonemes[c] ?? [Self.unkId]
                        for id in letterIds {
                            out.append(id)
                            if out.count >= maxLen { break }
                        }
                        if out.count >= maxLen { break }
                    }
                }
                continue
            }

            // ASCII digit
            if v >= 48 && v <= 57 {
                let ch = Character(sc)
                if let digs = Self.digitSyllableIds[ch] {
                    for id in digs {
                        out.append(id)
                        if out.count >= maxLen { break }
                    }
                }
                i += 1
                continue
            }

            // CJK Unified Ideograph
            if v >= Self.cjkStart && v <= Self.cjkEnd {
                let prev = i > 0 ? scalars[i - 1] : nil
                let next = i + 1 < n ? scalars[i + 1] : nil
                if let ov = Self.polyphoneOverride(sc, prev: prev, next: next) {
                    for id in ov {
                        out.append(id)
                        if out.count >= maxLen { break }
                    }
                } else {
                    let idx = Int(v - Self.cjkStart)
                    if idx < cjkTable.count {
                        let packed = Int(cjkTable[idx])
                        if packed != 0 {
                            let iniIdx = (packed >> 9) & 0x1F
                            let finId = packed & 0x1FF
                            if iniIdx > 0 && iniIdx <= Self.mandarinInitialIds.count {
                                out.append(Self.mandarinInitialIds[iniIdx - 1])
                            }
                            if out.count < maxLen && finId > 0 && finId < Self.vocabSize {
                                out.append(finId)
                            }
                        }
                    }
                }
                i += 1
                continue
            }

            // Special symbol '〇' (U+3007)
            if v == 0x3007 {
                if let lid = Self.vocabToId["l"], out.count < maxLen { out.append(lid) }
                if let ingId = Self.vocabToId["íng"], out.count < maxLen { out.append(ingId) }
            }

            i += 1
        }

        if out.isEmpty {
            out.append(Self.unkId)
        }
        return out
    }

    func phonemeSymbols(for ids: [Int]) -> [String] {
        ids.map { id in
            if id >= 0 && id < Self.vocab263.count {
                return Self.vocab263[id]
            }
            return "<unk>"
        }
    }

    func textToPhonemeSymbols(_ text: String, maxLen: Int = PhonemeTokenizer.maxPhonemeLen) -> [String] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return phonemeSymbols(for: textToPhonemes(trimmed, maxLen: maxLen))
    }

    static func extractContextFeatures(
        text: String,
        durationMs: Double,
        hadSelection: Bool,
        inTextField: Bool,
        phonemeLen: Int
    ) -> [Float] {
        let stripped = text.trimmingCharacters(in: .whitespacesAndNewlines)

        // Match Python's `stripped.rstrip("。！？.!? \t\r\n")` on Unicode scalars
        let trailingSet: Set<Unicode.Scalar> = Set(["。", "！", "？", ".", "!", "?", " ", "\t", "\r", "\n"].compactMap { $0.unicodeScalars.first })
        var coreScalars = Array(stripped.unicodeScalars)
        while let last = coreScalars.last, trailingSet.contains(last) {
            coreScalars.removeLast()
        }
        let charLen = coreScalars.count

        let durSec = max(0.0, min(durationMs, 15000.0)) / 1000.0
        let logDur = Float(log1p(durSec) / log1p(15.0))
        let hadSelF: Float = hadSelection ? 1.0 : 0.0
        let normCharLen = min(Float(charLen), 30.0) / 30.0
        let normPhLen = min(Float(phonemeLen), Float(maxPhonemeLen)) / Float(maxPhonemeLen)

        let quoteScalars: Set<Unicode.Scalar> = Set(["\"", "'", "“", "”", "「", "」", "`", "《", "》"].compactMap { $0.unicodeScalars.first })
        let innerPunctScalars: Set<Unicode.Scalar> = Set(["，", ",", "：", ":", "；", ";", "、", "。"].compactMap { $0.unicodeScalars.first })

        var hasQ: Float = 0.0
        var hasQuote: Float = 0.0
        for sc in stripped.unicodeScalars {
            if sc == "?" || sc == "？" { hasQ = 1.0 }
            if quoteScalars.contains(sc) { hasQuote = 1.0 }
        }
        var hasInnerPunct: Float = 0.0
        for sc in coreScalars {
            if innerPunctScalars.contains(sc) {
                hasInnerPunct = 1.0
                break
            }
        }
        let inTfF: Float = inTextField ? 1.0 : 0.0

        return [logDur, hadSelF, normCharLen, normPhLen, hasQ, hasQuote, hasInnerPunct, inTfF]
    }
}
