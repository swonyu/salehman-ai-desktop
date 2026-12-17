import Foundation

// MARK: - Brain routing plan (pure seam)

/// Immutable snapshot of every signal a routing decision can depend on.
/// Tests construct it directly (pure, no keys, no network); production uses
/// `live()` which probes lazily per-preference, mirroring the old
/// `currentBrain` (e.g. no Ollama HTTP probe when an endpoint engine is pinned —
/// BrainStatus polls this every 10s).
nonisolated struct BrainRouteConfig: Sendable {
    var pref: BrainPreference
    var offlineOnly = false
    var ollamaReady = false
    var uncensoredReady = false
    var mlxReady = false
    var ollamaHasCustomModel = false
    var unslothConfigured = false
    var vllmConfigured = false

    /// Live snapshot. Async probes run only when the pinned preference's
    /// reachability rule actually consults them.
    static func live() async -> BrainRouteConfig {
        let pref = AppSettings.brainPreferenceCurrent
        var c = BrainRouteConfig(pref: pref, offlineOnly: AppSettings.isOfflineOnly)

        let probes = await Task.detached(priority: .userInitiated) {
            (unsloth: UnslothStudio.isConfigured,
             vllm: VLLM.isConfigured)
        }.value
        c.unslothConfigured = probes.unsloth
        c.vllmConfigured = probes.vllm
        switch pref {
        case .auto, .ollama:
            c.ollamaReady = await LocalLLM.ollamaReady()
        case .uncensored:
            c.uncensoredReady = await OllamaClient.hasModel(OllamaClient.uncensoredModel)
        case .salehman:

            c.mlxReady = await MLXSalehmanEngine.shared.isReady
            if !c.mlxReady {
                c.ollamaHasCustomModel = await OllamaClient.hasCustomModel()
            }
        default:
            break
        }
        return c
    }
}

nonisolated enum BrainRouting {

    // MARK: Dispatch (the single pinned target for generate / streaming / chat)

    enum Dispatch: Equatable, Sendable {
        case salehman
        case unslothStudio
        case vllm
        case localTier
        case uncensoredLocal
    }

    static func dispatch(pref: BrainPreference, offlineOnly: Bool) -> Dispatch {
        switch pref {
        case .auto, .ollama:
            return .localTier
        case .uncensored:

            return .uncensoredLocal
        case .salehman:
            return .salehman
        case .unslothStudio:
            return .unslothStudio
        case .vllm:
            return .vllm
        }
    }

    // MARK: Reachability (the pure currentBrain)

    /// True iff at least one local brain can answer.
    static func anyBrainReachable(_ c: BrainRouteConfig) -> Bool {
        c.ollamaReady
            || c.uncensoredReady
            || c.mlxReady
            || c.ollamaHasCustomModel
            || c.unslothConfigured
            || c.vllmConfigured
    }

    static func reachableBrain(_ c: BrainRouteConfig) -> LocalLLM.Brain {
        switch c.pref {
        case .ollama, .auto:
            return c.ollamaReady ? .ollamaCoder : .none
        case .uncensored:
            return c.uncensoredReady ? .uncensored : .none
        case .salehman:

            if c.mlxReady { return .salehman }
            if c.ollamaHasCustomModel { return .salehman }
            return .none
        case .unslothStudio:
            return c.unslothConfigured ? .unslothStudio : .none
        case .vllm:
            return c.vllmConfigured ? .vllm : .none
        }
    }
}
