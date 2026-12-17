import Foundation

enum VLLM {

    // MARK: - Configuration probes

    /// True iff the user has entered any endpoint URL at all (loopback or not).
    /// `nonisolated` so nonisolated reachability gates (`SalehmanEngine.hasAnyCloud`)
    /// can read it without a Swift-6 isolation warning — it only reads a nonisolated
    /// `AppSettings` accessor.
    nonisolated static var isConfigured: Bool {
        !AppSettings.vllmEndpointCurrent.isEmpty
    }

    /// True iff the configured endpoint's host is a loopback name.
    static var isLocalLoopback: Bool {
        let raw = AppSettings.vllmEndpointCurrent
        guard !raw.isEmpty, let host = URL(string: raw)?.host?.lowercased() else { return false }
        return host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]"
    }

    // MARK: - Client builder

    /// Build a fresh `OpenAICompatibleClient` from current settings, or `nil`
    /// when no endpoint is set. Unauthenticated by default (the keyless local
    /// `vllm serve` path), but if the user saved an API key — which you SHOULD
    /// when hosting vLLM on a public cloud GPU (`vllm serve … --api-key …`) — it's
    /// sent as `Authorization: Bearer …` so the endpoint can be locked down.
    static func client() -> OpenAICompatibleClient? {
        let endpoint = AppSettings.vllmEndpointCurrent
        guard !endpoint.isEmpty else { return nil }
        let model = AppSettings.vllmModelCurrent
        let hasSavedKey = KeychainStore.read(.vllmAPIKey) != nil
        return OpenAICompatibleClient(
            displayName: "vLLM",
            baseURL: endpoint,
            defaultModel: model,
            allModels: [model],
            keychainAccount: hasSavedKey ? .vllmAPIKey : nil,
            consoleURL: "https://docs.vllm.ai/",
            requiresKey: hasSavedKey
        )
    }

    // MARK: - Brain surface (mirrors the cloud-client APIs `LocalLLM` calls)

    static func chat(prompt: String, system: String? = nil) async -> String? {
        await client()?.chat(prompt: prompt, system: system)
    }

    static func chatStream(prompt: String,
                           system: String? = nil,
                           onUpdate: @escaping (String) -> Void) async -> String? {
        await client()?.chatStream(prompt: prompt, system: system, onUpdate: onUpdate)
    }

    static func chatWithTools(_ message: String, systemPrompt: String? = nil) async -> String? {
        guard let c = client() else { return nil }
        return await LocalLLM.chatOpenAICompatWithTools(
            client: c, model: AppSettings.vllmModelCurrent,
            message: message, systemPrompt: systemPrompt)
    }

    /// Settings-page health check. `nil` on success, a human-readable reason on failure.
    static func testConnection() async -> String? {
        guard isConfigured else {
            return "No vLLM endpoint set. Enter a URL (e.g. http://localhost:8000/v1) and try again."
        }
        guard let c = client() else {
            return "Couldn't build a client from that endpoint URL — check the format."
        }
        return await c.testConnection()
    }
}
