import Foundation

/// Natural voice intents that directly drive the Boundless Optical Magnifier.
/// Evaluated with the same fail-closed safety philosophy as `CommandGuardrail`:
/// questions, negations, long narrations, and multi-clause sentences always pass through untouched.
public enum MagnifierVoiceIntent: String, Codable, Equatable, CaseIterable, Sendable {
    case enable
    case disable
    case toggle
    case zoomIn
    case zoomOut
    case enlargeArea
    case shrinkArea
    case shapeCircle
    case shapeRoundedRect

    public var canonicalName: String {
        switch self {
        case .enable: return "MAGNIFIER_ON"
        case .disable: return "MAGNIFIER_OFF"
        case .toggle: return "MAGNIFIER_TOGGLE"
        case .zoomIn: return "MAGNIFIER_ZOOM_IN"
        case .zoomOut: return "MAGNIFIER_ZOOM_OUT"
        case .enlargeArea: return "MAGNIFIER_AREA_UP"
        case .shrinkArea: return "MAGNIFIER_AREA_DOWN"
        case .shapeCircle: return "MAGNIFIER_CIRCLE"
        case .shapeRoundedRect: return "MAGNIFIER_RECT"
        }
    }

    public var displayName: String {
        switch self {
        case .enable: return "开启放大镜"
        case .disable: return "关闭放大镜"
        case .toggle: return "切换放大镜"
        case .zoomIn: return "提高倍率"
        case .zoomOut: return "降低倍率"
        case .enlargeArea: return "扩大视野"
        case .shrinkArea: return "缩小视野"
        case .shapeCircle: return "圆形镜片"
        case .shapeRoundedRect: return "圆角视窗"
        }
    }

    public var shortcutBadge: String {
        switch self {
        case .enable, .disable, .toggle: return "⌥⌘Z"
        case .zoomIn: return "⌥⌘="
        case .zoomOut: return "⌥⌘-"
        case .enlargeArea: return "⌥⌘]"
        case .shrinkArea: return "⌥⌘["
        case .shapeCircle: return "◎"
        case .shapeRoundedRect: return "▢"
        }
    }

    public var sampleTriggers: [String] {
        switch self {
        case .enable: return ["打开放大镜", "开启放大镜", "看不清放大一下"]
        case .disable: return ["关闭放大镜", "关掉放大镜", "收起放大镜"]
        case .toggle: return ["放大镜", "切换放大镜"]
        case .zoomIn: return ["放大一点", "再放大一点", "倍率高一点"]
        case .zoomOut: return ["缩小一点", "倍率低一点", "别那么大"]
        case .enlargeArea: return ["镜头大一点", "视野大一点", "区域大一点"]
        case .shrinkArea: return ["镜头小一点", "视野小一点", "区域小一点"]
        case .shapeCircle: return ["圆形放大镜", "切换圆形镜片"]
        case .shapeRoundedRect: return ["方形放大镜", "圆角视窗"]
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
        (.shapeCircle, [
            "圆形放大镜", "圆形镜片", "换成圆形", "切圆形镜片", "circle lens", "round lens"
        ], 0.95),
        (.shapeRoundedRect, [
            "方形放大镜", "圆角视窗", "换成方形", "换成圆角", "rect lens", "rounded lens"
        ], 0.95),
        (.enlargeArea, [
            "镜头大一点", "视野大一点", "区域大一点", "范围大一点", "放大镜大一点", "窗口大一点",
            "扩大视野", "扩大范围", "视野调大", "区域调大", "larger lens", "bigger area"
        ], 0.95),
        (.shrinkArea, [
            "镜头小一点", "视野小一点", "区域小一点", "范围小一点", "放大镜小一点", "窗口小一点",
            "缩小视野", "缩小范围", "视野调小", "区域调小", "smaller lens", "smaller area"
        ], 0.95),
        (.zoomIn, [
            "放大一点", "再放大一点", "再大一点", "倍率高一点", "倍率大一点", "调高倍率", "放大倍率",
            "zoom in", "more zoom"
        ], 0.94),
        (.zoomOut, [
            "缩小一点", "再缩小一点", "倍率低一点", "倍率小一点", "调低倍率", "减小倍率",
            "zoom out", "less zoom"
        ], 0.94),
        (.toggle, [
            "切换放大镜", "放大镜", "toggle magnifier", "magnifier"
        ], 0.93),
    ]

    /// Matches a short, unambiguous magnifier voice command. Returns `nil` for ordinary speech.
    public static func match(_ rawText: String) -> MagnifierIntentMatch? {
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

        // Check negation, failure status, and internal punctuation on stripped core.
        for tok in blockedCoreTokens {
            if core.contains(tok) {
                return nil
            }
        }

        let isPureASCII = core.unicodeScalars.allSatisfy { $0.isASCII }
        let maxLen = isPureASCII ? 22 : 11
        guard core.count <= maxLen else { return nil }

        for pref in narrationPrefixes {
            if core.hasPrefix(pref) {
                return nil
            }
        }

        for rule in orderedRules {
            for phrase in rule.phrases {
                if lower == phrase || (core.count <= 10 && lower.contains(phrase) && phrase.count >= 3) {
                    return MagnifierIntentMatch(intent: rule.intent, confidence: rule.confidence, matchedPhrase: phrase)
                }
            }
        }
        return nil
    }
}
