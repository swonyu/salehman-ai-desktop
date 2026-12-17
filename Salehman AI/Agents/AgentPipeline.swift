import Foundation
import SwiftUI
import Combine

nonisolated struct AgentSpec: Identifiable, Sendable {
    let id = UUID()
    let name: String
    let icon: String
    let role: String
    var usesTools: Bool = false
    var full: Bool = false
    var isFinal: Bool = false
    var phase: Int = 0
}

@MainActor
final class MissionProgress: ObservableObject {
    static let shared = MissionProgress()

    enum Status { case pending, running, done }
    struct Step: Identifiable {
        let id = UUID()
        let name: String
        let icon: String
        var status: Status
        var adapted: String? = nil
    }

    @Published var steps: [Step] = []
    @Published var running = false
    @Published var streamingAnswer = ""
    @Published var startedAt: Date?

    /// Monotonic timestamp of the last `streamingAnswer` publish, for throttling.
    private var lastStreamPushNs: UInt64 = 0

    private init() {}

    func begin(_ specs: [AgentSpec]) {
        steps = specs.map { Step(name: $0.name, icon: $0.icon, status: .pending) }
        streamingAnswer = ""
        running = true
        startedAt = Date()
    }

    /// Apply task-adapted titles (name → adapted title).
    func applyAdapted(_ map: [String: String]) {
        for i in steps.indices {
            if let t = map[steps[i].name], !t.isEmpty { steps[i].adapted = t }
        }
    }
    func setRunning(_ i: Int) { if steps.indices.contains(i) { steps[i].status = .running } }
    func setDone(_ i: Int)    { if steps.indices.contains(i) { steps[i].status = .done } }

    func noteToolRound(_ round: Int, of cap: Int) {
        guard let i = steps.firstIndex(where: { $0.status == .running }) else { return }
        let current = steps[i].adapted ?? steps[i].name
        let base = current.components(separatedBy: " · tool round").first ?? current
        steps[i].adapted = "\(base) · tool round \(round)/\(cap)"
    }

    func stream(_ text: String) {
        let now = DispatchTime.now().uptimeNanoseconds
        guard now &- lastStreamPushNs >= 60_000_000 else { return }
        lastStreamPushNs = now
        streamingAnswer = text
    }
    func finish() { running = false; streamingAnswer = ""; lastStreamPushNs = 0; startedAt = nil }
    func clear()  { steps = []; running = false; streamingAnswer = ""; startedAt = nil }
}

private nonisolated enum Thresholds {
    static let maxTurnLength = 4_000
    static let turnHistorySize = 8
    static let fullTokens = 700
    static let shortTokens = 110
    static let trivialLength = 40
    static let longMessageLength = 200
    static let wordCountThreshold = 30
    static let rawPromptTokens = 300
}

/// Streaming-render tuning shared by the chat views (Code tab + main chat), so both
/// gate live Markdown the same way. Public (module-internal) on purpose.
nonisolated enum StreamRender {

    static let liveMarkdownLimit = 1200
}

/// Keeps a short rolling transcript so non-chat agents have conversation context.
/// **Self-persisting** (JSON in Application Support) so conversation CONTEXT survives
/// an app restart: the displayed chat already persisted, but this in-memory store used
/// to start empty on every launch — so the AI "forgot" the conversation after a
/// relaunch even though the chat still showed the messages. New Chat clears it.
actor ConversationStore {
    static let shared = ConversationStore()

    /// Codable mirror of a turn (tuples aren't Codable).
    private struct Turn: Codable { var role: String; var text: String }
    private var turns: [Turn] = []

    init() {
        if let data = try? Data(contentsOf: Self.fileURL),
           let saved = try? JSONDecoder().decode([Turn].self, from: data) {
            turns = saved
        }
    }

    private nonisolated static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("SalehmanStudy", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("conversation.json")
    }

    private func save() {
        if let data = try? JSONEncoder().encode(turns) { try? data.write(to: Self.fileURL, options: .atomic) }
    }

    func add(role: String, text: String) {

        let capped = text.count > Thresholds.maxTurnLength
            ? String(text.prefix(Thresholds.maxTurnLength)) + "…" : text
        turns.append(Turn(role: role, text: capped))
        if turns.count > Thresholds.turnHistorySize {
            turns.removeFirst(turns.count - Thresholds.turnHistorySize)
        }
        save()
    }
    func transcript() -> String {
        turns.map { "\($0.role): \($0.text)" }.joined(separator: "\n")
    }
    func reset() { turns.removeAll(); save() }
}

enum AgentPipeline {
    static func run(mission: String) async -> String {

        let priorHistory = await ConversationStore.shared.transcript()

        if isTrivialMission(mission) {
            let prompt = withConversationContext(mission, history: priorHistory)

            var reply = await OllamaClient.chat(
                prompt: prompt, system: SalehmanPersona.activeSystemPrompt,
                gen: .init(keepAlive: "5m", numCtx: 2048, numPredict: 384)) ?? ""
            if reply.isEmpty {
                reply = await SalehmanEngine.generate(prompt: prompt, userPrompt: mission) ?? ""
            }
            reply = stripNarration(reply)
            if !isErrorReply(reply) {
                await ConversationStore.shared.add(role: "User", text: mission)
                await ConversationStore.shared.add(role: "Salehman AI", text: reply)
                return reply
            }
        }

        var draft = await runDraft(mission: mission, priorHistory: priorHistory)

        if isErrorReply(draft) {
            let rescuePrompt = withConversationContext(mission, history: priorHistory)
            if let rescue = await SalehmanEngine.generate(prompt: rescuePrompt, userPrompt: mission),
               !isErrorReply(rescue) {
                draft = rescue
            }
        }

        let finalAnswer = stripNarration(await SalehmanLeader.finalize(userPrompt: mission, draft: draft))

        if !isErrorReply(finalAnswer) {
            await ConversationStore.shared.add(role: "User", text: mission)
            await ConversationStore.shared.add(role: "Salehman AI", text: finalAnswer)
        }
        return finalAnswer
    }

    nonisolated static func stripNarration(_ text: String) -> String {
        var out = text

        let closedThink = #"(?si)<think(?:ing)?>\s*.*?\s*</think(?:ing)?>\s*"#
        while let r = out.range(of: closedThink, options: .regularExpression) {
            let before = String(out[..<r.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            let after  = String(out[r.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            out = [before, after].filter { !$0.isEmpty }.joined(separator: "\n")
        }

        if let r = out.range(of: #"(?i)<think(?:ing)?>"#, options: .regularExpression) {
            let before = String(out[..<r.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !before.isEmpty { out = before }
        }

        for marker in ["\nResponse:", "Response:\n", "\nResponse :"] {
            if let r = out.range(of: marker, options: .backwards) {
                let after = out[r.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)

                if after.count >= 2, !after.hasPrefix("Interpretation:"), !after.hasPrefix("You are Salehman") {
                    out = after
                    break
                }
            }
        }

        for marker in ["Thoughts on this response", "\nUser: ", "\nSalehman AI: "] {
            if let r = out.range(of: marker) {
                out = String(out[..<r.lowerBound])
            }
        }

        var lines = out.components(separatedBy: "\n")
        while let last = lines.last?.trimmingCharacters(in: .whitespaces),
              last.isEmpty || last == "---" || last == "***"
              || last.range(of: #"^\[\d+\]:\s*\S*$"#, options: .regularExpression) != nil {
            lines.removeLast()
            if lines.isEmpty { break }
        }
        let cleaned = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)

        return cleaned.count >= 2 ? cleaned : text
    }

    nonisolated static func isErrorReply(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty || t == LocalLLM.offMessage { return true }
        guard t.hasPrefix("[") else { return false }
        let lower = t.lowercased()

        return lower.contains("request failed (http")
            || lower.contains("couldn't complete")
            || (lower.contains(" error ") && t.contains(where: \.isNumber))
    }

    nonisolated static let localHistoryCharBudget = 9_000

    /// Drop OLDEST lines (the transcript is "Role: text" lines, oldest first) until
    /// `history` fits `budget`. Pure + nonisolated → unit-testable.
    nonisolated static func trimmedForLocalWindow(_ history: String, budget: Int) -> String {
        guard history.count > budget else { return history }
        var lines = history.components(separatedBy: "\n")
        var trimmed = history
        while trimmed.count > budget, lines.count > 2 {
            lines.removeFirst()
            trimmed = lines.joined(separator: "\n")
        }
        return "(earlier context trimmed)\n" + trimmed
    }

    nonisolated static func withConversationContext(_ mission: String, history: String) -> String {
        var h = history.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !h.isEmpty else { return mission }

        if !SalehmanEngine.hasAnyCloud {
            h = trimmedForLocalWindow(h, budget: localHistoryCharBudget)
        }
        return """
        Conversation so far (most recent last) — use it to interpret the new message \
        (e.g. a short "yes" / "no" / "continue" refers to what was just discussed):
        \(h)

        New message from the user:
        \(mission)
        """
    }

    nonisolated static func looksIncomplete(_ reply: String) -> Bool {
        let t = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !isErrorReply(t) else { return false }
        let lower = t.lowercased()
        if lower.contains("reached the tool-call limit") || lower.contains("say \"continue\"") {
            return true
        }

        if (t.components(separatedBy: "```").count - 1) % 2 == 1 { return true }

        let tail = String(lower.suffix(140))
        let offers = ["shall i continue", "should i continue", "want me to continue",
                      "like me to continue", "continue?", "to be continued", "(continued)"]
        return offers.contains { tail.contains($0) }
    }

    private static func runDraft(mission: String, priorHistory: String) async -> String {

        let brain = await LocalLLM.currentBrain()
        if brain == .none { return LocalLLM.offMessage }

        let mode = await MainActor.run { AppSettings.shared.responseMode }
        let all = AgentDefinitions.pipeline
        let oneAgent = all.filter { $0.usesTools }
        let twoAgents = all.filter { $0.usesTools || $0.isFinal }

        let specs: [AgentSpec]
        switch (complexity(of: mission), mode) {
        case (.simple, _):           specs = oneAgent
        case (.moderate, .fast):     specs = oneAgent
        case (.moderate, _):         specs = twoAgents
        case (.hard, .fast):         specs = oneAgent
        case (.hard, .balanced):     specs = twoAgents
        case (.hard, .full):         specs = all
        }
        await MainActor.run { MissionProgress.shared.begin(specs) }

        let isSerialLocal = Self.isSerialLocalBrain(brain)
        if specs.count > 1 && !isSerialLocal {
            Task.detached(priority: .utility) {
                let map = await adaptTitles(mission: mission, names: specs.map { $0.name })
                if !map.isEmpty { await MainActor.run { MissionProgress.shared.applyAdapted(map) } }
            }
        }

        let baseTranscript = await ConversationStore.shared.transcript()

        let _store = MemoryStore.shared
        let memories = await Task.detached { _store.recall(mission) }.value
        let history = memories.isEmpty
            ? baseTranscript
            : "Known about the user (from long-term memory):\n" + memories.map { "• \(String($0.prefix(280)))" }.joined(separator: "\n") + "\n\n" + baseTranscript

        let plan = MissionPlan(mission: mission,
                               successCriteria: ["Directly answers the user", "Factually correct", "Clear and complete"],
                               keyRisks: ["Hallucination", "Stale info without web access", "Over-coding a non-code request"])
        var memory = MissionMemory(missionPlan: plan)
        AgentRegistry.registerDefaultsOnce()

        var reasoning = ""
        var finalAnswer = ""

        let phases = Dictionary(grouping: specs.indices, by: { specs[$0].phase })
            .sorted { $0.key < $1.key }

        for (_, indices) in phases {

            let phaseContext = memory.buildContext(for: "")

            let baseCap = await MemoryManager.shared.concurrencyLimit()
            let cap = Self.effectiveCap(brain: brain, baseCap: baseCap)
            let batches = stride(from: 0, to: indices.count, by: cap).map { start -> [Int] in
                Array(indices[start..<min(start + cap, indices.count)])
            }

            var phaseResults: [(Int, String)] = []
            for batch in batches {
            let results = await withTaskGroup(of: (Int, String).self) { group in
                for i in batch {
                    let spec = specs[i]

                    let stream: @Sendable (String) -> Void
                    if spec.isFinal {
                        stream = { (partial: String) in

                            let visible = Self.stripNarration(partial)
                            Task { @MainActor in
                                MissionProgress.shared.stream(visible)
                            }
                        }
                    } else {
                        stream = { _ in }
                    }
                    let input = AgentInput(
                        mission: mission, history: history, context: phaseContext,
                        brain: brain, onStream: stream)
                    group.addTask {
                        await MainActor.run { MissionProgress.shared.setRunning(i) }

                        let output: String
                        if let handler = AgentRegistry.handler(for: spec.name) {
                            output = await handler(input)
                        } else {
                            let prompt = buildPrompt(spec: spec, mission: mission, history: history, context: phaseContext)
                            let adapter = BrainAdapterFactory.adapter(for: brain)
                            output = (try? await adapter.complete(messages: [LLMMessage(role: .user, content: prompt)]))
                                ?? LocalLLM.offMessage
                        }
                        await MainActor.run { MissionProgress.shared.setDone(i) }
                        return (i, output)
                    }
                }
                var collected: [(Int, String)] = []
                for await r in group { collected.append(r) }
                return collected
            }
                phaseResults.append(contentsOf: results)
            }
            let results = phaseResults

            for (i, rawOutput) in results.sorted(by: { $0.0 < $1.0 }) {
                let spec = specs[i]
                let output = Self.stripNarration(rawOutput)
                memory.recordAgentOutput(name: spec.name, output: output)
                if spec.usesTools {
                    reasoning = output
                    memory.recordToolResult(tool: "reasoning_strategist", summary: String(output.prefix(800)))
                }
                if spec.isFinal { finalAnswer = output }
            }
        }

        await MainActor.run { MissionProgress.shared.finish() }

        if finalAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            finalAnswer = reasoning.isEmpty ? (memory.agentOutputs.last?.output ?? "…") : reasoning
        }

        let rating: Double = (LocalLLM.isAvailable && !finalAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) ? 1.0 : 0.0
        memory.recordOutcome(Outcome(successRating: rating))
        lastOutcome = memory.outcome

        return finalAnswer
    }

    private nonisolated(unsafe) static var _lastOutcome: Outcome?
    private nonisolated static let lastOutcomeLock = NSLock()
    nonisolated static var lastOutcome: Outcome? {
        get { lastOutcomeLock.lock(); defer { lastOutcomeLock.unlock() }; return _lastOutcome }
        set { lastOutcomeLock.lock(); defer { lastOutcomeLock.unlock() }; _lastOutcome = newValue }
    }

    nonisolated static func isSerialLocalBrain(_ brain: LocalLLM.Brain) -> Bool {
        brain == .ollamaCoder || brain == .salehman || brain == .unslothStudio
            || brain == .vllm || brain == .uncensored
    }

    nonisolated static func effectiveCap(brain: LocalLLM.Brain, baseCap: Int) -> Int {
        isSerialLocalBrain(brain) ? 1 : max(1, baseCap)
    }

    // MARK: - Local context diet (num_ctx 4096)

    nonisolated static let localHistoryBudget = 6_000

    nonisolated static let localContextBudget = 1_500

    /// Most-recent suffix of a transcript within `maxChars`, cut at a line
    /// boundary (turns are "Role: text" lines) so no turn is sliced mid-thought.
    /// A single over-budget line falls back to a raw char cut — never empty.
    nonisolated static func recentTail(_ text: String, maxChars: Int) -> String {
        guard text.count > maxChars else { return text }
        let tail = String(text.suffix(maxChars))
        guard let nl = tail.firstIndex(of: "\n") else { return tail }
        let cut = String(tail[tail.index(after: nl)...])
        return cut.isEmpty ? tail : cut
    }

    nonisolated static func isTrivialMission(_ mission: String) -> Bool {
        let trimmed = mission.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains("\n"), trimmed.count <= Thresholds.trivialLength else { return false }
        if trimmed.contains("?") { return false }

        let normalized = trimmed.lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: ".!,…"))

        let greetings: Set<String> = [
            "hi", "hello", "hey", "yo", "sup", "hiya", "gm", "good morning",
            "good evening", "good afternoon", "good night", "salam", "salaam",
            "hola", "thanks", "thank you", "thx", "ty", "ok", "okay", "k",
            "cool", "nice", "great", "good", "got it", "gotcha", "perfect",
            "awesome", "test", "ping", "hello there", "how are you",
            "how's it going", "whats up", "what's up", "wassup",

            "see you later", "see you soon", "see you tomorrow", "catch you later",
            "talk to you later", "take care now", "have a good day", "have a nice day",
            "good luck", "take it easy", "later gator", "bye for now",
        ]
        if greetings.contains(normalized) { return true }

        let words = normalized.split(separator: " ")
        guard words.count <= 2 else { return false }
        if normalized.contains(where: { $0.isNumber }) { return false }
        if normalized.contains(where: { "{}()[]<>/\\=;`".contains($0) }) { return false }
        return true
    }

    /// Task-complexity tiers that decide how many agents run. `nonisolated` so
    /// its (implicit) `Equatable` conformance is usable from nonisolated contexts
    /// — e.g. `#expect(complexity == .hard)` in the test target, which would be a
    /// hard error under the Swift 6 language mode otherwise.
    nonisolated enum MissionComplexity { case simple, moderate, hard }

    nonisolated static func complexity(of mission: String) -> MissionComplexity {

        let raw = mission.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmed: String = {
            guard let r = raw.range(of: "Task:", options: .backwards) else { return raw }
            let t = raw[r.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)

            let ask = t.range(of: "\n\nAttached file").map { String(t[..<$0.lowerBound]) } ?? t
            return ask.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? raw : ask.trimmingCharacters(in: .whitespacesAndNewlines)
        }()
        guard !trimmed.isEmpty else { return .simple }
        let lower = trimmed.lowercased()
        let wordCount = trimmed.split { $0 == " " || $0 == "\n" }.count

        let hardPhrases = [
            "build", "implement", "refactor", "debug", "analyze", "analyse",
            "architect", "optimize", "optimise", "design", "integrate", "migrate",
            "rewrite", "audit", "compare", "evaluate", "step by step",
            "write a", "write me", "write the", "create a", "generate a",
            "fix the", "make me a", "walk me through", "explain how", "review the",
        ]
        let hasHardPhrase   = hardPhrases.contains { lower.contains($0) }
        let multiLine       = trimmed.contains("\n")
        let looksLikeCode   = trimmed.contains("```") || trimmed.contains("{") || trimmed.contains(";")
        let long            = trimmed.count > Thresholds.longMessageLength || wordCount > Thresholds.wordCountThreshold
        let multiSentence   = trimmed.filter { ".!?".contains($0) }.count >= 2
        if hasHardPhrase || multiLine || looksLikeCode || long || multiSentence {
            return .hard
        }

        if isTrivialMission(trimmed) { return .simple }
        if wordCount <= 6 { return .simple }

        return .moderate
    }

    private static func adaptTitles(mission: String, names: [String]) async -> [String: String] {
        let list = names.joined(separator: "\n")
        let prompt = """
        A user sent this request: "\(mission)"

        For each team role below, give a SHORT (2–4 word) specialist title tailored
        to THIS request. Keep one line per role in the exact format:
        OriginalName => Adapted Title

        Roles:
        \(list)
        """
        let raw = await LocalLLM.generate(prompt, maxTokens: Thresholds.rawPromptTokens)
        var map: [String: String] = [:]
        for line in raw.components(separatedBy: "\n") {
            guard let r = line.range(of: "=>") else { continue }
            let original = String(line[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
            var title = String(line[r.upperBound...]).trimmingCharacters(in: .whitespaces)
            title = title.replacingOccurrences(of: "\"", with: "")

            if let match = names.first(where: { $0.caseInsensitiveCompare(original) == .orderedSame }) {
                map[match] = title
            }
        }
        return map
    }

    nonisolated static func buildPrompt(spec: AgentSpec, mission: String, history: String, context: String) -> String {
        var ctx = ""
        if !history.isEmpty { ctx += "Recent conversation:\n\(history)\n\n" }
        if !context.isEmpty { ctx += context + "\n\n" }

        let lengthRule = spec.full
            ? "Write a complete, well-structured response."
            : "Be concise: at most 1–3 short sentences focused only on your specialty. If your specialty does not apply to this request, say so in a few words."

        return """
        You are the "\(spec.name)" agent on Salehman AI's multi-agent team.
        Your job: \(spec.role)

        ADAPT to THIS request: apply your specialty to whatever the user actually
        asked about — it may not be about software. If your specialty doesn't
        directly fit, contribute the most useful related insight you can.

        DO NOT write code unless the user EXPLICITLY asked for code. For factual
        or system questions, rely on the real answer/results already gathered —
        never substitute code for an actual answer. If (and only if) the user
        explicitly asked for code, be rigorous: correct, idiomatic, complete,
        modern Swift/SwiftUI where relevant, with edge cases handled and no TODOs.

        LANGUAGE: reply in the SAME language as the user's request below — never switch on your own, and never default to Arabic unless the user actually wrote in Arabic.

        \(lengthRule)

        User request: \(mission)

        \(ctx)Respond now as the \(spec.name). Do not mention other agents by name in a user-facing way unless you are summarizing.
        """
    }
}
