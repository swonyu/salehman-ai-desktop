import Foundation

enum OllamaClient {

    nonisolated static let visionModel     = "qwen2.5vl"
    nonisolated static let codeModel       = "qwen2.5-coder:7b"
    nonisolated static let heavyCodeModel  = "qwen2.5-coder:32b"

    nonisolated static let uncensoredModel = "huihui_ai/llama3.2-abliterate:3b"

    nonisolated static let preferredCodeModels: [String] = [
        codeModel,
        "qwen2.5-coder:14b",
        heavyCodeModel,
    ]

    /// The Ollama server URL — user-configurable (Settings → Ollama server URL), so the
    /// native paths and the Code tab can run on a remote box's GPU (e.g. an always-on PC
    /// over Tailscale). Defaults to localhost; see `AppSettings.ollamaBaseURLCurrent`.
    nonisolated private static var base: String { AppSettings.ollamaBaseURLCurrent }

    private actor Reachability {
        static let shared = Reachability()
        private var upUntil: Date = .distantPast
        private var upValue: Bool = false
        private var modelsUntil: Date = .distantPast
        private var modelNames: Set<String> = []
        private let ttl: TimeInterval = 30

        func isUp() async -> Bool {
            if Date() < upUntil { return upValue }
            guard let url = URL(string: "\(base)/api/version") else {
                upValue = false; upUntil = Date().addingTimeInterval(ttl); return false
            }
            var req = URLRequest(url: url); req.timeoutInterval = 2
            let ok: Bool
            if let (_, resp) = try? await PublicAccess.local.data(for: req),
               (resp as? HTTPURLResponse)?.statusCode == 200 {
                ok = true
            } else { ok = false }
            upValue = ok; upUntil = Date().addingTimeInterval(ttl)
            return ok
        }

        func hasModel(_ name: String) async -> Bool {
            if Date() >= modelsUntil {
                guard let url = URL(string: "\(base)/api/tags"),
                      let (data, _) = try? await PublicAccess.local.data(from: url),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let models = json["models"] as? [[String: Any]] else {
                    modelNames = []; modelsUntil = Date().addingTimeInterval(ttl); return false
                }
                let names = models.compactMap { $0["model"] as? String }
                    + models.compactMap { $0["name"] as? String }
                modelNames = Set(names)
                modelsUntil = Date().addingTimeInterval(ttl)
            }
            return modelNames.contains { $0 == name || $0.hasPrefix(name + ":") || $0 == name + ":latest" }
        }

        func invalidate() {
            upUntil = .distantPast; modelsUntil = .distantPast
        }
    }

    /// Is the Ollama server reachable? (Cached for 30s.)
    static func isUp() async -> Bool { await Reachability.shared.isUp() }

    /// Is a given model available locally? (Cached for 30s.)
    static func hasModel(_ name: String) async -> Bool { await Reachability.shared.hasModel(name) }

    /// Start `ollama serve` in the background if the server isn't already up.
    /// Safe to call on every launch — exits immediately if Ollama is already
    /// running. The spawned process is detached (no pipes, no waitUntilExit)
    /// so it outlives the app and keeps the server warm between sessions.
    nonisolated static func ensureServing() async {
        return
    }

    nonisolated static let defaultNumCtx: Int = 2048

    /// Per-call generation knobs. Defaults are tuned for the 7B sweet-spot
    /// model on a laptop.
    struct Generation: Sendable {
        var keepAlive: String   = "30s"
        var numCtx: Int         = OllamaClient.defaultNumCtx
        var numPredict: Int?    = nil
        nonisolated static let `default`    = Generation()

        nonisolated static func tuned(for model: String) -> Generation {
            let custom = AppSettings.customModelNameCurrent
            let base = model.components(separatedBy: ":").first ?? model
            return (model == custom || base.lowercased().hasPrefix("salehman"))
                ? Generation(keepAlive: "5m", numCtx: 4096)
                : .default
        }
    }

    nonisolated private static func generate(model: String, prompt: String,
                                             system: String? = nil, images: [Data] = [],
                                             timeout: TimeInterval = 300,
                                             gen: Generation = .default) async -> String? {
        guard let url = URL(string: "\(base)/api/generate") else { return nil }

        var options: [String: Any] = ["num_ctx": gen.numCtx]
        if let cap = gen.numPredict { options["num_predict"] = cap }
        var body: [String: Any] = ["model": model, "prompt": prompt, "stream": false,
                                   "keep_alive": gen.keepAlive, "options": options]
        if let system { body["system"] = system }
        if !images.isEmpty { body["images"] = images.map { $0.base64EncodedString() } }
        guard let payload = try? JSONSerialization.data(withJSONObject: body) else { return nil }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = payload
        req.timeoutInterval = timeout

        guard let (data, resp) = try? await PublicAccess.local.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let text = json["response"] as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    // MARK: - Tool-calling (/api/chat)

    struct ToolCall: Sendable {
        let name: String
        let arguments: [String: String]
    }

    nonisolated static func chatTurn(bodyData: Data,
                                     timeout: TimeInterval = 300) async -> (text: String, toolCalls: [ToolCall])? {
        guard let url = URL(string: "\(base)/api/chat") else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = bodyData
        req.timeoutInterval = timeout

        guard let (data, resp) = try? await PublicAccess.local.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return parseChatResponse(json)
    }

    nonisolated static func parseChatResponse(_ json: [String: Any]) -> (text: String, toolCalls: [ToolCall])? {
        guard let msg = json["message"] as? [String: Any] else { return nil }
        let text = (msg["content"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var calls: [ToolCall] = []
        if let tcs = msg["tool_calls"] as? [[String: Any]] {
            for tc in tcs {
                guard let fn = tc["function"] as? [String: Any],
                      let name = fn["name"] as? String else { continue }
                var args: [String: String] = [:]
                if let dict = fn["arguments"] as? [String: Any] {
                    for (k, v) in dict { args[k] = "\(v)" }
                } else if let str = fn["arguments"] as? String,
                          let d = str.data(using: .utf8),
                          let parsed = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                    for (k, v) in parsed { args[k] = "\(v)" }
                }
                calls.append(ToolCall(name: name, arguments: args))
            }
        }
        return (text, calls)
    }

    // MARK: - Eviction

    nonisolated static func unloadAll() async {
        for name in [codeModel, heavyCodeModel, visionModel] {
            await unload(model: name)
        }
    }

    /// Evict a specific model. Falls through silently if Ollama isn't reachable.
    nonisolated static func unload(model: String) async {
        guard await isUp(), let url = URL(string: "\(base)/api/generate") else { return }
        let body: [String: Any] = ["model": model, "prompt": "", "keep_alive": 0, "stream": false]
        guard let payload = try? JSONSerialization.data(withJSONObject: body) else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = payload
        req.timeoutInterval = 5
        _ = try? await PublicAccess.local.data(for: req)
    }

    /// Ask the vision model about an image. Returns nil if unavailable.
    static func vision(imageData: Data, question: String) async -> String? {
        guard await isUp(), await hasModel(visionModel) else { return nil }
        let prompt = question.isEmpty
            ? "Describe this image in detail, including any visible text verbatim."
            : """
              Look at this image and answer the user's question accurately. \
              Include any relevant visible text verbatim.

              Question: \(question)
              """
        return await generate(model: visionModel, prompt: prompt, images: [imageData])
    }

    /// Returns the first `preferredCodeModels` entry that is actually pulled
    /// on disk, or `nil` if the user has none of them. Drives the chat /
    /// chatStream / code paths so the app keeps working when the user
    /// doesn't have the sweet-spot 7B variant but DOES have the 14B or 32B
    /// fallback. The probe is cheap — `hasModel` consults the 30s-cached
    /// model list from `Reachability`, so a typical lookup is in-memory.
    nonisolated static func activeCodeModel() async -> String? {
        for name in preferredCodeModels {
            if await hasModel(name) { return name }
        }
        return nil
    }

    nonisolated static func activeChatModel() async -> String? {
        if AppSettings.brainPreferenceCurrent == .salehman {
            let name = AppSettings.customModelNameCurrent
            if !name.isEmpty, await hasModel(name) { return name }
        }
        return await activeCodeModel()
    }

    nonisolated static func hasCustomModel() async -> Bool {
        let name = AppSettings.customModelNameCurrent
        guard !name.isEmpty else { return false }
        return await hasModel(name)
    }

    // MARK: - General chat fallback

    static func chat(prompt: String, system: String? = nil,
                     gen: Generation? = nil, maxTokens: Int? = nil,
                     model modelOverride: String? = nil) async -> String? {

        guard await isUp() else { return nil }
        let model: String
        if let modelOverride { model = modelOverride }
        else if let active = await activeChatModel() { model = active }
        else { return nil }
        var g = gen ?? .tuned(for: model)
        if let cap = maxTokens { g.numPredict = cap }
        return await generate(model: model, prompt: prompt, system: system, gen: g)
    }

    @MainActor static func warmupChatModel() {
        guard !didWarmup else { return }
        didWarmup = true
        Task.detached(priority: .utility) {
            guard await isUp(), let model = await activeChatModel() else { return }
            guard let url = URL(string: "\(base)/api/generate") else { return }
            let body: [String: Any] = ["model": model, "stream": false,
                                       "keep_alive": Generation.tuned(for: model).keepAlive]
            guard let payload = try? JSONSerialization.data(withJSONObject: body) else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = payload
            req.timeoutInterval = 120
            _ = try? await PublicAccess.local.data(for: req)
        }
    }
    @MainActor private static var didWarmup = false

    @MainActor static func warmUncensoredIfSelected() {
        guard AppSettings.brainPreferenceCurrent == .uncensored else { return }
        guard !didWarmUncensored else { return }
        didWarmUncensored = true
        Task.detached(priority: .utility) {
            var up = await isUp()
            var tries = 0
            while !up && tries < 10 {
                try? await Task.sleep(nanoseconds: 500_000_000)
                await Reachability.shared.invalidate()
                up = await isUp()
                tries += 1
            }
            guard up, await hasModel(uncensoredModel) else { return }
            guard let url = URL(string: "\(base)/api/generate") else { return }
            let body: [String: Any] = ["model": uncensoredModel, "stream": false,
                                       "keep_alive": "5m"]
            guard let payload = try? JSONSerialization.data(withJSONObject: body) else { return }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = payload
            req.timeoutInterval = 120
            _ = try? await PublicAccess.local.data(for: req)
        }
    }
    @MainActor private static var didWarmUncensored = false

    // MARK: - Last-generation stats (speed visibility for the local model)

    nonisolated(unsafe) private static var _lastStats: (model: String, tps: Double)?
    nonisolated private static let statsLock = NSLock()
    nonisolated static func recordStats(model: String, tokensPerSec: Double) {
        statsLock.lock(); _lastStats = (model, tokensPerSec); statsLock.unlock()
    }
    nonisolated static var lastStats: (model: String, tps: Double)? {
        statsLock.lock(); defer { statsLock.unlock() }; return _lastStats
    }

    static func chatStream(prompt: String, system: String? = nil,
                           model modelOverride: String? = nil,
                           onUpdate: @escaping (String) -> Void) async -> String? {
        guard await isUp() else { return nil }
        let model: String
        if let modelOverride { model = modelOverride }
        else if let active = await activeChatModel() { model = active }
        else { return nil }
        guard let url = URL(string: "\(base)/api/generate") else { return nil }

        let gen = Generation.tuned(for: model)
        var options: [String: Any] = ["num_ctx": gen.numCtx]
        if let cap = gen.numPredict { options["num_predict"] = cap }
        var body: [String: Any] = ["model": model, "prompt": prompt, "stream": true,
                                   "keep_alive": gen.keepAlive, "options": options]
        if let system { body["system"] = system }
        guard let payload = try? JSONSerialization.data(withJSONObject: body) else { return nil }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = payload
        req.timeoutInterval = 600

        guard let (bytes, resp) = try? await PublicAccess.local.bytes(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }

        var accumulated = ""
        do {
            for try await line in bytes.lines {

                if Task.isCancelled { break }
                guard let data = line.data(using: .utf8),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                if let chunk = json["response"] as? String, !chunk.isEmpty {
                    accumulated += chunk
                    onUpdate(accumulated)
                }
                if (json["done"] as? Bool) == true {

                    if let count = json["eval_count"] as? Int,
                       let ns = json["eval_duration"] as? Int, ns > 0 {
                        recordStats(model: model, tokensPerSec: Double(count) / (Double(ns) / 1e9))
                    }
                    break
                }
            }
        } catch {

            print("[OllamaClient] chatStream error: \(error)")
        }
        let trimmed = accumulated.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
