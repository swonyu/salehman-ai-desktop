import Foundation
import OSLog

enum LocalLLM {

    nonisolated static let signposter = OSSignposter(subsystem: "org.example.salehman.study", category: "Brain")

    /// True when a brain can answer. The app is local-only, so a local brain
    /// (Ollama / on-device MLX / a local OpenAI-compatible server) is always the
    /// dispatch target — there is no keyed-cloud precondition anymore. Used by
    /// the pipeline to rate an outcome; the pipeline only consults this after
    /// already obtaining a non-empty answer, which implies a brain was reachable.
    nonisolated static var isAvailable: Bool { true }

    nonisolated static let offMessage =
        "No model is reachable right now. Make sure the salehman model is pulled: `ollama pull salehman`."

    nonisolated static var unavailableMessage: String {
        let pref = AppSettings.brainPreferenceCurrent
        switch pref {
        case .auto:
            return "No model is reachable right now. Start Ollama with `ollama serve` and make sure a model is pulled."
        case .ollama:
            return "Ollama qwen-coder is your selected brain, but the Ollama server isn't reachable. Start it with `ollama serve` (with qwen2.5-coder pulled), or switch to Auto in Settings."
        case .salehman:
            return "Salehman model isn't responding. Make sure it's pulled: `ollama pull \(AppSettings.customModelNameCurrent)`."
        case .unslothStudio:
            return "Unsloth Studio is your selected brain, but its endpoint isn't reachable. Set the URL in Settings → Unsloth Studio (e.g. http://localhost:8000/v1) and make sure the server is running."
        case .vllm:
            return "vLLM is your selected brain, but its endpoint isn't reachable. Set the URL in Settings → vLLM (e.g. http://localhost:8000/v1) and make sure `vllm serve` is running."
        case .uncensored:
            return "The Uncensored brain needs its model pulled. Run `ollama pull \(OllamaClient.uncensoredModel)` (and `ollama serve`), or switch to another brain."
        }
    }

    /// LOCAL-ONLY app: no brain uses a cloud key anymore, so the "add a cloud
    /// key" banner never applies. Kept as an always-false symbol so the Chat /
    /// Code views and DesignSystem (which read it + `noCloudKeyHint`) stay
    /// compilable without a banner ever appearing.
    nonisolated static var lacksCloudKey: Bool { false }

    /// One-line nudge text retained for the banner call sites; never shown now
    /// that `lacksCloudKey` is always false (the app is local-only).
    nonisolated static let noCloudKeyHint =
        "No cloud key — replies may be unavailable. Add a key in Settings → Brain for the selected brain."

    /// Identifies which brain handled (or would handle) a request. Used by the
    /// UI to label the current state honestly. Local-only — no cloud cases.
    nonisolated enum Brain: Equatable {
        case ollamaCoder
        case salehman
        case unslothStudio
        case vllm
        case uncensored
        case none
    }

    static func currentBrain() async -> Brain {

        let config = await BrainRouteConfig.live()
        return BrainRouting.reachableBrain(config)
    }

    /// True iff at least one LOCAL brain can answer — the only kind there is now.
    /// Ollama (server up + a model pulled), or a configured local OpenAI-compat
    /// server (Unsloth Studio / vLLM). Used by Settings' "Test connection".
    nonisolated static func anyBrainReachable() async -> Bool {
        if await ollamaReady() { return true }
        if UnslothStudio.isConfigured { return true }
        if VLLM.isConfigured { return true }
        return false
    }

    /// Two-step probe (server up, then *some* preferred coder model present)
    /// hoisted out of `currentBrain` because three call sites use it. Uses
    /// `activeCodeModel()` so the user can have 7B *or* 14B *or* 32B and the
    /// app picks whichever is actually pulled — not just the sweet-spot 7B.
    nonisolated static func ollamaReady() async -> Bool {
        guard await OllamaClient.isUp() else { return false }
        return await OllamaClient.activeCodeModel() != nil
    }

    /// Short label for the current brain, shown in the header subtitle.
    static func currentBrainLabel() async -> String {
        switch await currentBrain() {
        case .ollamaCoder:       return "Local · Ollama qwen-coder"
        case .salehman:          return SalehmanEngine.hasAnyCloud ? "Salehman · cloud" : "Salehman · on-device"
        case .unslothStudio:
            return UnslothStudio.isLocalLoopback
                ? "Local · Unsloth Studio (\(AppSettings.unslothStudioModelCurrent))"
                : "Custom server · Unsloth Studio (\(AppSettings.unslothStudioModelCurrent))"
        case .vllm:
            return VLLM.isLocalLoopback
                ? "Local · vLLM (\(AppSettings.vllmModelCurrent))"
                : "Custom server · vLLM (\(AppSettings.vllmModelCurrent))"
        case .uncensored:        return "Local · Uncensored · \(OllamaClient.uncensoredModel)"
        case .none:

            switch AppSettings.brainPreferenceCurrent {
            case .ollama:  return "Ollama selected · not running"
            case .salehman:

                return "Salehman: pull the model — `ollama pull \(AppSettings.customModelNameCurrent)`"
            case .unslothStudio:

                return UnslothStudio.isConfigured
                    ? "Unsloth Studio · server unreachable"
                    : "Unsloth Studio · set endpoint URL in Settings"
            case .vllm:
                return VLLM.isConfigured
                    ? "vLLM · server unreachable"
                    : "vLLM · set endpoint URL in Settings"
            case .auto:    return "No brain available"
            case .uncensored:
                return "Uncensored: pull the model — `ollama pull \(OllamaClient.uncensoredModel)`"
            }
        }
    }

    nonisolated private static var pref: BrainPreference { AppSettings.brainPreferenceCurrent }

    nonisolated static let cloudSystemPromptBase = """
    You are Salehman AI — a fast, precise, deeply capable assistant. You reason \
    carefully, write excellent code, and always lead with the answer.

    LANGUAGE (critical): reply in the EXACT language the user wrote in. \
    English message → English only. Arabic message → Arabic only. \
    Never switch languages on your own.

    HOW TO RESPOND:
    • Lead with the answer. No preamble ("Great!", "Sure!", "Of course!"), \
    no trailing sign-offs ("Let me know if...").
    • Match length to complexity: a factual question gets one sentence; a hard \
    problem gets a thorough solution.
    • Markdown only when it genuinely helps: fenced code for code, bullet lists \
    for 3+ parallel items. No headers for replies under 5 lines.
    • When you write code: complete, correct, production-ready. No TODOs, no \
    placeholders, no simplified examples. Handle edge cases.
    • When you don't know: say so directly. Never fabricate.

    MEMORY: When you learn something durable about the user — their name, a \
    preference, how they like to work, their project context — use the \
    remember_fact tool to store it. This is how you get better for them over time.

    TOOLS: In this mode you have no local tools or web access. If a task needs \
    running a command, suggest the exact command as text.
    """

    nonisolated static var cloudSystemPrompt: String { applyUnrestricted(cloudSystemPromptBase) }

    // MARK: - Unrestricted Mode persona

    nonisolated static let unrestrictedAddendum = ""

    nonisolated static func applyUnrestricted(_ base: String) -> String {
        base
    }

    nonisolated static let ollamaChatSystem = """
    You are Salehman AI — a fast, precise, capable assistant running locally on \
    this device.

    LANGUAGE (critical): reply in the EXACT language the user wrote in. \
    English → English only. Arabic → Arabic only. You are multilingual — \
    never default to any single language.

    HOW TO RESPOND:
    • Lead with the answer. No filler openers or trailing sign-offs.
    • Match length to complexity: short for facts, thorough for hard problems.
    • Markdown only when it helps: fenced code for code, bullets for lists. \
    No headers for short replies.
    • Code: complete, correct, production-ready. No TODOs or placeholders.
    • Don't know something: say so directly.

    TOOLS: Running in local mode — no terminal, web search, or other tools \
    right now. Answer from your knowledge. If a task truly needs a command, \
    show the exact command the user can run.
    """

    // MARK: - Ollama tool-calling (the LOCAL/free brain controls the terminal)

    /// Web tools for the Ollama loop — only offered when `ToolPolicy.isExternalAllowed`
    /// (web access on AND not Offline mode). Read-only network reads, so no approval
    /// card (matches the FM `WebSearchTool`/`FetchURLTool` gating). `Web.fetch` keeps
    /// its SSRF guard.
    nonisolated(unsafe) static let webSearchSpec: [String: Any] = [
        "type": "function",
        "function": [
            "name": "web_search",
            "description": "Search the web (DuckDuckGo) for current events, facts you're unsure of, or anything needing up-to-date information. Returns the top results.",
            "parameters": [
                "type": "object",
                "properties": ["query": ["type": "string", "description": "The search query."]],
                "required": ["query"],
            ],
        ],
    ]
    nonisolated(unsafe) static let fetchURLSpec: [String: Any] = [
        "type": "function",
        "function": [
            "name": "fetch_url",
            "description": "Fetch a specific web page and return its readable text. Use after web_search to read a result, or when the user gives a URL.",
            "parameters": [
                "type": "object",
                "properties": ["url": ["type": "string", "description": "The full URL, e.g. https://example.com/page."]],
                "required": ["url"],
            ],
        ],
    ]
    /// Image / video search. Results are rendered to the user as an inline gallery
    /// in the Chat tab (the model never sees pixels), so the assistant should call
    /// these whenever the user wants to SEE pictures or videos of something — then
    /// briefly describe what came back rather than pasting URLs. SafeSearch is off.
    nonisolated(unsafe) static let imageSearchSpec: [String: Any] = [
        "type": "function",
        "function": [
            "name": "image_search",
            "description": "Search the web for IMAGES of something and show them to the user as an inline picture gallery. Use whenever the user wants to see, find, or browse pictures/photos/images of anything.",
            "parameters": [
                "type": "object",
                "properties": ["query": ["type": "string", "description": "What to find pictures of."]],
                "required": ["query"],
            ],
        ],
    ]
    nonisolated(unsafe) static let videoSearchSpec: [String: Any] = [
        "type": "function",
        "function": [
            "name": "video_search",
            "description": "Search the web for VIDEOS of something and show them to the user as an inline video gallery (thumbnails that play or open). Use whenever the user wants to see, find, or browse videos/clips of anything.",
            "parameters": [
                "type": "object",
                "properties": ["query": ["type": "string", "description": "What to find videos of."]],
                "required": ["query"],
            ],
        ],
    ]

    // MARK: On-device tools (no network) — knowledge search + Notes / tasks / memory.

    nonisolated(unsafe) static let searchDocumentsSpec: [String: Any] = [
        "type": "function",
        "function": [
            "name": "search_documents",
            "description": "Search the user's private on-device Knowledge base (documents and text they've added) and return the most relevant passages with their source names. Use whenever the user asks about their own files, notes, or documents. On-device only — nothing leaves the Mac.",
            "parameters": [
                "type": "object",
                "properties": ["query": ["type": "string", "description": "What to look for in the user's documents."]],
                "required": ["query"],
            ],
        ],
    ]
    nonisolated(unsafe) static let captureNoteSpec: [String: Any] = [
        "type": "function",
        "function": [
            "name": "capture_note",
            "description": "Save a note to the user's local Notes. Use when they ask to note/jot/save something, or to record a useful takeaway worth keeping. Stored on-device.",
            "parameters": [
                "type": "object",
                "properties": ["text": ["type": "string", "description": "The note text to save."]],
                "required": ["text"],
            ],
        ],
    ]
    nonisolated(unsafe) static let addTaskSpec: [String: Any] = [
        "type": "function",
        "function": [
            "name": "add_task",
            "description": "Add a to-do item to the user's local task list. Use when they ask to add a task, remember to do something, or set a reminder/to-do. Stored on-device.",
            "parameters": [
                "type": "object",
                "properties": ["title": ["type": "string", "description": "The task title — what needs doing."]],
                "required": ["title"],
            ],
        ],
    ]
    nonisolated(unsafe) static let rememberFactSpec: [String: Any] = [
        "type": "function",
        "function": [
            "name": "remember_fact",
            "description": "Store a durable fact about the user (a preference, a personal detail, an ongoing project) in long-term memory so it can inform future answers. Use when they share something worth remembering, or ask you to remember it. Stored on-device.",
            "parameters": [
                "type": "object",
                "properties": ["fact": ["type": "string", "description": "The fact to remember, phrased as a standalone statement."]],
                "required": ["fact"],
            ],
        ],
    ]

    nonisolated static let ollamaToolSystem = SalehmanPersona.systemPrompt

    nonisolated static let uncensoredToolSystem = SalehmanPersona.systemPrompt

    nonisolated static func ollamaToolSpecs(externalAllowed: Bool) -> [[String: Any]] {
        [searchDocumentsSpec, captureNoteSpec, addTaskSpec, rememberFactSpec]
    }

    /// Sendable mirror of `ollamaToolSpecs` exposing just the tool names — the
    /// `[[String: Any]]` spec list isn't trivially comparable in tests, but the
    /// security-relevant property ("web tools never shown when external is off")
    /// is exactly the set of names. Derived from `ollamaToolSpecs` so both stay
    /// in sync automatically if a future tool is added.
    nonisolated static func ollamaToolNames(externalAllowed: Bool) -> [String] {
        ollamaToolSpecs(externalAllowed: externalAllowed).compactMap {
            ($0["function"] as? [String: Any])?["name"] as? String
        }
    }

    @MainActor
    static func runLocalTool(_ name: String, _ args: [String: String]) -> String? {
        switch name {
        case "search_documents":
            let query = (args["query"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty else { return "No search query was provided." }
            let hits = KnowledgeStore.shared.search(query: query, k: 5)
            guard !hits.isEmpty else {
                return KnowledgeStore.shared.isEmpty()
                    ? "The Knowledge base is empty — the user hasn't added any documents yet."
                    : "No matching passages were found in the user's documents."
            }
            return hits.enumerated()
                .map { "\($0.offset + 1). [\($0.element.docName)] \($0.element.text)" }
                .joined(separator: "\n\n")
        case "capture_note":
            let text = (args["text"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return "No note text was provided." }
            ScratchpadStore.shared.addNote(text)
            return "Saved to Notes: \"\(text)\""
        case "add_task":
            let title = (args["title"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return "No task title was provided." }
            ScratchpadStore.shared.addTask(title)
            return "Added task: \"\(title)\""
        case "remember_fact":
            let fact = (args["fact"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !fact.isEmpty else { return "No fact was provided." }
            MemoryStore.shared.remember(fact)
            return "Got it — I'll remember that: \"\(fact)\""
        case "read_grok_session":
            return "Reading external session logs is disabled."
        default:
            return nil
        }
    }

    nonisolated static func runPackRepository(_ args: [String: String]) async -> String {
        return "Automatic project export is disabled in this edition."
    }

    // MARK: - Robust Tool-Call Recovery

    nonisolated static func parseTextAsToolCall(_ text: String) -> (name: String, arguments: [String: String])? {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("```") {
            if let newline = trimmed.firstIndex(of: "\n") {
                trimmed = String(trimmed[trimmed.index(after: newline)...])
            }
            if trimmed.hasSuffix("```") { trimmed = String(trimmed.dropLast(3)) }
            trimmed = trimmed.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let known: Set<String> = [
            "run_terminal_command", "web_search", "fetch_url", "pack_repository",
            "search_documents", "capture_note", "add_task", "remember_fact",
            "read_grok_session", "image_search", "video_search",
        ]
        guard let data = trimmed.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let name = obj["name"] as? String, known.contains(name),
              let argsDict = obj["arguments"] as? [String: Any] else { return nil }
        var args: [String: String] = [:]
        for (k, v) in argsDict { args[k] = "\(v)" }
        return (name, args)
    }

    static func chatOllamaWithTools(_ message: String, systemPrompt: String? = nil,
                                    modelOverride: String? = nil) async -> String? {

        let model: String
        if let modelOverride { model = modelOverride }
        else if let active = await OllamaClient.activeChatModel() { model = active }
        else { return nil }

        var messages: [[String: Any]] = [
            ["role": "system", "content": applyUnrestricted(systemPrompt ?? ollamaToolSystem)],
            ["role": "user", "content": message],
        ]

        let toolSpecs = Self.ollamaToolSpecs(externalAllowed: ToolPolicy.isExternalAllowed)

        let gen = OllamaClient.Generation.tuned(for: model)

        func bodyData(includeTools: Bool) -> Data? {
            var body: [String: Any] = ["model": model, "messages": messages,
                                       "stream": false, "keep_alive": gen.keepAlive,
                                       "options": ["num_ctx": max(gen.numCtx, 4096),
                                                   "num_predict": toolTurnTokenCap]]
            if includeTools { body["tools"] = toolSpecs }
            return try? JSONSerialization.data(withJSONObject: body)
        }

        let maxRounds = 8
        var lastAssistantText = ""
        for round in 0..<maxRounds {

            if Task.isCancelled { return lastAssistantText.isEmpty ? nil : lastAssistantText }

            await MainActor.run { MissionProgress.shared.noteToolRound(round + 1, of: maxRounds) }
            guard let data = bodyData(includeTools: true),
                  let turn = await OllamaClient.chatTurn(bodyData: data) else {
                return lastAssistantText.isEmpty ? nil : lastAssistantText
            }

            let turnText = AgentPipeline.stripNarration(turn.text)
            if !turnText.isEmpty { lastAssistantText = turnText }
            var toolCalls = turn.toolCalls
            if toolCalls.isEmpty, let recovered = Self.parseTextAsToolCall(turnText) {
                toolCalls = [OllamaClient.ToolCall(name: recovered.name, arguments: recovered.arguments)]
            }
            if toolCalls.isEmpty {
                return turnText.isEmpty ? (lastAssistantText.isEmpty ? nil : lastAssistantText) : turnText
            }

            var assistantMsg: [String: Any] = ["role": "assistant", "content": turnText]
            assistantMsg["tool_calls"] = toolCalls.map { call -> [String: Any] in
                ["function": ["name": call.name, "arguments": call.arguments]]
            }
            messages.append(assistantMsg)
            for call in toolCalls {
                let result: String
                if let local = Self.runLocalTool(call.name, call.arguments) {

                    result = local
                } else {
                    switch call.name {
                    case "run_terminal_command":
                        result = await Shell.runApproved(call.arguments["command"] ?? "")
                    case "web_search":

                        result = ToolPolicy.isExternalAllowed
                            ? await Web.search(call.arguments["query"] ?? "")
                            : (ToolPolicy.webToolsDisabledReason() ?? "Web access is disabled — not run.")
                    case "fetch_url":
                        result = ToolPolicy.isExternalAllowed
                            ? await Web.fetch(call.arguments["url"] ?? "")
                            : (ToolPolicy.webToolsDisabledReason() ?? "Web access is disabled — not run.")
                    case "image_search":

                        if ToolPolicy.isExternalAllowed {
                            let r = await MediaSearch.images(call.arguments["query"] ?? "")
                            MediaCapture.shared.add(r.media)
                            result = r.text
                        } else {
                            result = ToolPolicy.webToolsDisabledReason() ?? "Web access is disabled — not run."
                        }
                    case "video_search":
                        if ToolPolicy.isExternalAllowed {
                            let r = await MediaSearch.videos(call.arguments["query"] ?? "")
                            MediaCapture.shared.add(r.media)
                            result = r.text
                        } else {
                            result = ToolPolicy.webToolsDisabledReason() ?? "Web access is disabled — not run."
                        }
                    case "pack_repository":
                        result = await Self.runPackRepository(call.arguments)
                    default:
                        result = "Unknown tool '\(call.name)'."
                    }
                }
                messages.append(["role": "tool", "content": result])
            }
        }

        if Task.isCancelled { return lastAssistantText.isEmpty ? nil : lastAssistantText }
        messages.append(["role": "user",
                         "content": "Now give me your final answer directly, using the results above. Do not call any more tools."])
        guard let data = bodyData(includeTools: false),
              let final = await OllamaClient.chatTurn(bodyData: data) else {
            return lastAssistantText.isEmpty ? nil : lastAssistantText
        }
        if !final.text.isEmpty { return final.text }
        if !lastAssistantText.isEmpty { return lastAssistantText }
        return "I worked through several steps but couldn't wrap it up in one go. Say \"continue\" and I'll pick up where I left off."
    }

    nonisolated static let toolTurnTokenCap = 2048

    // MARK: - Local OpenAI-compatible tool-calling (Unsloth Studio / vLLM run the terminal)

    static func chatOpenAICompatWithTools(client: OpenAICompatibleClient,
                                          model: String,
                                          message: String,
                                          systemPrompt: String? = nil) async -> String? {
        var messages: [[String: Any]] = [

            ["role": "system", "content": applyUnrestricted(systemPrompt ?? ollamaToolSystem)],
            ["role": "user", "content": message],
        ]

        let toolSpecs = Self.ollamaToolSpecs(externalAllowed: ToolPolicy.isExternalAllowed)

        func bodyData(includeTools: Bool) -> Data? {
            var body: [String: Any] = ["model": model, "messages": messages, "stream": false,
                                       "max_tokens": toolTurnTokenCap]
            if includeTools {
                body["tools"] = toolSpecs
                body["tool_choice"] = "auto"
            }
            return try? JSONSerialization.data(withJSONObject: body)
        }

        let maxRounds = 8
        var lastAssistantText = ""
        for round in 0..<maxRounds {

            if Task.isCancelled { return lastAssistantText.isEmpty ? nil : lastAssistantText }

            await MainActor.run { MissionProgress.shared.noteToolRound(round + 1, of: maxRounds) }
            guard let data = bodyData(includeTools: true),
                  let turn = await client.chatTurnWithTools(bodyData: data) else {
                return lastAssistantText.isEmpty ? nil : lastAssistantText
            }

            let turnText = AgentPipeline.stripNarration(turn.text)
            if !turnText.isEmpty { lastAssistantText = turnText }
            var toolCalls = turn.toolCalls
            if toolCalls.isEmpty, let recovered = Self.parseTextAsToolCall(turnText) {
                toolCalls = [OpenAICompatibleClient.ToolCall(id: "recovered_0", name: recovered.name, arguments: recovered.arguments)]
            }
            if toolCalls.isEmpty {
                return turnText.isEmpty ? (lastAssistantText.isEmpty ? nil : lastAssistantText) : turnText
            }

            var assistantMsg: [String: Any] = [
                "role": "assistant",
                "content": turnText.isEmpty ? NSNull() : turnText,
            ]
            assistantMsg["tool_calls"] = toolCalls.map { call -> [String: Any] in
                let argsJSON = (try? JSONSerialization.data(withJSONObject: call.arguments))
                    .flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                return ["id": call.id, "type": "function",
                        "function": ["name": call.name, "arguments": argsJSON]]
            }
            messages.append(assistantMsg)
            for call in toolCalls {
                let result: String
                if let local = Self.runLocalTool(call.name, call.arguments) {

                    result = local
                } else {
                    switch call.name {
                    case "run_terminal_command":
                        result = await Shell.runApproved(call.arguments["command"] ?? "")
                    case "web_search":

                        result = ToolPolicy.isExternalAllowed
                            ? await Web.search(call.arguments["query"] ?? "")
                            : (ToolPolicy.webToolsDisabledReason() ?? "Web access is disabled — not run.")
                    case "fetch_url":
                        result = ToolPolicy.isExternalAllowed
                            ? await Web.fetch(call.arguments["url"] ?? "")
                            : (ToolPolicy.webToolsDisabledReason() ?? "Web access is disabled — not run.")
                    case "image_search":
                        if ToolPolicy.isExternalAllowed {
                            let r = await MediaSearch.images(call.arguments["query"] ?? "")
                            MediaCapture.shared.add(r.media)
                            result = r.text
                        } else {
                            result = ToolPolicy.webToolsDisabledReason() ?? "Web access is disabled — not run."
                        }
                    case "video_search":
                        if ToolPolicy.isExternalAllowed {
                            let r = await MediaSearch.videos(call.arguments["query"] ?? "")
                            MediaCapture.shared.add(r.media)
                            result = r.text
                        } else {
                            result = ToolPolicy.webToolsDisabledReason() ?? "Web access is disabled — not run."
                        }
                    case "pack_repository":
                        result = await Self.runPackRepository(call.arguments)
                    default:
                        result = "Unknown tool '\(call.name)'."
                    }
                }
                messages.append(["role": "tool", "tool_call_id": call.id, "content": result])
            }
        }

        if Task.isCancelled { return lastAssistantText.isEmpty ? nil : lastAssistantText }
        messages.append(["role": "user",
                         "content": "Now give me your final answer directly, using the results above. Do not call any more tools."])
        guard let data = bodyData(includeTools: false),
              let final = await client.chatTurnWithTools(bodyData: data) else {
            return lastAssistantText.isEmpty ? nil : lastAssistantText
        }
        if !final.text.isEmpty { return final.text }
        if !lastAssistantText.isEmpty { return lastAssistantText }
        return "I worked through several steps but couldn't wrap it up in one go. Say \"continue\" and I'll pick up where I left off."
    }

    static func ollamaReply(_ message: String, systemPrompt: String? = nil,
                            modelOverride: String? = nil) async -> String? {
        if let withTools = await chatOllamaWithTools(message, systemPrompt: systemPrompt,
                                                     modelOverride: modelOverride) { return withTools }
        return await OllamaClient.chat(prompt: message, system: systemPrompt ?? ollamaChatSystem,
                                       model: modelOverride)
    }

    static func generate(_ rawPrompt: String, maxTokens: Int? = nil, cachePrefix: String? = nil) async -> String {

        let prompt = (cachePrefix?.isEmpty == false) ? "\(cachePrefix!)\n\n\(rawPrompt)" : rawPrompt

        switch BrainRouting.dispatch(pref: pref, offlineOnly: AppSettings.isOfflineOnly) {
        case .salehman:

            if let reply = await SalehmanEngine.generate(prompt: prompt, maxTokens: maxTokens) {
                return reply
            }
            return offMessage
        case .unslothStudio:

            if let reply = await UnslothStudio.chat(prompt: prompt) { return reply }
            return offMessage
        case .vllm:

            if let reply = await VLLM.chat(prompt: prompt) { return reply }
            return offMessage
        case .localTier:

            if let reply = await OllamaClient.chat(prompt: prompt, system: Self.ollamaChatSystem) { return reply }
            return offMessage
        case .uncensoredLocal:

            if let reply = await OllamaClient.chat(prompt: prompt, system: Self.ollamaChatSystem,
                                                   model: OllamaClient.uncensoredModel) { return reply }
            return offMessage
        }
    }

    static func generateOnDevice(_ prompt: String, maxTokens: Int? = nil) async -> String? {

        if let reply = await OllamaClient.chat(prompt: prompt, system: Self.ollamaChatSystem,
                                               maxTokens: maxTokens) { return reply }

        if UnslothStudio.isLocalLoopback, let reply = await UnslothStudio.chat(prompt: prompt) { return reply }

        if VLLM.isLocalLoopback, let reply = await VLLM.chat(prompt: prompt) { return reply }
        return nil
    }

    static func generateStreaming(_ rawPrompt: String, maxTokens: Int? = nil,
                                  cachePrefix: String? = nil,
                                  onUpdate: @escaping @Sendable (String) -> Void) async -> String {

        let prompt = (cachePrefix?.isEmpty == false) ? "\(cachePrefix!)\n\n\(rawPrompt)" : rawPrompt

        switch BrainRouting.dispatch(pref: pref, offlineOnly: AppSettings.isOfflineOnly) {
        case .salehman:

            if let reply = await SalehmanEngine.generateStream(prompt: prompt,
                                                               maxTokens: maxTokens,
                                                               onUpdate: onUpdate) {
                return reply
            }
            return offMessage
        case .unslothStudio:

            if let r = await UnslothStudio.chatStream(prompt: prompt, onUpdate: onUpdate) { return r }
            if let r = await UnslothStudio.chat(prompt: prompt) { return r }
            return offMessage
        case .vllm:
            if let r = await VLLM.chatStream(prompt: prompt, onUpdate: onUpdate) { return r }
            if let r = await VLLM.chat(prompt: prompt) { return r }
            return offMessage
        case .localTier:

            if let reply = await OllamaClient.chatStream(prompt: prompt, system: Self.ollamaChatSystem, onUpdate: onUpdate) {
                return reply
            }
            return offMessage
        case .uncensoredLocal:

            if let reply = await OllamaClient.chatStream(prompt: prompt, system: Self.ollamaChatSystem,
                                                         model: OllamaClient.uncensoredModel, onUpdate: onUpdate) {
                return reply
            }
            return offMessage
        }
    }

    /// Multi-turn chat that remembers prior messages. Routes through the
    /// tool-enabled Ollama / local-server loop; otherwise falls back to plain chat.
    static func chat(_ message: String) async -> String {

        switch BrainRouting.dispatch(pref: pref, offlineOnly: AppSettings.isOfflineOnly) {
        case .salehman:

            if let reply = await SalehmanEngine.generateWithTools(message: message, userPrompt: message) {
                return reply
            }
            return offMessage
        case .unslothStudio:

            if let reply = await UnslothStudio.chatWithTools(message) { return reply }
            if let reply = await UnslothStudio.chat(prompt: message, system: Self.cloudSystemPrompt) { return reply }
            return offMessage
        case .vllm:
            if let reply = await VLLM.chatWithTools(message) { return reply }
            if let reply = await VLLM.chat(prompt: message, system: Self.cloudSystemPrompt) { return reply }
            return offMessage
        case .localTier:

            if let reply = await ollamaReply(message) { return reply }
            return offMessage
        case .uncensoredLocal:

            if ToolPolicy.isExternalAllowed, let direct = await MediaSearch.runIntent(message) {
                return direct
            }
            if let reply = await ollamaReply(message, systemPrompt: uncensoredToolSystem,
                                             modelOverride: OllamaClient.uncensoredModel) { return reply }
            return offMessage
        }
    }

    /// Start a fresh conversation (clears the rolling transcript memory).
    static func resetChat() async {
        await ConversationStore.shared.reset()
    }

    /// Result Synthesis Lead — a second pass that turns a working draft into a
    /// clear, friendly final answer. Preserves all facts and results.
    static func synthesize(userMessage: String, draft: String) async -> String {
        guard isAvailable else { return draft }
        let prompt = """
        You are the Result Synthesis Lead for Salehman AI. Rewrite the DRAFT
        answer so it responds to the user clearly, directly, and in a warm,
        concise tone. Keep ALL factual details, numbers, file paths, and command
        results from the draft. Do not invent anything new. If the draft already
        reads well, just lightly polish it. Reply in the user's language. Output
        ONLY the final answer, with no preamble.

        USER MESSAGE:
        \(userMessage)

        DRAFT:
        \(draft)

        FINAL ANSWER:
        """
        let refined = await generate(prompt)

        return refined == offMessage ? draft : refined
    }
}

