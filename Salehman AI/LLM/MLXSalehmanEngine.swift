import Foundation

#if canImport(MLXLLM) && canImport(MLXLMCommon)
import MLX
import MLXLLM
import MLXLMCommon
#endif

@available(macOS 14.0, *)
actor MLXSalehmanEngine {

    // MARK: - Public state

    static let shared = MLXSalehmanEngine()

    enum State: Sendable, Equatable {
        case unavailable(reason: String)
        case downloading(progress: Double)
        case loading
        case ready
    }

    nonisolated static let defaultModelID = "mlx-community/Llama-3.2-1B-Instruct-4bit"

    /// True iff the engine can answer right now.
    var isReady: Bool {
        if case .ready = state { return true }
        return false
    }

    /// Current lifecycle state. Settings observes this to render the status row
    /// (unavailable / downloading-with-%/ loading / ready).
    private(set) var state: State

    // MARK: - Private state (only meaningful when the MLX package is linked)

    #if canImport(MLXLLM) && canImport(MLXLMCommon)
    private var modelContainer: ModelContainer?
    #endif

    init() {

        #if canImport(MLXLLM) && canImport(MLXLMCommon)
        self.state = .unavailable(reason: "Model not downloaded yet — tap Download Model in Settings.")
        #else
        self.state = .unavailable(reason: "MLX-Swift package not added to the Xcode project. See setup steps in MLXSalehmanEngine.swift's header comment.")
        #endif
    }

    // MARK: - Lifecycle

    func downloadAndLoad() async {
        #if canImport(MLXLLM) && canImport(MLXLMCommon)

        state = .downloading(progress: 0)

        let customPath = AppSettings.customMLXModelPathCurrent
        let config: ModelConfiguration
        if !customPath.isEmpty {
            let url = URL(fileURLWithPath: customPath, isDirectory: true)
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir),
                  isDir.boolValue else {
                state = .unavailable(reason: "Your custom MLX model folder doesn't exist: \(customPath). Pick a new folder in Settings, or clear the field to use the default model.")
                return
            }
            config = ModelConfiguration(directory: url)
        } else {
            config = ModelConfiguration(id: Self.defaultModelID)
        }

        do {

            let container = try await LLMModelFactory.shared.loadContainer(
                configuration: config
            ) { progress in
                Task { await self.setProgress(progress.fractionCompleted) }
            }
            state = .loading
            self.modelContainer = container
            state = .ready
        } catch {
            state = .unavailable(reason: "Couldn't load the model: \(error.localizedDescription)")
        }
        #else

        state = .unavailable(reason: "Add `mlx-swift-examples` package via Xcode → File → Add Package Dependencies, then try again.")
        #endif
    }

    /// Internal hop for the download progress callback to update state on the
    /// actor without crossing isolation manually.
    private func setProgress(_ fraction: Double) {
        if case .downloading = state {
            state = .downloading(progress: max(0, min(1, fraction)))
        }
    }

    func unload() {
        #if canImport(MLXLLM) && canImport(MLXLMCommon)
        modelContainer = nil
        state = .unavailable(reason: "Model unloaded. Tap Download Model to re-load.")
        #endif
    }

    // MARK: - Generation

    /// One-shot generation. Returns `nil` if the engine isn't ready or
    /// generation failed — callers fall through to the next backend in
    /// `LocalLLM`'s `.salehman` chain.
    func generate(prompt: String, maxTokens: Int = 512) async -> String? {
        #if canImport(MLXLLM) && canImport(MLXLMCommon)
        guard isReady, let container = modelContainer else { return nil }

        let userInput = UserInput(messages: [
            ["role": "system", "content": SalehmanPersona.activeSystemPrompt],
            ["role": "user", "content": prompt],
        ])

        return try? await container.perform { context -> String? in
            let lmInput = try await context.processor.prepare(input: userInput)
            let params = GenerateParameters(maxTokens: maxTokens, temperature: 0.7)

            var output = ""
            let stream = try MLXLMCommon.generate(input: lmInput, parameters: params, context: context)
            for await event in stream {
                if case .chunk(let text) = event { output += text }
            }
            return output.isEmpty ? nil : output
        }
        #else
        return nil
        #endif
    }

    /// Streaming generation — calls `onUpdate` with the *cumulative* text after
    /// each new chunk. Returns the final text, or `nil` on failure.
    func generateStream(prompt: String,
                        maxTokens: Int = 512,
                        onUpdate: @escaping @Sendable (String) -> Void) async -> String? {
        #if canImport(MLXLLM) && canImport(MLXLMCommon)
        guard isReady, let container = modelContainer else { return nil }

        let userInput = UserInput(messages: [
            ["role": "system", "content": SalehmanPersona.activeSystemPrompt],
            ["role": "user", "content": prompt],
        ])

        return try? await container.perform { context -> String? in
            let lmInput = try await context.processor.prepare(input: userInput)
            let params = GenerateParameters(maxTokens: maxTokens, temperature: 0.7)

            var cumulative = ""
            let stream = try MLXLMCommon.generate(input: lmInput, parameters: params, context: context)
            for await event in stream {
                if case .chunk(let text) = event {
                    cumulative += text
                    onUpdate(cumulative)
                }
            }
            return cumulative.isEmpty ? nil : cumulative
        }
        #else
        return nil
        #endif
    }
}

// MARK: - Synchronous availability probe for non-async callers

@available(macOS 14.0, *)
extension MLXSalehmanEngine {

    nonisolated static var isPackageLinked: Bool {
        #if canImport(MLXLLM) && canImport(MLXLMCommon)
        return true
        #else
        return false
        #endif
    }
}
