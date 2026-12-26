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

    /// True if this command can meaningfully execute even when no text input field is focused (e.g., Desktop / Preview).
    var isGlobalWithoutTextField: Bool {
        switch self {
        case .pinImage, .screenshot, .copy, .paste, .undo, .redo, .save, .selectAll, .enter:
            return true
        case .passDictation, .cut, .newline, .pasteAndSend:
            return false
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
}
