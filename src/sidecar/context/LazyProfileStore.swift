import Darwin
import Foundation

// MARK: - Standard Zero-Hardcoding AppCapabilityProfile Schema

enum CommandRiskLevel: String, Codable, Equatable, Sendable {
    case safe
    case destructive
}

enum ExecutionPolicy: String, Codable, Equatable, Sendable {
    /// High-confidence, safe, previously confirmed (`confirmedCount >= threshold`) -> instant replace + submit.
    case autoSubmit = "auto_submit"
    /// First-time safe, gray-zone, or parameterized command -> Ghost Transform Pill confirm -> submit.
    case confirmThenSubmit = "confirm_then_submit"
    /// Destructive command (e.g. /clear, /reset, /quit) -> ALWAYS Ghost Pill + Fill-Only (NEVER auto-Enter!).
    case fillOnly = "fill_only"
}

struct ProfileCommandEntry: Codable, Equatable, Sendable {
    let trigger: String
    let title: String
    var description: String
    var aliases: [String]
    var confirmedPhrases: [String]
    let risk: CommandRiskLevel
    var executionPolicy: ExecutionPolicy
    let acceptsArguments: Bool
    var source: String
    var confirmedCount: Int

    enum CodingKeys: String, CodingKey {
        case trigger, title, description, aliases, confirmedPhrases, risk, executionPolicy, acceptsArguments, source, confirmedCount
    }

    init(
        trigger: String,
        title: String,
        description: String,
        aliases: [String],
        confirmedPhrases: [String] = [],
        risk: CommandRiskLevel,
        executionPolicy: ExecutionPolicy,
        acceptsArguments: Bool,
        source: String,
        confirmedCount: Int = 0
    ) {
        self.trigger = trigger
        self.title = title
        self.description = description
        self.aliases = aliases
        self.confirmedPhrases = confirmedPhrases
        self.risk = risk
        self.executionPolicy = (risk == .destructive) ? .fillOnly : executionPolicy
        self.acceptsArguments = acceptsArguments
        self.source = source
        self.confirmedCount = confirmedCount
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        trigger = try c.decode(String.self, forKey: .trigger)
        title = try c.decode(String.self, forKey: .title)
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        aliases = try c.decodeIfPresent([String].self, forKey: .aliases) ?? []
        confirmedPhrases = try c.decodeIfPresent([String].self, forKey: .confirmedPhrases) ?? []
        risk = try c.decodeIfPresent(CommandRiskLevel.self, forKey: .risk) ?? .safe
        let decodedPolicy = try c.decodeIfPresent(ExecutionPolicy.self, forKey: .executionPolicy) ?? .confirmThenSubmit
        executionPolicy = (risk == .destructive) ? .fillOnly : decodedPolicy
        acceptsArguments = try c.decodeIfPresent(Bool.self, forKey: .acceptsArguments) ?? false
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? "seed"
        confirmedCount = try c.decodeIfPresent(Int.self, forKey: .confirmedCount) ?? 0
    }
}

struct AppCapabilityProfile: Codable, Equatable, Sendable {
    let schemaVersion: String
    let profileId: String
    let appBundleId: String
    let appName: String
    let subContext: String
    let surfaceType: SurfaceType
    let commandPrefix: String
    var updatedAt: String
    var sources: [String]
    var commands: [ProfileCommandEntry]
}

// MARK: - Generic Background Profile Store (Zero App-Specific Hardcoded Adapters)

final class LazyProfileStore: @unchecked Sendable {
    static let currentSchemaVersion = "1.0"
    static let defaultAutoSubmitThreshold = 3

    static var defaultProfilesDirectory: String {
        NSHomeDirectory() + "/.config/cue/profiles"
    }

    static var defaultLocalSkillDirectories: [String] {
        [
            "~/.agents/skills",
            "~/.claude/skills",
            "~/.claude/commands",
            "~/.codex/prompts",
            "~/.codex/skills",
            "~/.gemini/config/skills",
        ]
    }

    /// Thin, universal slash seeds (application-agnostic semantics).
    private static let genericSlashSeeds: [(trigger: String, description: String)] = [
        ("/compact", "Compact conversation context to free token window"),
        ("/usage", "Inspect current usage quota and rate limits"),
        ("/status", "Show current session and runtime status"),
        ("/clear", "Clear conversation history and start fresh"),
        ("/model", "Switch or configure active AI model"),
        ("/diff", "View uncommitted workspace changes"),
        ("/review", "Review code changes and pull request diffs"),
        ("/new", "Start a brand new conversation thread"),
        ("/plan", "Enter structured step-by-step planning mode"),
        ("/reset", "Reset current session state"),
        ("/quit", "Quit current interactive CLI session"),
        ("/help", "Show available commands and shortcuts"),
        ("/cost", "Show token cost and billing breakdown"),
        ("/mcp", "Inspect connected MCP tool servers"),
        ("/doctor", "Run environment diagnostics and health checks"),
        ("/resume", "Resume a previous conversation session"),
        ("/init", "Initialize project instructions or configuration"),
        ("/fast", "Toggle fast execution mode"),
        ("/permissions", "Inspect or modify tool permissions"),
    ]

    /// Generic bilingual semantic aliases indexed ONLY by standard command stem (zero app hardcoding).
    static let conceptAliases: [String: (aliases: [String], acceptsArgs: Bool)] = [
        "compact": (["压缩", "压缩它", "压缩一下", "压缩上下文", "精简上下文", "折叠对话", "整理上下文"], true),
        "usage": (["用量", "看看用量", "查看用量", "剩余额度", "查看剩余额度", "看看额度", "额度", "耗费", "token用量"], false),
        "cost": (["花费", "看看费用", "查看消费", "账单"], false),
        "status": (["状态", "看看状态", "查看状态", "当前状态", "会话状态"], false),
        "clear": (["清空", "清空对话", "清空上下文", "清除对话", "重置会话", "重置对话"], false),
        "new": (["新建对话", "新开会话", "新开对话", "重新开始"], false),
        "reset": (["重置", "重置会话", "重置对话"], false),
        "quit": (["退出会话", "退出终端", "结束会话"], false),
        "model": (["切换模型", "换个模型", "选模型", "模型设置"], true),
        "plan": (["做个计划", "制定计划", "进入计划模式", "先规划一下"], true),
        "review": (["代码审查", "帮我review", "检查代码", "审查变更"], true),
        "diff": (["查看改动", "看看diff", "查看差异", "代码变更"], false),
        "fast": (["快速模式", "开启加速", "切换快速"], false),
        "permissions": (["权限设置", "查看权限", "修改权限"], false),
        "init": (["初始化", "生成指南", "初始化项目"], false),
        "help": (["帮助", "查看命令", "命令列表"], false),
        "mcp": (["查看mcp", "工具服务", "mcp状态"], false),
        "doctor": (["诊断", "健康检查", "环境检查"], false),
        "resume": (["恢复会话", "继续上次对话"], true),
    ]

    private static let destructiveKeywords: Set<String> = [
        "clear", "reset", "delete", "purge", "wipe", "discard", "rm", "logout", "exit", "quit", "kill", "stop", "new",
    ]

    private static let destructiveDescriptionNeedles: [String] = [
        "clear conversation", "delete", "permanently", "reset session", "reset current",
        "fresh thread", "wipe", "remove stored", "purge", "quit current",
    ]

    private let lock = NSLock()
    private let ioQueue = DispatchQueue(label: "io.pocketlake.cue.context.profile-store", qos: .background)
    let profilesDirectory: String
    let localSkillDirectories: [String]
    let autoSubmitThreshold: Int

    private var memoryCache: [String: AppCapabilityProfile] = [:]
    private var cachedSkillItems: [SlashCommandObservation] = []
    private var cachedSkillMtimeSignature: String = ""
    private var lastSkillCheckAt: TimeInterval = 0

    init(
        profilesDirectory: String = LazyProfileStore.defaultProfilesDirectory,
        localSkillDirectories: [String] = LazyProfileStore.defaultLocalSkillDirectories,
        autoSubmitThreshold: Int = LazyProfileStore.defaultAutoSubmitThreshold
    ) {
        self.profilesDirectory = profilesDirectory
        self.localSkillDirectories = localSkillDirectories
        self.autoSubmitThreshold = max(1, autoSubmitThreshold)
    }

    // MARK: - Generic Classification & Keys

    static func classifyRisk(trigger: String, description: String) -> CommandRiskLevel {
        let bare = trigger.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/:$"))
        if destructiveKeywords.contains(bare) { return .destructive }
        let lowerDesc = description.lowercased()
        if destructiveDescriptionNeedles.contains(where: { lowerDesc.contains($0) }) {
            return .destructive
        }
        return .safe
    }

    static func contextKey(bundleId: String, subContext: String = "default") -> String {
        let cleanBundle = sanitizeFileComponent(bundleId.isEmpty ? "unknown-app" : bundleId)
        let cleanSub = sanitizeFileComponent(subContext.isEmpty ? "default" : subContext)
        if cleanSub == "default" {
            return cleanBundle
        }
        return "\(cleanBundle)__\(cleanSub)"
    }

    func profileFileURL(for contextKey: String) -> URL {
        let safe = Self.sanitizeFileComponent(contextKey)
        return URL(fileURLWithPath: profilesDirectory).appendingPathComponent("\(safe).json")
    }

    // MARK: - Hot-Path Access (Zero Blocking I/O)

    /// Returns a ready-to-route `AppCapabilityProfile` in sub-millisecond time.
    /// Triggers low-priority background skill refresh / disk hydration if needed.
    func profileForHotPath(
        bundleId: String,
        appName: String,
        subContext: String = "default",
        surfaceType: SurfaceType = .guiComposer,
        workspaceDir: String? = nil
    ) -> AppCapabilityProfile {
        let key = Self.contextKey(bundleId: bundleId, subContext: subContext)

        lock.lock()
        if let existing = memoryCache[key] {
            let needsSkillRefresh = (ProcessInfo.processInfo.systemUptime - lastSkillCheckAt) > 15.0
            lock.unlock()
            if needsSkillRefresh {
                refreshSkillsInBackground(for: key, workspaceDir: workspaceDir)
            }
            return existing
        }
        let skillsSnapshot = cachedSkillItems
        lock.unlock()

        // Try fast disk load if persisted previously; otherwise build immediately from generic seeds + cached skills.
        let profile: AppCapabilityProfile
        if let loaded = loadProfileFromDisk(contextKey: key) {
            profile = mergeObservationsIntoProfile(
                loaded,
                observations: Self.seedObservations() + skillsSnapshot,
                sourceLabel: "seed_and_skills"
            )
        } else {
            profile = buildFreshProfile(
                contextKey: key,
                appBundleId: bundleId,
                appName: appName,
                subContext: subContext,
                surfaceType: surfaceType,
                observations: Self.seedObservations() + skillsSnapshot,
                sourceLabels: skillsSnapshot.isEmpty ? ["generic_seed"] : ["generic_seed", "local_skills_dir"]
            )
        }

        lock.lock()
        memoryCache[key] = profile
        lock.unlock()

        refreshSkillsInBackground(for: key, workspaceDir: workspaceDir)
        return profile
    }

    /// Synchronously refreshes local skills + persists profile (ideal for explicit refresh & deterministic unit tests).
    @discardableResult
    func refreshLocalSkillsSync(
        bundleId: String,
        appName: String,
        subContext: String = "default",
        surfaceType: SurfaceType = .guiComposer,
        workspaceDir: String? = nil,
        persist: Bool = true
    ) -> AppCapabilityProfile {
        let key = Self.contextKey(bundleId: bundleId, subContext: subContext)
        let dirs = effectiveSkillDirectories(workspaceDir: workspaceDir)
        let scanned = Self.scanLocalSkillDirectories(dirs)
        let sig = Self.computeDirectoryMtimeSignature(dirs)

        lock.lock()
        cachedSkillItems = scanned
        cachedSkillMtimeSignature = sig
        lastSkillCheckAt = ProcessInfo.processInfo.systemUptime
        lock.unlock()

        let base = profileForHotPath(
            bundleId: bundleId,
            appName: appName,
            subContext: subContext,
            surfaceType: surfaceType,
            workspaceDir: workspaceDir
        )
        let updated = mergeObservationsIntoProfile(
            base,
            observations: scanned,
            sourceLabel: "local_skills_dir"
        )
        lock.lock()
        memoryCache[key] = updated
        lock.unlock()

        if persist {
            saveProfileToDisk(updated, contextKey: key)
        }
        return updated
    }

    /// Incrementally merges OCR-observed `/` menu commands (applying `1↔l`/`0↔o` glyph correction)
    /// while preserving all user confirmation history and persists atomically to disk.
    @discardableResult
    func mergeObservedCommands(
        contextKey: String,
        appBundleId: String,
        appName: String,
        subContext: String,
        surfaceType: SurfaceType,
        observations: [SlashCommandObservation],
        sourceLabel: String = "vision_ocr_slash_menu",
        persist: Bool = true
    ) -> AppCapabilityProfile {
        let corrected = observations.map { obs in
            SlashCommandObservation(
                command: SlashOCRParser.correctGlyphs(command: obs.command, description: obs.description),
                description: obs.description,
                source: obs.source,
                confidence: obs.confidence
            )
        }

        lock.lock()
        let existing = memoryCache[contextKey] ?? loadProfileFromDisk(contextKey: contextKey) ?? buildFreshProfile(
            contextKey: contextKey,
            appBundleId: appBundleId,
            appName: appName,
            subContext: subContext,
            surfaceType: surfaceType,
            observations: Self.seedObservations(),
            sourceLabels: ["generic_seed"]
        )
        let merged = mergeObservationsIntoProfile(existing, observations: corrected, sourceLabel: sourceLabel)
        memoryCache[contextKey] = merged
        lock.unlock()

        if persist {
            saveProfileToDisk(merged, contextKey: contextKey)
        }
        return merged
    }

    /// Records a user confirmation from the Ghost Pill so frequently confirmed safe phrases
    /// automatically promote into `.autoSubmit` (directTransform). Destructive commands ALWAYS stay `.fillOnly`.
    @discardableResult
    func recordConfirmation(
        contextKey: String,
        appBundleId: String,
        appName: String,
        subContext: String,
        surfaceType: SurfaceType,
        trigger: String,
        spokenPhrase: String? = nil,
        persist: Bool = true
    ) -> AppCapabilityProfile {
        let normalizedTrigger = trigger.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedPhrase = spokenPhrase?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "。！？!?.,，"))
            .lowercased()

        lock.lock()
        var profile = memoryCache[contextKey] ?? loadProfileFromDisk(contextKey: contextKey) ?? buildFreshProfile(
            contextKey: contextKey,
            appBundleId: appBundleId,
            appName: appName,
            subContext: subContext,
            surfaceType: surfaceType,
            observations: Self.seedObservations(),
            sourceLabels: ["generic_seed"]
        )

        if let idx = profile.commands.firstIndex(where: { $0.trigger.lowercased() == normalizedTrigger }) {
            var entry = profile.commands[idx]
            entry.confirmedCount += 1
            if let phrase = cleanedPhrase, !phrase.isEmpty, phrase.count <= 10, !phrase.contains(" ") {
                if !entry.confirmedPhrases.contains(phrase) {
                    entry.confirmedPhrases.append(phrase)
                }
                if !entry.aliases.contains(phrase) {
                    entry.aliases.append(phrase)
                }
            }
            if entry.risk == .destructive {
                entry.executionPolicy = .fillOnly
            } else if entry.confirmedCount >= autoSubmitThreshold {
                entry.executionPolicy = .autoSubmit
            }
            profile.commands[idx] = entry
        } else {
            let bare = normalizedTrigger.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let risk = Self.classifyRisk(trigger: normalizedTrigger, description: "")
            let known = Self.conceptAliases[bare]
            var aliases = known?.aliases ?? []
            if !aliases.contains(bare) { aliases.append(bare) }
            var phrases: [String] = []
            if let phrase = cleanedPhrase, !phrase.isEmpty, phrase.count <= 10 {
                phrases.append(phrase)
                if !aliases.contains(phrase) { aliases.append(phrase) }
            }
            let policy: ExecutionPolicy = (risk == .destructive)
                ? .fillOnly
                : (1 >= autoSubmitThreshold ? .autoSubmit : .confirmThenSubmit)
            profile.commands.append(ProfileCommandEntry(
                trigger: normalizedTrigger,
                title: bare,
                description: "",
                aliases: aliases,
                confirmedPhrases: phrases,
                risk: risk,
                executionPolicy: policy,
                acceptsArguments: known?.acceptsArgs ?? false,
                source: "user_confirmed",
                confirmedCount: 1
            ))
        }

        profile.updatedAt = Self.isoTimestamp()
        memoryCache[contextKey] = profile
        lock.unlock()

        if persist {
            saveProfileToDisk(profile, contextKey: contextKey)
        }
        return profile
    }

    /// Loads a persisted profile directly from disk (returns nil if missing or malformed).
    func loadProfileFromDisk(contextKey: String) -> AppCapabilityProfile? {
        let url = profileFileURL(for: contextKey)
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(AppCapabilityProfile.self, from: data) else {
            return nil
        }
        return decoded
    }

    // MARK: - Local Skills Scanner & Hardened CLI --help Probe

    static func scanLocalSkillDirectories(_ directories: [String]) -> [SlashCommandObservation] {
        let fm = FileManager.default
        var found: [SlashCommandObservation] = []
        var seen = Set<String>()

        for rawDir in directories {
            let expanded = (rawDir as NSString).expandingTildeInPath
            guard let entries = try? fm.contentsOfDirectory(atPath: expanded) else { continue }
            for entry in entries.sorted() {
                if entry.hasPrefix(".") { continue }
                let fullPath = (expanded as NSString).appendingPathComponent(entry)
                let skillMD = (fullPath as NSString).appendingPathComponent("SKILL.md")
                if fm.fileExists(atPath: skillMD), let content = try? String(contentsOfFile: skillMD, encoding: .utf8) {
                    let meta = parseFrontmatter(content)
                    let name = (meta["name"] ?? entry).trimmingCharacters(in: .whitespacesAndNewlines)
                    let desc = (meta["description"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let trigger = "/\(name)"
                    if !name.isEmpty, seen.insert(trigger.lowercased()).inserted {
                        found.append(SlashCommandObservation(
                            command: trigger,
                            description: String(desc.prefix(120)),
                            source: "local_skills:\((expanded as NSString).lastPathComponent)",
                            confidence: 1.0
                        ))
                    }
                } else if entry.hasSuffix(".md"), let content = try? String(contentsOfFile: fullPath, encoding: .utf8) {
                    let name = String(entry.dropLast(3)).trimmingCharacters(in: .whitespacesAndNewlines)
                    let trigger = "/\(name)"
                    let firstLine = content
                        .split(separator: "\n")
                        .first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty && !$0.hasPrefix("---") })
                        .map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: "# \t")) } ?? ""
                    if !name.isEmpty, seen.insert(trigger.lowercased()).inserted {
                        found.append(SlashCommandObservation(
                            command: trigger,
                            description: String(firstLine.prefix(120)),
                            source: "local_commands",
                            confidence: 1.0
                        ))
                    }
                }
            }
        }
        return found
    }

    /// Hardened background CLI `--help` probe.
    /// Prevents SIGTTIN/SIGTTOU stops and pipe deadlocks via:
    /// 1. `standardInput = FileHandle.nullDevice`
    /// 2. Non-interactive env (`CI=1`, `TERM=dumb`, `NO_COLOR=1`, `FORCE_COLOR=0`)
    /// 3. Immediate parent write-end close + concurrent background stdout/stderr draining
    /// 4. Strict `timeoutSec` (default 3.0s) hard timeout with `SIGTERM` -> `SIGKILL` graceful fallback.
    static func parseCLIHelp(
        executable: String,
        arguments: [String] = ["--help"],
        maxSubcommands: Int = 24,
        timeoutSec: TimeInterval = 3.0
    ) -> [SlashCommandObservation] {
        guard FileManager.default.isExecutableFile(atPath: executable) else { return [] }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        proc.standardInput = FileHandle.nullDevice

        var env = ProcessInfo.processInfo.environment
        env["CI"] = "1"
        env["TERM"] = "dumb"
        env["NO_COLOR"] = "1"
        env["FORCE_COLOR"] = "0"
        proc.environment = env

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe

        final class DataBox: @unchecked Sendable {
            var data = Data()
        }
        let box = DataBox()
        let readGroup = DispatchGroup()
        let exitSem = DispatchSemaphore(value: 0)

        proc.terminationHandler = { _ in
            exitSem.signal()
        }

        do {
            try proc.run()
        } catch {
            return []
        }

        // Close parent's write handle immediately so child exit delivers clean EOF.
        try? pipe.fileHandleForWriting.close()

        readGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            box.data = pipe.fileHandleForReading.readDataToEndOfFile()
            readGroup.leave()
        }

        if exitSem.wait(timeout: .now() + max(0.1, timeoutSec)) == .timedOut {
            proc.terminate()
            if exitSem.wait(timeout: .now() + 0.35) == .timedOut {
                let pid = proc.processIdentifier
                if pid > 0 {
                    _ = kill(pid, SIGKILL)
                }
            }
            try? pipe.fileHandleForReading.close()
            return []
        }

        _ = readGroup.wait(timeout: .now() + 0.8)
        let text = String(decoding: box.data, as: UTF8.self)
        return parseCLIHelpText(text, maxSubcommands: maxSubcommands)
    }

    static func parseCLIHelpText(_ text: String, maxSubcommands: Int = 24) -> [SlashCommandObservation] {
        var inCommands = false
        var out: [SlashCommandObservation] = []
        var seen = Set<String>()
        let lineRe = try! NSRegularExpression(pattern: #"^\s{2,4}([a-z][a-z0-9_-]{1,24})\s{2,}(.+)$"#)

        for line in text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("Commands:") || trimmed == "SUBCOMMANDS:" {
                inCommands = true
                continue
            }
            if inCommands && !line.isEmpty && !line.hasPrefix(" ") && !line.hasPrefix("\t") {
                inCommands = false
            }
            guard inCommands else { continue }
            let ns = line as NSString
            if let m = lineRe.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
                let cmd = "/\(ns.substring(with: m.range(at: 1)).lowercased())"
                let desc = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces)
                if seen.insert(cmd).inserted {
                    out.append(SlashCommandObservation(
                        command: cmd,
                        description: desc,
                        source: "cli_help",
                        confidence: 0.75
                    ))
                    if out.count >= maxSubcommands { break }
                }
            }
        }
        return out
    }

    // MARK: - Private Merging & Persistence

    private func refreshSkillsInBackground(for contextKey: String, workspaceDir: String?) {
        let dirs = effectiveSkillDirectories(workspaceDir: workspaceDir)
        ioQueue.async { [weak self] in
            guard let self = self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            let sig = Self.computeDirectoryMtimeSignature(dirs)

            self.lock.lock()
            let sameSig = (sig == self.cachedSkillMtimeSignature && !self.cachedSkillItems.isEmpty)
            self.lastSkillCheckAt = now
            self.lock.unlock()

            guard !sameSig else { return }
            let scanned = Self.scanLocalSkillDirectories(dirs)

            self.lock.lock()
            self.cachedSkillItems = scanned
            self.cachedSkillMtimeSignature = sig
            if let existing = self.memoryCache[contextKey] {
                let merged = self.mergeObservationsIntoProfile(
                    existing,
                    observations: scanned,
                    sourceLabel: "local_skills_dir"
                )
                self.memoryCache[contextKey] = merged
                self.lock.unlock()
                self.saveProfileToDisk(merged, contextKey: contextKey)
            } else {
                self.lock.unlock()
            }
        }
    }

    private func effectiveSkillDirectories(workspaceDir: String?) -> [String] {
        var dirs = localSkillDirectories
        if let ws = workspaceDir, !ws.isEmpty {
            let projectCmds = (ws as NSString).appendingPathComponent(".claude/commands")
            if !dirs.contains(projectCmds) {
                dirs.append(projectCmds)
            }
        }
        return dirs
    }

    private static func seedObservations() -> [SlashCommandObservation] {
        genericSlashSeeds.map { seed in
            SlashCommandObservation(
                command: seed.trigger,
                description: seed.description,
                source: "generic_seed",
                confidence: 0.90
            )
        }
    }

    private func buildFreshProfile(
        contextKey: String,
        appBundleId: String,
        appName: String,
        subContext: String,
        surfaceType: SurfaceType,
        observations: [SlashCommandObservation],
        sourceLabels: [String]
    ) -> AppCapabilityProfile {
        let base = AppCapabilityProfile(
            schemaVersion: Self.currentSchemaVersion,
            profileId: contextKey,
            appBundleId: appBundleId,
            appName: appName,
            subContext: subContext,
            surfaceType: surfaceType,
            commandPrefix: "/",
            updatedAt: Self.isoTimestamp(),
            sources: sourceLabels,
            commands: []
        )
        return mergeObservationsIntoProfile(base, observations: observations, sourceLabel: nil)
    }

    private func mergeObservationsIntoProfile(
        _ profile: AppCapabilityProfile,
        observations: [SlashCommandObservation],
        sourceLabel: String?
    ) -> AppCapabilityProfile {
        var next = profile
        var byTrigger: [String: Int] = [:]
        for (i, entry) in next.commands.enumerated() {
            byTrigger[entry.trigger.lowercased()] = i
        }

        var didChange = false
        for obs in observations {
            let trig = obs.command.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard trig.hasPrefix("/"), trig.count >= 2 else { continue }
            let bare = String(trig.dropFirst())

            if let idx = byTrigger[trig] {
                var existing = next.commands[idx]
                // Upgrade description/source if newly observed via higher-fidelity OCR or previously empty.
                if (existing.description.isEmpty || obs.source.hasPrefix("vision_ocr")) && !obs.description.isEmpty && existing.description != obs.description {
                    existing.description = obs.description
                    didChange = true
                }
                if obs.source.hasPrefix("vision_ocr") && existing.source == "generic_seed" {
                    existing.source = obs.source
                    didChange = true
                }
                if existing.risk == .destructive {
                    existing.executionPolicy = .fillOnly
                } else if existing.confirmedCount >= autoSubmitThreshold {
                    existing.executionPolicy = .autoSubmit
                }
                next.commands[idx] = existing
            } else {
                let risk = Self.classifyRisk(trigger: trig, description: obs.description)
                let known = Self.conceptAliases[bare]
                var aliases = known?.aliases ?? []
                if !aliases.contains(bare) { aliases.append(bare) }
                let policy: ExecutionPolicy = (risk == .destructive) ? .fillOnly : .confirmThenSubmit
                let entry = ProfileCommandEntry(
                    trigger: trig,
                    title: bare,
                    description: obs.description,
                    aliases: aliases,
                    confirmedPhrases: [],
                    risk: risk,
                    executionPolicy: policy,
                    acceptsArguments: known?.acceptsArgs ?? false,
                    source: obs.source,
                    confirmedCount: 0
                )
                byTrigger[trig] = next.commands.count
                next.commands.append(entry)
                didChange = true
            }
        }

        if let label = sourceLabel, !observations.isEmpty, !next.sources.contains(label) {
            next.sources.append(label)
            didChange = true
        }
        if didChange {
            next.commands.sort { $0.trigger < $1.trigger }
            next.updatedAt = Self.isoTimestamp()
        }
        return next
    }

    private func saveProfileToDisk(_ profile: AppCapabilityProfile, contextKey: String) {
        let url = profileFileURL(for: contextKey)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(profile)
            try data.write(to: url, options: .atomic)
        } catch {
            SidecarLogger.shared.debug("LazyProfileStore failed to persist \(url.lastPathComponent): \(error.localizedDescription)")
        }
    }

    private static func computeDirectoryMtimeSignature(_ directories: [String]) -> String {
        let fm = FileManager.default
        var parts: [String] = []
        for raw in directories {
            let expanded = (raw as NSString).expandingTildeInPath
            if let attrs = try? fm.attributesOfItem(atPath: expanded),
               let mtime = attrs[.modificationDate] as? Date {
                parts.append("\(expanded):\(Int(mtime.timeIntervalSince1970))")
            }
        }
        return parts.joined(separator: "|")
    }

    private static func parseFrontmatter(_ markdown: String) -> [String: String] {
        var result: [String: String] = [:]
        let lines = markdown.components(separatedBy: .newlines)
        guard lines.first?.trimmingCharacters(in: .whitespaces) == "---" else { return result }
        for line in lines.dropFirst() {
            if line.trimmingCharacters(in: .whitespaces) == "---" { break }
            if let colon = line.firstIndex(of: ":") {
                let k = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
                var v = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                v = v.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                if !k.isEmpty { result[k] = v }
            }
        }
        return result
    }

    private static func sanitizeFileComponent(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-"))
        let mapped = raw.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" }
        let collapsed = String(mapped).trimmingCharacters(in: CharacterSet(charactersIn: ".-"))
        return collapsed.isEmpty ? "default" : String(collapsed.prefix(80))
    }

    private static func isoTimestamp() -> String {
        ISO8601DateFormatter().string(from: Date())
    }
}
