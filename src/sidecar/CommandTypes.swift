import Foundation

enum VoiceCommand: Int, CaseIterable, Codable, Equatable, Sendable {
    case passDictation = 0
    case paste = 1
    case copy = 2
    case cut = 3
    case selectAll = 4
    case undo = 5
    case redo = 6
    case pinImage = 7
    case screenshot = 8
    case enter = 9
    case newline = 10
    case save = 11
    case pasteAndSend = 12

    var canonicalName: String {
        switch self {
        case .passDictation: return "PASS_DICTATION"
        case .paste: return "PASTE"
        case .copy: return "COPY"
        case .cut: return "CUT"
        case .selectAll: return "SELECT_ALL"
        case .undo: return "UNDO"
        case .redo: return "REDO"
        case .pinImage: return "PIN_IMAGE"
        case .screenshot: return "SCREENSHOT"
        case .enter: return "ENTER"
        case .newline: return "NEWLINE"
        case .save: return "SAVE"
        case .pasteAndSend: return "PASTE_AND_SEND"
        }
    }

    var hudLabel: String {
        switch self {
        case .passDictation: return ""
        case .paste: return "⚡ 粘贴 ⌘V"
        case .copy: return "⚡ 复制 ⌘C"
        case .cut: return "⚡ 剪切 ⌘X"
        case .selectAll: return "⚡ 全选 ⌘A"
        case .undo: return "⚡ 撤销 ⌘Z"
        case .redo: return "⚡ 重做 ⌘⇧Z"
        case .pinImage: return "⚡ 贴图 F3"
        case .screenshot: return "⚡ 截图 F1"
        case .enter: return "⚡ 回车 ↵"
        case .newline: return "⚡ 换行 ⇧↵"
        case .save: return "⚡ 保存 ⌘S"
        case .pasteAndSend: return "⚡ 粘贴发送 ⌘V↵"
        }
    }

    var displayName: String {
        switch self {
        case .passDictation: return "静默放行 (普通口述)"
        case .paste: return "粘贴"
        case .copy: return "复制"
        case .cut: return "剪切"
        case .selectAll: return "全选"
        case .undo: return "撤销"
        case .redo: return "重做"
        case .pinImage: return "贴图"
        case .screenshot: return "截图"
        case .enter: return "发送 / 回车"
        case .newline: return "换行"
        case .save: return "保存"
        case .pasteAndSend: return "粘贴并发送"
        }
    }

    var shortcutDisplay: String {
        switch self {
        case .passDictation: return "—"
        case .paste: return "⌘V"
        case .copy: return "⌘C"
        case .cut: return "⌘X"
        case .selectAll: return "⌘A"
        case .undo: return "⌘Z"
        case .redo: return "⌘⇧Z"
        case .pinImage: return "F3"
        case .screenshot: return "F1"
        case .enter: return "↵"
        case .newline: return "⇧↵"
        case .save: return "⌘S"
        case .pasteAndSend: return "⌘V+↵"
        }
    }

    var sampleTriggers: [String] {
        switch self {
        case .passDictation: return ["普通聊天或长句叙述"]
        case .paste: return ["粘贴", "帮我贴一下", "贴进来"]
        case .copy: return ["复制", "拷贝一下", "把这段复制下来"]
        case .cut: return ["剪切", "剪掉", "切一下"]
        case .selectAll: return ["全选", "全都选", "选全部"]
        case .undo: return ["撤销", "撤回", "退回上一步"]
        case .redo: return ["重做", "反撤销", "恢复上一步"]
        case .pinImage: return ["贴图", "F3", "钉在屏幕上"]
        case .screenshot: return ["截图", "截屏", "F1"]
        case .enter: return ["发送", "回车", "发出去"]
        case .newline: return ["换行", "换一行", "另起一行"]
        case .save: return ["保存", "存盘", "存一下"]
        case .pasteAndSend: return ["粘贴并发送", "贴进来直接发", "粘贴完发送"]
        }
    }

    var defaultHighRisk: Bool {
        switch self {
        case .pasteAndSend, .cut, .undo, .enter:
            return true
        default:
            return false
        }
    }

    /// True if this command intentionally replaces or removes the original selected text.
    /// Every OTHER command (COPY, SAVE, PIN_IMAGE, SCREENSHOT, SELECT_ALL, UNDO, REDO, ENTER, NEWLINE)
    /// MUST restore `beforeSelectedText` and read-back verify before firing its shortcut!
    var replacesOriginalSelection: Bool {
        switch self {
        case .paste, .pasteAndSend, .cut:
            return true
        case .passDictation, .copy, .selectAll, .undo, .redo, .pinImage, .screenshot, .enter, .newline, .save:
            return false
        }
    }

    /// True if this command can meaningfully execute even when no text input field is focused (e.g., Desktop / Preview).
    var isGlobalWithoutTextField: Bool {
        switch self {
        case .pinImage, .screenshot, .copy, .paste, .undo, .redo, .save, .selectAll, .enter:
            return true
        case .passDictation, .cut, .newline, .pasteAndSend:
            return false
        }
    }

    /// Semantic capability pack that owns this neural voice command.
    var voicePack: VoiceIntentPack {
        switch self {
        case .pinImage, .screenshot:
            return .system
        default:
            return .editing
        }
    }

    static func fromCanonicalName(_ name: String) -> VoiceCommand? {
        let upper = name.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        for c in VoiceCommand.allCases where c.canonicalName == upper {
            return c
        }
        return nil
    }
}

enum DecisionSource: String, Codable, Equatable, Sendable {
    case neural
    case l1API
    case passThrough
}

struct CommandDecision: Equatable, Sendable {
    let command: VoiceCommand
    let rawTopCommand: VoiceCommand
    let rawTopProb: Float
    let passProb: Float
    let probabilities: [Float]
    let source: DecisionSource
    let latencyMs: Double
    let guardrailRejection: String?

    init(
        command: VoiceCommand,
        rawTopCommand: VoiceCommand,
        rawTopProb: Float,
        passProb: Float,
        probabilities: [Float],
        source: DecisionSource,
        latencyMs: Double,
        guardrailRejection: String? = nil
    ) {
        self.command = command
        self.rawTopCommand = rawTopCommand
        self.rawTopProb = rawTopProb
        self.passProb = passProb
        self.probabilities = probabilities
        self.source = source
        self.latencyMs = latencyMs
        self.guardrailRejection = guardrailRejection
    }
}

/// Inference-side structural & lexical-anchor safety guardrail (P0-1 defense-in-depth).
/// Enforces fail-closed invariants before ANY backspace or shortcut dispatch, regardless of
/// whether the candidate came from the neural model or L1 API.
enum CommandGuardrail {
    private static let trailingStripSet: Set<Unicode.Scalar> = Set(["。", "！", ".", "!", " ", "\t", "\r", "\n"].compactMap { $0.unicodeScalars.first })

    private static let questionOrQuoteTokens: [String] = [
        "?", "？", "\"", "'", "“", "”", "「", "」", "`", "《", "》",
        "吗", "呢", "怎么", "为啥", "为什么", "什么", "哪个", "哪里", "是否", "是不是", "能不能",
        "输入", "原样", "两个字", "这几个字",
    ]

    private static let internalPunctChars: [String] = ["，", ",", "：", ":", "；", ";", "、", "。", "…"]

    private static let negationOrFailureTokens: [String] = [
        "不要", "别", "不用", "不能", "没法", "无法", "还没", "没有", "未", "不",
        "算了", "暂停", "取消",
        "失败", "报错", "错误", "出错", "异常", "不行", "不了", "没用", "没反应", "不对",
        "问题", "卡住", "好慢", "太慢", "崩", "挂了", "乱了", "丢了", "坏了",
        "成功", "完成", "过了", "好了", "好看", "难看", "好用", "模糊", "清楚",
        "快捷键", "功能", "按钮", "软件", "工具",
    ]

    private static let narrationPrefixes: [String] = [
        "我", "你", "他", "她", "它", "咱", "咱们", "他们", "她们", "你们", "我们", "别人", "对方", "老板",
        "刚", "已经", "曾经", "之前", "昨天", "今天", "明天",
        "这", "那", "如果", "要是", "假如", "觉得", "好像", "应该", "听说", "记得", "最好", "千万",
        "系统", "程序", "微信", "电脑", "手机",
    ]

    /// Allowed positive lexical/phonetic stems for each command (including known ASR homophones).
    /// Explicitly excludes near-homophone non-commands like 火车/货车/地图/复职.
    private static let commandAnchors: [VoiceCommand: [String]] = [
        .paste: ["粘贴", "黏贴", "占贴", "粘帖", "沾贴", "粘铁", "站贴", "黏帖", "贴一下", "粘一下", "贴进来", "粘进来", "贴上", "贴过", "贴进", "贴到", "粘过", "paste"],
        .copy: ["复制", "拷贝", "复治", "付制", "附制", "副制", "复置", "拷一下", "copy"],
        .cut: ["剪切", "剪贴", "减切", "检切", "简切", "切掉", "剪掉", "剪一下", "剪这", "cut"],
        .selectAll: ["全选", "全部选", "全都选", "选全部", "所有都选", "所有内容", "泉选", "全眩", "权选", "select all"],
        .undo: ["撤销", "撤回", "撤消", "车销", "撤肖", "撤一步", "撤了", "退回上一步", "回退上一步", "undo"],
        .redo: ["重做", "重作", "虫做", "崇做", "恢复上一步", "恢复一下", "重新恢复", "前进上一步", "反撤销", "恢复刚才", "恢复撤销", "往前恢复", "redo"],
        .pinImage: ["f3", "f 3", "f三", "f three", "f衫", "爱夫三", "艾弗三", "哎夫三", "埃夫三", "贴图", "铁图", "贴土", "钉图", "定图", "丁图", "贴出来", "贴个图", "贴一下图", "贴一张图", "钉出来", "钉在屏幕上", "钉个图", "pin"],
        .screenshot: ["f1", "f 1", "f一", "f one", "爱夫一", "艾弗一", "哎夫一", "截图", "截屏", "截个图", "截一下图", "截张图", "截一张图", "截个屏", "截一下屏", "结图", "节图", "接图", "截平", "screenshot", "screen shot"],
        .enter: ["回车", "回扯", "发送", "发松", "发宋", "发出去", "发了吧", "送出去", "enter", "send", "return"],
        .newline: ["换行", "换一行", "换个行", "另起一行", "下一行", "下边一行", "空一行", "空出一行", "起一行", "另起一段", "换航", "换一航", "欢行", "newline", "new line"],
        .save: ["保存", "存盘", "存个盘", "存一下", "存下来", "保村", "包存", "宝存", "save"],
        .pasteAndSend: ["粘贴并发送", "粘贴发出去", "粘贴然后发送", "粘贴后发送", "粘贴完发送", "粘贴直接发", "粘贴完直接发", "粘贴并回车", "粘贴然后发出去", "粘贴完就发", "黏贴并发送", "黏贴然后发", "占贴并发送", "粘帖发出去", "粘贴并发生", "贴进来直接发", "贴进去直接发", "贴过去发出去", "贴上直接发", "贴进来发出去", "贴进来然后发", "贴上去并发送", "paste and send"],
    ]

    /// Returns `nil` if allowed, or a non-empty rejection reason string if blocked (forcing `PASS_DICTATION`).
    static func rejectionReason(for rawText: String, candidate: VoiceCommand) -> String? {
        guard candidate != .passDictation else { return nil }

        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "empty_text" }

        // Check question & quote markers on raw trimmed string (BEFORE stripping punctuation)
        for tok in questionOrQuoteTokens {
            if trimmed.contains(tok) {
                return "question_or_quote:\(tok)"
            }
        }

        // Strip trailing non-question sentence-ending punctuation
        var coreScalars = Array(trimmed.unicodeScalars)
        while let last = coreScalars.last, trailingStripSet.contains(last) {
            coreScalars.removeLast()
        }
        let core = String(String.UnicodeScalarView(coreScalars))
        guard !core.isEmpty else { return "empty_core" }

        // Internal punctuation indicates multi-clause dictation, not an atomic shortcut
        for p in internalPunctChars {
            if core.contains(p) {
                return "internal_punct:\(p)"
            }
        }

        // Length cap: atomic Chinese/English commands are short (English up to 16 chars, Chinese up to 10 chars)
        let isPureASCII = core.unicodeScalars.allSatisfy { $0.isASCII }
        let maxCoreChars = isPureASCII ? 18 : 10
        if core.count > maxCoreChars {
            return "too_long:\(core.count)"
        }

        // Negation, retraction, failure, or descriptive status words
        for tok in negationOrFailureTokens {
            if core.contains(tok) {
                return "negation_or_status:\(tok)"
            }
        }

        // Past-tense / third-person narration prefixes
        for pref in narrationPrefixes {
            if core.hasPrefix(pref) {
                return "narration_prefix:\(pref)"
            }
        }

        // Positive lexical/phonetic anchor check (fail-closed!)
        let lowerCore = core.lowercased()
        guard let anchors = commandAnchors[candidate] else {
            return "no_anchors_defined"
        }
        let matchedAnchor = anchors.contains { anchor in
            lowerCore.contains(anchor)
        }
        if !matchedAnchor {
            return "missing_command_anchor:\(candidate.canonicalName)"
        }

        // Extra strictness for PASTE_AND_SEND: must contain BOTH paste-like AND send/enter-like cue
        if candidate == .pasteAndSend {
            let hasPasteCue = ["粘", "黏", "占贴", "贴"].contains { core.contains($0) } || lowerCore.contains("paste")
            let hasSendCue = ["发", "回车", "送"].contains { core.contains($0) } || lowerCore.contains("send") || lowerCore.contains("enter")
            if !(hasPasteCue && hasSendCue) {
                return "paste_and_send_incomplete"
            }
        }

        return nil
    }
}
