import Foundation
import NaturalLanguage

// MARK: - Layer 0.75 Anti-False-Positive Hybrid Context Voice Router

enum RouteAction: String, Codable, Equatable, Sendable {
    case passthrough
    case directTransform = "direct_transform"
    case ghostConfirmSubmit = "ghost_confirm_submit"
    case ghostFillOnly = "ghost_fill_only"
}

struct RouteDecision: Codable, Equatable, Sendable {
    let utterance: String
    let profileId: String
    let composerEmpty: Bool
    let action: RouteAction
    let matchedTrigger: String?
    let renderedCommand: String?
    let extractedArgs: String?
    let risk: CommandRiskLevel?
    let score: Double
    let marginOverSecond: Double
    let matchSource: String
    let rejectReason: String?
    let latencyMs: Double
}

/// Layer 0.75 Hybrid Router mounted after Layer 0.5 (`SystemVoiceIntentMatcher`) and before `VCM1`.
/// - Pass 1 (< 1 ms): Fast lexical exact/confirmed-phrase/substring matching + spoken argument split.
/// - Pass 2 (lazy `NLEmbedding` fallback): Only runs when Pass 1 < 0.90, enforces strict min score & margin,
///   NEVER trusts pure vector match for destructive commands, and caps safe vector hits to Ghost confirmation.
final class ContextVoiceRouter: @unchecked Sendable {
    private let embeddingLock = NSLock()
    private var embeddingLoaded: Bool = false
    private var cachedZhEmbedding: NLEmbedding?

    /// Natural prose / negation / question guard markers signaling normal dictation rather than a slash command.
    private static let proseMarkers: [String] = [
        "帮我把", "这段", "这个文件", "顺便", "怎么", "为什么", "如何", "是什么", "是不是",
        "吗", "呢", "请问", "json", "代码", "函数", "报错", "内存", "数据库",
        "不要", "别", "不是", "能不能", "可以吗", "能否",
    ]

    /// Multi-clause / multi-intent markers checked against the full utterance even after splitting.
    private static let fullUtteranceMultiClauseMarkers: [String] = [
        "顺便", "怎么优化", "帮我把", "然后帮我", "同时帮我",
    ]

    /// Explicit head/argument delimiters for spoken parameterized commands like "压缩一下，重点保留数据库迁移方案".
    private static let argDelimiters: [String] = ["，", ",", "：", ":", "、", " "]

    /// Pure helper checking whether the focused composer was empty (or showing only its placeholder) at `t=0ms`.
    /// Non-empty input boxes ALWAYS passthrough so mid-sentence dictation is never hijacked.
    static func isComposerEmpty(snapshot: AXTextSnapshot) -> Bool {
        guard let before = snapshot.beforeValue else { return false }
        if snapshot.isBeforeValuePlaceholder { return true }
        return before.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func route(
        utterance rawUtterance: String,
        profile: AppCapabilityProfile,
        composerEmpty: Bool
    ) -> RouteDecision {
        let t0 = DispatchTime.now().uptimeNanoseconds
        func elapsedMs() -> Double {
            (Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0 * 1000.0).rounded() / 1000.0
        }

        func makePassthrough(
            reason: String,
            matchedTrigger: String? = nil,
            extractedArgs: String? = nil,
            risk: CommandRiskLevel? = nil,
            score: Double = 0,
            margin: Double = 0,
            source: String = "guardrail"
        ) -> RouteDecision {
            RouteDecision(
                utterance: rawUtterance,
                profileId: profile.profileId,
                composerEmpty: composerEmpty,
                action: .passthrough,
                matchedTrigger: matchedTrigger,
                renderedCommand: nil,
                extractedArgs: extractedArgs,
                risk: risk,
                score: (score * 1000.0).rounded() / 1000.0,
                marginOverSecond: (margin * 1000.0).rounded() / 1000.0,
                matchSource: source,
                rejectReason: reason,
                latencyMs: elapsedMs()
            )
        }

        // Gate 1: Non-empty composer MUST passthrough (zero mid-prompt hijacking).
        guard composerEmpty else {
            return makePassthrough(reason: "non_empty_input_box")
        }

        let cleaned = rawUtterance
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "。！？!?.,，"))
        let lower = cleaned.lowercased()

        guard !cleaned.isEmpty else {
            return makePassthrough(reason: "empty_utterance")
        }

        // Do not double-rewrite if user explicitly dictated a literal `/command`.
        if cleaned.hasPrefix("/") {
            return makePassthrough(reason: "already_slash_literal")
        }

        // Split potential command head + spoken arguments ONLY when head is a concise <= 6-char clause.
        var candidateHead = cleaned
        var candidateArgs: String? = nil
        for delim in Self.argDelimiters {
            if let range = cleaned.range(of: delim) {
                let left = String(cleaned[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                let right = String(cleaned[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !left.isEmpty && left.count <= 6 && !right.isEmpty {
                    candidateHead = left
                    candidateArgs = right
                    break
                }
            }
        }

        // Gate 2: Prose / negation / question anti-hijack guardrail.
        let textToCheckForProse = (candidateArgs == nil) ? lower : candidateHead.lowercased()
        if let hitMarker = Self.proseMarkers.first(where: { textToCheckForProse.contains($0) }) {
            return makePassthrough(reason: "prose_marker:\(hitMarker)")
        }

        // Gate 3: Length guard for bare utterances without split arguments.
        if candidateArgs == nil && cleaned.count > 10 {
            return makePassthrough(reason: "too_long_for_bare_command:\(cleaned.count)")
        }

        // Gate 4: Multi-clause / multi-intent guard across full utterance.
        if let multiHit = Self.fullUtteranceMultiClauseMarkers.first(where: { lower.contains($0) }) {
            return makePassthrough(reason: "multi_clause_prompt:\(multiHit)")
        }

        struct ScoredCandidate {
            let cmd: ProfileCommandEntry
            let score: Double
            let source: String
        }

        // Pass 1: Fast O(N) lexical exact/confirmed-phrase/substring matching (< 1 ms).
        var scored: [ScoredCandidate] = []
        let headLower = candidateHead.lowercased()
        var topLexicalScore = 0.0

        for cmd in profile.commands {
            var bestScore = 0.0
            var bestSource = "none"

            // User-confirmed habits get top lexical priority.
            for phrase in cmd.confirmedPhrases {
                if headLower == phrase.lowercased() {
                    bestScore = 0.995
                    bestSource = "confirmed_phrase"
                    break
                }
            }

            if bestScore < 0.99 {
                for alias in cmd.aliases {
                    let aLow = alias.lowercased()
                    if headLower == aLow || headLower == cmd.trigger.lowercased() {
                        if bestScore < 0.99 {
                            bestScore = 0.99
                            bestSource = "exact_alias"
                        }
                    } else if headLower.count >= 2 && aLow.count >= 2 && (aLow.contains(headLower) || headLower.contains(aLow)) {
                        let ratio = Double(min(headLower.count, aLow.count)) / Double(max(headLower.count, aLow.count))
                        let s = 0.72 + 0.22 * ratio
                        if s > bestScore {
                            bestScore = s
                            bestSource = "substring_alias"
                        }
                    }
                }
            }

            if bestScore > topLexicalScore { topLexicalScore = bestScore }
            if bestScore > 0.35 {
                scored.append(ScoredCandidate(cmd: cmd, score: bestScore, source: bestSource))
            }
        }

        // Pass 2: Lazy NLEmbedding semantic fallback ONLY when Pass 1 has no strong lexical hit (< 0.90).
        if topLexicalScore < 0.90, let emb = lazyZhEmbedding() {
            for cmd in profile.commands {
                var bestEmbScore = 0.0
                for alias in cmd.aliases where alias.range(of: #"\p{Han}"#, options: .regularExpression) != nil {
                    let dist = emb.distance(between: candidateHead, and: alias)
                    if dist.isFinite && dist >= 0 && dist < 1.5 {
                        let sim = max(0.0, min(1.0, 1.0 - dist))
                        if sim > bestEmbScore {
                            bestEmbScore = sim
                        }
                    }
                }
                if bestEmbScore > 0.35 {
                    if let idx = scored.firstIndex(where: { $0.cmd.trigger == cmd.trigger }) {
                        if bestEmbScore > scored[idx].score {
                            scored[idx] = ScoredCandidate(cmd: cmd, score: bestEmbScore, source: "nl_embedding")
                        }
                    } else {
                        scored.append(ScoredCandidate(cmd: cmd, score: bestEmbScore, source: "nl_embedding"))
                    }
                }
            }
        }

        scored.sort {
            if abs($0.score - $1.score) > 0.001 { return $0.score > $1.score }
            return $0.cmd.confirmedCount > $1.cmd.confirmedCount
        }

        guard let top = scored.first else {
            return makePassthrough(reason: "below_threshold", source: "no_match")
        }

        let secondScore = scored.count > 1 ? scored[1].score : 0.0
        let margin = top.score - secondScore

        // Hard safety rule: Destructive commands NEVER trust pure vector fallback.
        if top.source == "nl_embedding" && (top.cmd.risk == .destructive || top.cmd.executionPolicy == .fillOnly) {
            return makePassthrough(
                reason: "destructive_vector_blocked",
                matchedTrigger: top.cmd.trigger,
                risk: top.cmd.risk,
                score: top.score,
                margin: margin,
                source: top.source
            )
        }

        // Strict threshold + margin check (stricter for vector fallback).
        let minScore: Double = (top.source == "nl_embedding") ? 0.70 : 0.78
        let minMargin: Double = (top.source == "nl_embedding") ? 0.08 : 0.05
        if top.score < minScore || (secondScore > 0 && margin < minMargin && top.score < 0.95) {
            return makePassthrough(
                reason: "low_confidence_or_margin",
                matchedTrigger: top.cmd.trigger,
                risk: top.cmd.risk,
                score: top.score,
                margin: margin,
                source: top.source
            )
        }

        // If spoken arguments were extracted, require `acceptsArguments == true` so we never silently drop user words.
        if let args = candidateArgs, !args.isEmpty, !top.cmd.acceptsArguments {
            return makePassthrough(
                reason: "command_does_not_accept_args",
                matchedTrigger: top.cmd.trigger,
                extractedArgs: args,
                risk: top.cmd.risk,
                score: top.score,
                margin: margin,
                source: top.source
            )
        }

        let rendered: String
        if let args = candidateArgs, !args.isEmpty {
            rendered = "\(top.cmd.trigger) \(args)"
        } else {
            rendered = top.cmd.trigger
        }

        // Tiered execution policy:
        // 1. Destructive -> ALWAYS `.ghostFillOnly` (NEVER auto-Enter!)
        // 2. Vector fallback OR parameterized OR first-time/unconfirmed OR gray-zone -> `.ghostConfirmSubmit`
        // 3. Safe + bare + high-confidence lexical (>=0.95) + promoted `.autoSubmit` -> `.directTransform`
        let action: RouteAction
        if top.cmd.risk == .destructive || top.cmd.executionPolicy == .fillOnly {
            action = .ghostFillOnly
        } else if top.source == "nl_embedding" {
            action = .ghostConfirmSubmit
        } else if candidateArgs != nil {
            action = .ghostConfirmSubmit
        } else if top.cmd.executionPolicy == .autoSubmit && top.score >= 0.95 {
            action = .directTransform
        } else {
            action = .ghostConfirmSubmit
        }

        return RouteDecision(
            utterance: rawUtterance,
            profileId: profile.profileId,
            composerEmpty: true,
            action: action,
            matchedTrigger: top.cmd.trigger,
            renderedCommand: rendered,
            extractedArgs: candidateArgs,
            risk: top.cmd.risk,
            score: (top.score * 1000.0).rounded() / 1000.0,
            marginOverSecond: (margin * 1000.0).rounded() / 1000.0,
            matchSource: top.source,
            rejectReason: nil,
            latencyMs: elapsedMs()
        )
    }

    private func lazyZhEmbedding() -> NLEmbedding? {
        embeddingLock.lock()
        defer { embeddingLock.unlock() }
        if !embeddingLoaded {
            cachedZhEmbedding = NLEmbedding.sentenceEmbedding(for: .simplifiedChinese)
            embeddingLoaded = true
        }
        return cachedZhEmbedding
    }
}
