import Foundation

/// Natural voice intents that directly drive the Boundless Optical Magnifier.
/// Evaluated with the same fail-closed safety philosophy as `CommandGuardrail`:
/// questions, negations, long narrations, and multi-clause sentences always pass through untouched.
public enum MagnifierVoiceIntent: String, Codable, Equatable, CaseIterable, Sendable {
    case enable
    case disable
    case toggle
    case enlargeArea
    case shrinkArea
    case pin
    case unpin
    case zoomIn
    case zoomOut
    case shapeCircle
    case shapeRoundedRect
    case presetLarge
    case presetCodeStrip

    public var canonicalName: String {
        switch self {
        case .enable: return "MAGNIFIER_ON"
        case .disable: return "MAGNIFIER_OFF"
        case .toggle: return "MAGNIFIER_TOGGLE"
        case .enlargeArea: return "MAGNIFIER_AREA_UP"
        case .shrinkArea: return "MAGNIFIER_AREA_DOWN"
        case .pin: return "MAGNIFIER_PIN"
        case .unpin: return "MAGNIFIER_UNPIN"
        case .zoomIn: return "MAGNIFIER_ZOOM_IN"
        case .zoomOut: return "MAGNIFIER_ZOOM_OUT"
        case .shapeCircle: return "MAGNIFIER_CIRCLE"
        case .shapeRoundedRect: return "MAGNIFIER_RECT"
        case .presetLarge: return "MAGNIFIER_PRESET_LARGE"
        case .presetCodeStrip: return "MAGNIFIER_PRESET_WIDE"
        }
    }

    public var displayName: String {
        switch self {
        case .enable: return "开启视窗"
        case .disable: return "关闭视窗"
        case .toggle: return "切换视窗"
        case .enlargeArea: return "扩大区域"
        case .shrinkArea: return "缩小区域"
        case .pin: return "钉住原地"
        case .unpin: return "跟随鼠标"
        case .zoomIn: return "轻调字大"
        case .zoomOut: return "轻调字小"
        case .shapeCircle: return "圆形镜片"
        case .shapeRoundedRect: return "圆角视窗"
        case .presetLarge: return "大屏视窗"
        case .presetCodeStrip: return "宽幅视窗"
        }
    }

    public var shortcutBadge: String {
        switch self {
        case .enable, .disable, .toggle: return "⌥⌘Z"
        case .enlargeArea: return "⌥⌘]"
        case .shrinkArea: return "⌥⌘["
        case .pin, .unpin: return "⌥⌘P"
        case .zoomIn: return "⌥⌘="
        case .zoomOut: return "⌥⌘-"
        case .shapeCircle: return "◎"
        case .shapeRoundedRect: return "▢"
        case .presetLarge: return "1360×850"
        case .presetCodeStrip: return "1520×520"
        }
    }

    public var sampleTriggers: [String] {
        switch self {
        case .enable: return ["打开放大镜", "开启放大镜", "看不清放大一下"]
        case .disable: return ["关闭放大镜", "关掉放大镜", "收起放大镜", "取消", "关掉", "收起"]
        case .toggle: return ["放大镜", "切换放大镜"]
        case .enlargeArea: return ["放大一点", "区域大一点", "这块大一点", "再大一圈"]
        case .shrinkArea: return ["小一点", "区域小一点", "缩小一点"]
        case .pin: return ["钉住", "钉在这", "锁住这块"]
        case .unpin: return ["取消钉住", "跟着鼠标"]
        case .zoomIn: return ["字大一点", "倍率高一点"]
        case .zoomOut: return ["字小一点", "倍率低一点"]
        case .shapeCircle: return ["圆形放大镜", "切换圆形镜片"]
        case .shapeRoundedRect: return ["方形放大镜", "圆角视窗"]
        case .presetLarge: return ["大屏视窗", "大屏模式"]
        case .presetCodeStrip: return ["宽幅视窗", "宽幅模式"]
        }
    }
}

public struct MagnifierIntentMatch: Equatable, Sendable {
    public let intent: MagnifierVoiceIntent
    public let confidence: Float
    public let matchedPhrase: String

    public init(intent: MagnifierVoiceIntent, confidence: Float, matchedPhrase: String) {
        self.intent = intent
        self.confidence = confidence
        self.matchedPhrase = matchedPhrase
    }
}

public enum MagnifierVoiceIntentMatcher {
    private static let trailingStripSet: Set<Unicode.Scalar> = Set(
        ["。", "！", ".", "!", " ", "\t", "\r", "\n", "吧", "呀", "啊", "呢", "哦"].compactMap { $0.unicodeScalars.first }
    )

    private static let questionOrQuoteTokens: [String] = [
        "?", "？", "\"", "'", "“", "”", "「", "」", "`", "《", "》",
        "吗", "怎么", "为啥", "为什么", "什么", "哪个", "哪里", "是否", "是不是", "能不能",
    ]

    private static let blockedCoreTokens: [String] = [
        "不要", "别开", "别关", "不用", "不能", "没法", "无法", "还没", "没有", "不想",
        "失败", "报错", "错误", "不行", "没用", "不好", "卡住", "好慢", "坏了",
        "，", ",", "：", ":", "；", ";", "、", "。", "…",
    ]

    private static let narrationPrefixes: [String] = [
        "我刚", "我已经", "昨天", "今天", "明天", "之前", "如果", "要是", "假如", "听说", "觉得",
        "你", "他", "她", "他们", "我们", "别人",
    ]

    private static let orderedRules: [(intent: MagnifierVoiceIntent, phrases: [String], confidence: Float)] = [
        (.disable, [
            "关闭放大镜", "关掉放大镜", "关了放大镜", "停用放大镜", "收起放大镜", "隐藏放大镜",
            "关放大镜", "不要放大镜", "取消放大镜", "close magnifier", "disable magnifier", "hide magnifier", "magnifier off"
        ], 0.97),
        (.enable, [
            "打开放大镜", "开启放大镜", "启动放大镜", "开放大镜", "开一下放大镜", "帮我打开放大镜",
            "看不清", "放大看", "放大看一下", "open magnifier", "enable magnifier", "show magnifier", "magnifier on"
        ], 0.97),
        // `unpin` MUST be evaluated before `pin` so "取消钉住" does not match substring "钉住".
        (.unpin, [
            "取消钉住", "取消锁定", "取消固定", "不钉了", "别钉了", "解锁区域", "解锁",
            "跟着鼠标", "跟随鼠标", "恢复跟随", "unpin lens", "unpin area", "unpin", "follow cursor"
        ], 0.96),
        (.pin, [
            "钉住这块", "钉住区域", "钉住这里", "钉在这里", "钉在这", "钉住",
            "锁住这块", "锁住区域", "锁住这里", "锁定区域", "固定这块", "固定区域", "停在这",
            "pin lens", "pin area", "lock area", "pin here"
        ], 0.96),
        (.shapeCircle, [
            "圆形放大镜", "圆形镜片", "换成圆形", "切圆形镜片", "circle lens", "round lens"
        ], 0.95),
        (.shapeRoundedRect, [
            "方形放大镜", "圆角视窗", "换成方形", "换成圆角", "rect lens", "rounded lens"
        ], 0.95),
        (.presetLarge, [
            "大屏视窗", "大屏模式", "切换大屏", "最大画幅", "large lens"
        ], 0.96),
        (.presetCodeStrip, [
            "宽幅视窗", "宽幅模式", "切换宽幅", "代码条模式", "wide lens"
        ], 0.96),
        // Explicit gentle-zoom commands MUST be evaluated before region-size rules so "字大一点" / "倍率高一点" never hit "大一点".
        (.zoomIn, [
            "字体大一点", "字再大一点", "字大一点", "字再大些", "倍率高一点", "倍率大一点",
            "调高倍率", "提高倍率", "放大倍率", "zoom in", "more zoom"
        ], 0.95),
        (.zoomOut, [
            "字体小一点", "字再小一点", "字小一点", "倍率低一点", "倍率小一点",
            "调低倍率", "降低倍率", "减小倍率", "zoom out", "less zoom"
        ], 0.95),
        // Region-first default: natural "放大一点 / 大一点 / 区域大一点 / 你这块的区域可以大一点 / 再大一圈" expands area.
        (.enlargeArea, [
            "你这块的区域可以大一点", "这块的区域可以大一点", "这块的区域大一点", "区域可以大一点",
            "这块大一点", "区域大一点", "再大一圈", "大一圈", "再放大一点", "放大一点",
            "镜头大一点", "视野大一点", "范围大一点", "放大镜大一点", "窗口大一点", "画幅大一点",
            "扩大视野", "扩大区域", "扩大范围", "视野调大", "区域调大", "再大一点", "大一点", "再宽一点", "宽一点",
            "larger lens", "bigger area", "expand area"
        ], 0.95),
        (.shrinkArea, [
            "这块小一点", "区域小一点", "再小一圈", "小一圈", "再缩小一点", "缩小一点",
            "镜头小一点", "视野小一点", "范围小一点", "放大镜小一点", "窗口小一点", "画幅小一点",
            "缩小视野", "缩小区域", "缩小范围", "视野调小", "区域调小", "再小一点", "小一点", "窄一点",
            "smaller lens", "smaller area", "shrink area"
        ], 0.95),
        (.toggle, [
            "切换放大镜", "放大镜", "toggle magnifier", "magnifier"
        ], 0.93),
    ]

    /// Short, context-dependent dismiss utterances that ONLY trigger `.disable` when the magnifier is currently open
    /// (`magnifierEnabled == true`), so ordinary dictation when the lens is closed is never hijacked.
    private static let activeOnlyDisablePhrases: Set<String> = [
        "取消", "关掉", "关了", "关闭", "收起", "收起来", "关上", "隐藏", "退出",
        "不要了", "不用了", "关掉它", "dismiss", "cancel", "close",
    ]

    /// Matches a short, unambiguous magnifier voice command. Returns `nil` for ordinary speech.
    /// When `magnifierEnabled` is `true`, concise dismiss phrases like "取消" / "关掉" / "收起" also match `.disable`.
    public static func match(_ rawText: String, magnifierEnabled: Bool = false) -> MagnifierIntentMatch? {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Check question/quote tokens BEFORE stripping trailing punctuation.
        for tok in questionOrQuoteTokens {
            if trimmed.contains(tok) {
                return nil
            }
        }

        // Strip trailing sentence-ending punctuation & soft particles.
        var scalars = Array(trimmed.unicodeScalars)
        while let last = scalars.last, trailingStripSet.contains(last) {
            scalars.removeLast()
        }
        let core = String(String.UnicodeScalarView(scalars))
        guard !core.isEmpty else { return nil }

        let lower = core.lowercased()
        if lower == "不要放大镜" || lower == "不用放大镜" {
            return MagnifierIntentMatch(intent: .disable, confidence: 0.95, matchedPhrase: core)
        }
        if lower == "别钉了" || lower == "不钉了" {
            return MagnifierIntentMatch(intent: .unpin, confidence: 0.96, matchedPhrase: core)
        }
        if magnifierEnabled && activeOnlyDisablePhrases.contains(lower) {
            return MagnifierIntentMatch(intent: .disable, confidence: 0.96, matchedPhrase: core)
        }

        // Check negation, failure status, and internal punctuation on stripped core.
        for tok in blockedCoreTokens {
            if core.contains(tok) {
                return nil
            }
        }

        // Exact conversational match for natural region-first requests (e.g., "你这块的区域可以大一点"),
        // allowed even if prefixed with "你" because it contains no question/quote/negation/multi-clause tokens.
        for rule in orderedRules {
            for phrase in rule.phrases where lower == phrase {
                return MagnifierIntentMatch(intent: rule.intent, confidence: rule.confidence, matchedPhrase: phrase)
            }
        }

        let isPureASCII = core.unicodeScalars.allSatisfy { $0.isASCII }
        let maxLen = isPureASCII ? 22 : 12
        guard core.count <= maxLen else { return nil }

        for pref in narrationPrefixes {
            if core.hasPrefix(pref) {
                return nil
            }
        }

        for rule in orderedRules {
            for phrase in rule.phrases {
                if core.count <= 11 && lower.contains(phrase) && phrase.count >= 3 {
                    return MagnifierIntentMatch(intent: rule.intent, confidence: rule.confidence, matchedPhrase: phrase)
                }
            }
        }
        return nil
    }
}
