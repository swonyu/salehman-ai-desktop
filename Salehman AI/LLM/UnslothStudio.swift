import Foundation

enum UnslothStudio {

    // MARK: - Configuration probes

    /// True iff the user has entered any endpoint URL at all (loopback or not).
    /// Used by `BrainStatus` and the chat-brain gate. `nonisolated` so nonisolated
    /// reachability gates (`SalehmanEngine.hasAnyCloud`) can read it without a
    /// Swift-6 isolation warning — it only reads a nonisolated `AppSettings` accessor.
    nonisolated static var isConfigured: Bool {
        !AppSettings.unslothStudioEndpointCurrent.isEmpty
    }

    static var isLocalLoopback: Bool {
        let raw = AppSettings.unslothStudioEndpointCurrent
        guard !raw.isEmpty, let host = URL(string: raw)?.host?.lowercased() else { return false }

        return host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]"
    }

    // MARK: - Client builder

    /// Build a fresh `OpenAICompatibleClient` from current settings. Returns
    /// `nil` when no endpoint is set — every callable surface gates on
    /// `isConfigured` first, so callers can `if let`-unwrap safely.
    static func client() -> OpenAICompatibleClient? {
        let endpoint = AppSettings.unslothStudioEndpointCurrent
        guard !endpoint.isEmpty else { return nil }
        let model = AppSettings.unslothStudioModelCurrent

        let hasSavedKey = KeychainStore.read(.unslothStudioAPIKey) != nil
        return OpenAICompatibleClient(
            displayName: "Unsloth Studio",
            baseURL: endpoint,
            defaultModel: model,
            allModels: [model],
            keychainAccount: hasSavedKey ? .unslothStudioAPIKey : nil,
            consoleURL: "https://docs.unsloth.ai/",
            requiresKey: hasSavedKey
        )
    }

    // MARK: - Brain surface (mirrors the cloud-client APIs `LocalLLM` calls)

    static func chat(prompt: String, system: String? = nil) async -> String? {
        await client()?.chat(prompt: prompt, system: system)
    }

    /// Streaming chat. Same shape as the other `OpenAICompatibleClient`
    /// streaming entry points so `LocalLLM.generateStreaming` can use it.
    static func chatStream(prompt: String,
                           system: String? = nil,
                           onUpdate: @escaping (String) -> Void) async -> String? {
        await client()?.chatStream(prompt: prompt, system: system, onUpdate: onUpdate)
    }

    static func chatWithTools(_ message: String, systemPrompt: String? = nil) async -> String? {
        guard let c = client() else { return nil }
        return await LocalLLM.chatOpenAICompatWithTools(
            client: c, model: AppSettings.unslothStudioModelCurrent,
            message: message, systemPrompt: systemPrompt)
    }

    /// Settings-page health check. Returns `nil` on success, a human-readable
    /// reason on failure.
    static func testConnection() async -> String? {
        guard isConfigured else {
            return "No Unsloth Studio endpoint set. Enter a URL (e.g. http://localhost:8000/v1) and try again."
        }
        guard let c = client() else {
            return "Couldn't build a client from that endpoint URL — check the format."
        }
        return await c.testConnection()
    }
}
