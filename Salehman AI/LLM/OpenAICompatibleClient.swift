import Foundation

nonisolated struct OpenAICompatibleClient: Sendable {

    // MARK: - Configuration

    /// Identity label used in headers / logs / UI ("Groq", "Mistral", …).
    let displayName: String

    let baseURL: String

    let defaultModel: String

    /// All models the picker offers. Order matters — first is the "lightest"
    /// option, last is "heaviest".
    let allModels: [String]

    let keychainAccount: KeychainStore.Account?

    /// Where the user obtains a key — surfaced in the Settings UI's
    /// helper text ("Get one at console.groq.com / mistral.ai / …").
    let consoleURL: String

    var requiresKey: Bool = true

    var promptCacheKey: String? = nil

    // MARK: - Reachability

    nonisolated func hasKey() -> Bool {
        if !requiresKey { return true }
        guard let account = keychainAccount else { return false }
        return KeychainStore.has(account)
    }

    // MARK: - Chat (non-streaming)

    func chat(prompt: String, system: String? = nil, model: String? = nil) async -> String? {
        var bearer: String? = nil
        if requiresKey {
            guard let account = keychainAccount, let key = KeychainStore.read(account) else { return nil }
            bearer = key
        }
        guard let url = Self.chatCompletionsURL(baseURL) else { return nil }

        var body = Self.makeBody(model: model ?? defaultModel,
                                 prompt: prompt, system: system, stream: false)
        if let promptCacheKey { body["prompt_cache_key"] = promptCacheKey }
        guard let payload = try? JSONSerialization.data(withJSONObject: body) else { return nil }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let bearer { req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        req.httpBody = payload
        req.timeoutInterval = 120

        guard let (data, resp) = try? await PublicAccess.local.data(for: req) else { return nil }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status != 200 { return errorText(data: data, status: status) }
        guard let text = Self.extractContent(data) else { return nil }
        return text.isEmpty ? nil : text
    }

    // MARK: - Chat (streaming)

    func chatStream(prompt: String,
                    system: String? = nil,
                    model: String? = nil,
                    onUpdate: @escaping (String) -> Void) async -> String? {
        var bearer: String? = nil
        if requiresKey {
            guard let account = keychainAccount, let key = KeychainStore.read(account) else { return nil }
            bearer = key
        }
        guard let url = Self.chatCompletionsURL(baseURL) else { return nil }

        var body = Self.makeBody(model: model ?? defaultModel,
                                 prompt: prompt, system: system, stream: true)
        if let promptCacheKey { body["prompt_cache_key"] = promptCacheKey }
        guard let payload = try? JSONSerialization.data(withJSONObject: body) else { return nil }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if let bearer { req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        req.httpBody = payload
        req.timeoutInterval = 600

        guard let (bytes, resp) = try? await PublicAccess.local.bytes(for: req) else { return nil }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status != 200 {

            var raw = Data()
            do { for try await byte in bytes { raw.append(byte) } } catch {}
            return errorText(data: raw, status: status)
        }

        var accumulated = ""
        do {
            for try await rawLine in bytes.lines {

                guard rawLine.hasPrefix("data:") else { continue }
                let payload = rawLine
                    .dropFirst("data:".count)
                    .trimmingCharacters(in: .whitespaces)
                if payload == "[DONE]" { break }
                if let chunk = Self.decodeDelta(payload), !chunk.isEmpty {
                    accumulated += chunk
                    onUpdate(accumulated)
                }
            }
        } catch {

        }
        return accumulated.isEmpty ? nil : accumulated
    }

    // MARK: - Tool-calling (OpenAI function calling)

    struct ToolCall: Sendable {
        let id: String
        let name: String
        let arguments: [String: String]
    }

    func chatTurnWithTools(bodyData: Data, timeout: TimeInterval = 120) async -> (text: String, toolCalls: [ToolCall])? {
        var bearer: String? = nil
        if requiresKey {
            guard let account = keychainAccount, let key = KeychainStore.read(account) else { return nil }
            bearer = key
        }
        guard let url = Self.chatCompletionsURL(baseURL) else { return nil }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let bearer { req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
        req.httpBody = bodyData
        req.timeoutInterval = timeout

        guard let (data, resp) = try? await PublicAccess.local.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return Self.parseToolResponse(json)
    }

    static func parseToolResponse(_ json: [String: Any]) -> (text: String, toolCalls: [ToolCall])? {
        guard let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any] else { return nil }
        let text = (message["content"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var calls: [ToolCall] = []
        if let tcs = message["tool_calls"] as? [[String: Any]] {
            for (idx, tc) in tcs.enumerated() {
                guard let fn = tc["function"] as? [String: Any],
                      let name = fn["name"] as? String else { continue }

                let id = (tc["id"] as? String) ?? "call_\(idx)"
                var args: [String: String] = [:]
                if let dict = fn["arguments"] as? [String: Any] {
                    for (k, v) in dict { args[k] = "\(v)" }
                } else if let str = fn["arguments"] as? String,
                          let d = str.data(using: .utf8),
                          let parsed = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                    for (k, v) in parsed { args[k] = "\(v)" }
                }
                calls.append(ToolCall(id: id, name: name, arguments: args))
            }
        }
        return (text, calls)
    }

    // MARK: - Test connection

    func testConnection() async -> String? {
        if requiresKey {
            guard let account = keychainAccount, KeychainStore.read(account) != nil else {
                return "No \(displayName) API key saved. Paste one and tap Save."
            }
        }
        let reply = await chat(prompt: "ping", system: nil, model: defaultModel)
        guard Self.isErrorReply(reply, displayName: displayName) else { return nil }

        if let reply { return reply }
        return requiresKey
            ? "Couldn't reach \(displayName). Check the key + your network."
            : "Couldn't reach \(displayName) at \(baseURL). Is the server running?"
    }

    // MARK: - Error formatting

    func errorText(data: Data, status: Int) -> String {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let err = json["error"] as? [String: Any], let msg = err["message"] as? String {
                return "[\(displayName) error \(status): \(msg)]"
            }
            if let msg = json["error"] as? String {
                return "[\(displayName) error \(status): \(msg)]"
            }
        }
        return "[\(displayName) request failed (HTTP \(status)). Check the key + your network.]"
    }

    // MARK: - Internals (shared decode logic)

    static func chatCompletionsURL(_ base: String) -> URL? {
        var b = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while b.hasSuffix("/") { b.removeLast() }
        return URL(string: b + "/chat/completions")
    }

    static func isErrorReply(_ reply: String?, displayName: String) -> Bool {
        guard let reply else { return true }
        return reply.hasPrefix("[\(displayName) error ")
            || reply.hasPrefix("[\(displayName) request failed")
    }

    static func makeBody(model: String,
                                 prompt: String,
                                 system: String?,
                                 stream: Bool) -> [String: Any] {
        var messages: [[String: String]] = []
        if let system, !system.isEmpty {
            messages.append(["role": "system", "content": system])
        }
        messages.append(["role": "user", "content": prompt])
        return [
            "model":    model,
            "messages": messages,
            "stream":   stream,
        ]
    }

    static func extractContent(_ data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any],
              let content = message["content"] as? String else { return nil }
        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Returns the delta content **verbatim** — must NOT trim, or words get
    /// joined across streamed chunk boundaries. Internal for test access.
    static func decodeDelta(_ jsonString: String) -> String? {
        guard let data = jsonString.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let delta = first["delta"] as? [String: Any],
              let content = delta["content"] as? String else { return nil }
        return content
    }
}
