import CoreGraphics
import Foundation

/// High-level semantic voice capability packs exposed in Cue's simplified UI.
/// Instead of forcing users to scroll through dozens of individual hardcoded shortcut rows,
/// capabilities are grouped into 4 coherent domains that can be toggled cleanly.
public enum VoiceIntentPack: String, Codable, CaseIterable, Equatable, Sendable {
    case editing
    case window
    case system
    case optics

    public var displayName: String {
        switch self {
        case .editing: return "编辑与文本"
        case .window: return "浏览与窗口"
        case .system: return "系统与截图"
        case .optics: return "阅读视窗"
        }
    }

    public var summary: String {
        switch self {
        case .editing: return "粘贴、复制、撤销、清空、查找、全选复制等"
        case .window: return "开关标签、刷新、前进后退、切应用、最小化"
        case .system: return "截图、贴图、聚焦搜索、新窗口、页面缩放"
        case .optics: return "开关放大镜、画幅预设、倍率、钉住与形态"
        }
    }

    public var commandCount: Int {
        let neuralCount = VoiceCommand.allCases.filter { $0 != .passDictation && $0.voicePack == self }.count
        let systemCount = SystemVoiceIntent.allCases.filter { $0.pack == self }.count
        let opticsCount = (self == .optics) ? MagnifierVoiceIntent.allCases.count : 0
        return neuralCount + systemCount + opticsCount
    }

    public static var totalVoiceCapabilityCount: Int {
        allCases.reduce(0) { $0 + $1.commandCount }
    }

    public static func defaultEnabledMap() -> [String: Bool] {
        var map: [String: Bool] = [:]
        for pack in allCases {
            map[pack.rawValue] = true
        }
        return map
    }
}

/// A single synthesized macOS key tap inside a voice action sequence.
public struct VoiceKeyStep: Equatable, Sendable {
    public let keyCode: CGKeyCode
    public let flagsRaw: UInt64
    public let delayAfterMs: Int

    public var flags: CGEventFlags { CGEventFlags(rawValue: flagsRaw) }

    public init(keyCode: CGKeyCode, flags: CGEventFlags = [], delayAfterMs: Int = 0) {
        self.keyCode = keyCode
        self.flagsRaw = flags.rawValue
        self.delayAfterMs = delayAfterMs
    }
}

/// Extended local macOS voice intents complementing the 12 core VCM1-INT8 neural shortcuts
/// and the optical magnifier intents. Evaluated deterministically (<0.15ms) with strict
/// P0-1 fail-closed guardrails (never hijacking questions, narrations, or multi-clause speech).
public enum SystemVoiceIntent: String, Codable, CaseIterable, Equatable, Sendable {
    // Editing & Text (7)
    case clearAll
    case deleteLine
    case copyAll
    case find
    case findReplace
    case escape
    case emojiPicker

    // Window & Browser Navigation (10)
    case newTab
    case closeTab
    case reopenTab
    case nextTab
    case prevTab
    case refreshPage
    case goBack
    case goForward
    case switchApp
    case minimizeWindow

    // System & Page Zoom (5)
    case spotlight
    case newWindow
    case pageZoomIn
    case pageZoomOut
    case pageZoomReset

    public var canonicalName: String {
        switch self {
        case .clearAll: return "CLEAR_ALL"
        case .deleteLine: return "DELETE_LINE"
        case .copyAll: return "COPY_ALL"
        case .find: return "FIND"
        case .findReplace: return "FIND_REPLACE"
        case .escape: return "ESCAPE"
        case .emojiPicker: return "EMOJI_PICKER"
        case .newTab: return "NEW_TAB"
        case .closeTab: return "CLOSE_TAB"
        case .reopenTab: return "REOPEN_TAB"
        case .nextTab: return "NEXT_TAB"
        case .prevTab: return "PREV_TAB"
        case .refreshPage: return "REFRESH_PAGE"
        case .goBack: return "GO_BACK"
        case .goForward: return "GO_FORWARD"
        case .switchApp: return "SWITCH_APP"
        case .minimizeWindow: return "MINIMIZE_WINDOW"
        case .spotlight: return "SPOTLIGHT"
        case .newWindow: return "NEW_WINDOW"
        case .pageZoomIn: return "PAGE_ZOOM_IN"
        case .pageZoomOut: return "PAGE_ZOOM_OUT"
        case .pageZoomReset: return "PAGE_ZOOM_RESET"
        }
    }

    public var pack: VoiceIntentPack {
        switch self {
        case .clearAll, .deleteLine, .copyAll, .find, .findReplace, .escape, .emojiPicker:
            return .editing
        case .newTab, .closeTab, .reopenTab, .nextTab, .prevTab, .refreshPage, .goBack, .goForward, .switchApp, .minimizeWindow:
            return .window
        case .spotlight, .newWindow, .pageZoomIn, .pageZoomOut, .pageZoomReset:
            return .system
        }
    }

    public var displayName: String {
        switch self {
        case .clearAll: return "清空内容"
        case .deleteLine: return "删掉这行"
        case .copyAll: return "全选复制"
        case .find: return "查找"
        case .findReplace: return "查找替换"
        case .escape: return "退出 / ESC"
        case .emojiPicker: return "表情面板"
        case .newTab: return "新建标签"
        case .closeTab: return "关闭标签"
        case .reopenTab: return "恢复标签"
        case .nextTab: return "下个标签"
        case .prevTab: return "上个标签"
        case .refreshPage: return "刷新页面"
        case .goBack: return "后退一页"
        case .goForward: return "前进一页"
        case .switchApp: return "切换应用"
        case .minimizeWindow: return "最小化窗口"
        case .spotlight: return "聚焦搜索"
        case .newWindow: return "新建窗口"
        case .pageZoomIn: return "页面放大"
        case .pageZoomOut: return "页面缩小"
        case .pageZoomReset: return "还原缩放"
        }
    }

    public var shortcutDisplay: String {
        switch self {
        case .clearAll: return "⌘A+⌫"
        case .deleteLine: return "⌘⌫"
        case .copyAll: return "⌘A+⌘C"
        case .find: return "⌘F"
        case .findReplace: return "⌥⌘F"
        case .escape: return "⎋"
        case .emojiPicker: return "⌃⌘Space"
        case .newTab: return "⌘T"
        case .closeTab: return "⌘W"
        case .reopenTab: return "⌘⇧T"
        case .nextTab: return "⌃⇥"
        case .prevTab: return "⌃⇧⇥"
        case .refreshPage: return "⌘R"
        case .goBack: return "⌘["
        case .goForward: return "⌘]"
        case .switchApp: return "⌘⇥"
        case .minimizeWindow: return "⌘M"
        case .spotlight: return "⌘Space"
        case .newWindow: return "⌘N"
        case .pageZoomIn: return "⌘+"
        case .pageZoomOut: return "⌘-"
        case .pageZoomReset: return "⌘0"
        }
    }

    public var hudLabel: String {
        "⚡ \(displayName) \(shortcutDisplay)"
    }

    /// True if this intent intentionally clears/deletes the original selection or line.
    public var replacesOriginalSelection: Bool {
        switch self {
        case .clearAll, .deleteLine:
            return true
        default:
            return false
        }
    }

    /// True if this intent is safe and meaningful outside a text input field (Desktop / Browser / Finder).
    public var isGlobalWithoutTextField: Bool {
        switch self {
        case .clearAll, .deleteLine, .findReplace, .emojiPicker:
            return false
        default:
            return true
        }
    }

    /// Exact macOS virtual key sequence for this intent.
    public var keySteps: [VoiceKeyStep] {
        switch self {
        case .clearAll:
            return [
                VoiceKeyStep(keyCode: 0, flags: [.maskCommand], delayAfterMs: 45), // ⌘A
                VoiceKeyStep(keyCode: 51, flags: []), // ⌫
            ]
        case .deleteLine:
            return [VoiceKeyStep(keyCode: 51, flags: [.maskCommand])] // ⌘⌫
        case .copyAll:
            return [
                VoiceKeyStep(keyCode: 0, flags: [.maskCommand], delayAfterMs: 45), // ⌘A
                VoiceKeyStep(keyCode: 8, flags: [.maskCommand]), // ⌘C
            ]
        case .find:
            return [VoiceKeyStep(keyCode: 3, flags: [.maskCommand])] // ⌘F
        case .findReplace:
            return [VoiceKeyStep(keyCode: 3, flags: [.maskCommand, .maskAlternate])] // ⌥⌘F
        case .escape:
            return [VoiceKeyStep(keyCode: 53, flags: [])] // ESC
        case .emojiPicker:
            return [VoiceKeyStep(keyCode: 49, flags: [.maskControl, .maskCommand])] // ⌃⌘Space
        case .newTab:
            return [VoiceKeyStep(keyCode: 17, flags: [.maskCommand])] // ⌘T
        case .closeTab:
            return [VoiceKeyStep(keyCode: 13, flags: [.maskCommand])] // ⌘W
        case .reopenTab:
            return [VoiceKeyStep(keyCode: 17, flags: [.maskCommand, .maskShift])] // ⌘⇧T
        case .nextTab:
            return [VoiceKeyStep(keyCode: 48, flags: [.maskControl])] // ⌃Tab
        case .prevTab:
            return [VoiceKeyStep(keyCode: 48, flags: [.maskControl, .maskShift])] // ⌃⇧Tab
        case .refreshPage:
            return [VoiceKeyStep(keyCode: 15, flags: [.maskCommand])] // ⌘R
        case .goBack:
            return [VoiceKeyStep(keyCode: 33, flags: [.maskCommand])] // ⌘[
        case .goForward:
            return [VoiceKeyStep(keyCode: 30, flags: [.maskCommand])] // ⌘]
        case .switchApp:
            return [VoiceKeyStep(keyCode: 48, flags: [.maskCommand])] // ⌘Tab
        case .minimizeWindow:
            return [VoiceKeyStep(keyCode: 46, flags: [.maskCommand])] // ⌘M
        case .spotlight:
            return [VoiceKeyStep(keyCode: 49, flags: [.maskCommand])] // ⌘Space
        case .newWindow:
            return [VoiceKeyStep(keyCode: 45, flags: [.maskCommand])] // ⌘N
        case .pageZoomIn:
            return [VoiceKeyStep(keyCode: 24, flags: [.maskCommand])] // ⌘=
        case .pageZoomOut:
            return [VoiceKeyStep(keyCode: 27, flags: [.maskCommand])] // ⌘-
        case .pageZoomReset:
            return [VoiceKeyStep(keyCode: 29, flags: [.maskCommand])] // ⌘0
        }
    }
}

public struct SystemVoiceIntentMatch: Equatable, Sendable {
    public let intent: SystemVoiceIntent
    public let confidence: Float
    public let matchedPhrase: String

    public init(intent: SystemVoiceIntent, confidence: Float, matchedPhrase: String) {
        self.intent = intent
        self.confidence = confidence
        self.matchedPhrase = matchedPhrase
    }
}

/// Deterministic, fail-closed matcher for extended local macOS voice intents.
/// Applies strict P0-1 structural/lexical guardrails before matching exact or anchored short commands.
public enum SystemVoiceIntentMatcher {
    private static let trailingStripSet: Set<Unicode.Scalar> = Set(
        ["。", "！", ".", "!", " ", "\t", "\r", "\n", "吧", "呀", "啊", "呢", "哦"].compactMap { $0.unicodeScalars.first }
    )

    private static let politePrefixes: [String] = [
        "帮我", "请帮我", "麻烦", "请", "给我",
    ]

    private static let questionOrQuoteTokens: [String] = [
        "?", "？", "\"", "'", "“", "”", "「", "」", "`", "《", "》",
        "吗", "怎么", "为啥", "为什么", "什么", "哪个", "哪里", "是否", "是不是", "能不能",
        "原样输入", "打字输入", "原样", "两个字", "这几个字",
    ]

    private static let internalPunctChars: [String] = [
        "，", ",", "：", ":", "；", ";", "、", "。", "…",
    ]

    private static let negationOrStatusTokens: [String] = [
        "不要", "别", "不用", "不能", "没法", "无法", "还没", "没有", "未", "不想", "不",
        "算了", "暂停",
        "失败", "报错", "错误", "出错", "异常", "不行", "不了", "没用", "没反应", "不对",
        "问题", "卡住", "好慢", "太慢", "崩", "挂了", "乱了", "丢了", "坏了",
        "成功", "完成", "过了", "好了", "好看", "难看", "好用",
        "快捷键", "功能", "按钮", "软件", "工具",
    ]

    private static let narrationPrefixes: [String] = [
        "我", "你", "他", "她", "它", "咱", "咱们", "他们", "她们", "你们", "我们", "别人", "对方", "老板",
        "刚", "已经", "曾经", "之前", "昨天", "今天", "明天",
        "这", "那", "如果", "要是", "假如", "觉得", "好像", "应该", "听说", "记得", "最好", "千万",
        "系统", "程序", "微信", "电脑", "手机",
    ]

    /// Ordered from most specific (compound / multi-word) to shorter single commands.
    /// Every phrase is normalized lowercase and matched strictly against the stripped core
    /// (optionally after stripping a polite prefix like "帮我"), preventing false positives in prose.
    private static let orderedExactRules: [(intent: SystemVoiceIntent, phrases: [String], confidence: Float)] = [
        // Compound editing commands first so they never fall through to single-word neural intents
        (.copyAll, [
            "全选复制", "全选并复制", "全部复制", "复制全部", "复制所有", "全部拷贝", "全拷下来", "copy all",
        ], 0.96),
        (.clearAll, [
            "清空", "清空输入框", "清空输入", "清空内容", "全部删除", "全删了", "全删掉", "全部清空", "clear all",
        ], 0.95),
        (.deleteLine, [
            "删掉这行", "删除这行", "删这一行", "删除这一行", "删掉整行", "删除整行", "delete line",
        ], 0.95),
        (.findReplace, [
            "查找替换", "查找并替换", "搜索替换", "批量替换", "替换一下", "find and replace", "find replace",
        ], 0.96),
        (.find, [
            "查找", "查找一下", "页内查找", "页面查找", "搜一下", "搜索一下", "打开查找", "find",
        ], 0.95),
        (.escape, [
            "按esc", "esc", "退出弹窗", "取消弹窗", "退出当前", "escape",
        ], 0.95),
        (.emojiPicker, [
            "打开表情", "表情面板", "表情符号", "发个表情", "emoji",
        ], 0.95),

        // Browser & Window navigation
        (.reopenTab, [
            "恢复标签", "恢复标签页", "撤销关闭", "恢复刚才的网页", "恢复关闭的标签", "reopen tab",
        ], 0.96),
        (.newTab, [
            "新建标签", "新建标签页", "新开标签", "新开标签页", "开新标签", "开个新标签", "new tab",
        ], 0.96),
        (.closeTab, [
            "关闭标签", "关掉标签", "关闭标签页", "关掉标签页", "关标签", "关标签页",
            "关闭当前页", "关掉当前页", "关闭窗口", "关掉窗口", "close tab", "close window",
        ], 0.96),
        (.nextTab, [
            "下个标签", "下一个标签", "下个标签页", "下一个标签页", "切到下个标签", "切换下个标签", "next tab",
        ], 0.96),
        (.prevTab, [
            "上个标签", "上一个标签", "上个标签页", "上一个标签页", "切到上个标签", "切换上个标签", "previous tab", "prev tab",
        ], 0.96),
        (.refreshPage, [
            "刷新", "刷新页面", "刷新一下", "刷新网页", "重新加载", "refresh", "reload",
        ], 0.96),
        (.goBack, [
            "后退", "后退一页", "返回上一页", "上一页", "退回上一页", "网页后退", "go back",
        ], 0.95),
        (.goForward, [
            "前进", "前进一页", "前进下一页", "下一页", "网页前进", "go forward",
        ], 0.95),
        (.switchApp, [
            "切换应用", "切回上个应用", "切到上个应用", "上个应用", "切个应用", "换个应用", "switch app",
        ], 0.95),
        (.minimizeWindow, [
            "最小化", "最小化窗口", "窗口最小化", "收起窗口", "minimize", "minimize window",
        ], 0.95),

        // System & Page Zoom
        (.spotlight, [
            "打开聚焦", "聚焦搜索", "全局搜索", "打开搜索", "spotlight",
        ], 0.96),
        (.newWindow, [
            "新建窗口", "开新窗口", "新开窗口", "打开新窗口", "new window",
        ], 0.96),
        (.pageZoomReset, [
            "还原缩放", "重置缩放", "恢复缩放", "恢复默认大小", "页面还原", "reset zoom",
        ], 0.96),
        (.pageZoomIn, [
            "页面放大", "网页放大", "放大页面", "放大网页", "page zoom in",
        ], 0.95),
        (.pageZoomOut, [
            "页面缩小", "网页缩小", "缩小页面", "缩小网页", "page zoom out",
        ], 0.95),
    ]

    /// Matches a short, unambiguous local system/browser/editing voice command.
    /// Returns `nil` for any question, quote, negation, narration, multi-clause sentence, or unmatched text.
    public static func match(_ rawText: String) -> SystemVoiceIntentMatch? {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Check question & quote markers BEFORE stripping punctuation
        for tok in questionOrQuoteTokens {
            if trimmed.contains(tok) {
                return nil
            }
        }

        // Strip trailing sentence-ending punctuation & soft particles
        var scalars = Array(trimmed.unicodeScalars)
        while let last = scalars.last, trailingStripSet.contains(last) {
            scalars.removeLast()
        }
        let core = String(String.UnicodeScalarView(scalars))
        guard !core.isEmpty else { return nil }

        // Internal punctuation indicates multi-clause dictation
        for p in internalPunctChars {
            if core.contains(p) {
                return nil
            }
        }

        let isPureASCII = core.unicodeScalars.allSatisfy { $0.isASCII }
        let maxLen = isPureASCII ? 20 : 10
        guard core.count <= maxLen else { return nil }

        // Negation or status words
        for tok in negationOrStatusTokens {
            if core.contains(tok) {
                return nil
            }
        }

        // Past-tense / third-person narration prefixes
        for pref in narrationPrefixes {
            if core.hasPrefix(pref) {
                return nil
            }
        }

        let lowerCore = core.lowercased()
        var strippedPolite = lowerCore
        for prefix in politePrefixes {
            if strippedPolite.hasPrefix(prefix) && strippedPolite.count > prefix.count {
                strippedPolite = String(strippedPolite.dropFirst(prefix.count))
                break
            }
        }

        for rule in orderedExactRules {
            for phrase in rule.phrases {
                if lowerCore == phrase || strippedPolite == phrase {
                    return SystemVoiceIntentMatch(
                        intent: rule.intent,
                        confidence: rule.confidence,
                        matchedPhrase: phrase
                    )
                }
            }
        }

        return nil
    }
}
