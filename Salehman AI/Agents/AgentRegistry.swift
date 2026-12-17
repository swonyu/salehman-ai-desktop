import Foundation

struct AgentInput: Sendable {
    let mission: String
    let history: String
    let context: String
    let brain: LocalLLM.Brain
    let onStream: @Sendable (String) -> Void
}

struct AgentRegistry {

    typealias AgentHandler = @Sendable (_ input: AgentInput) async -> String

    nonisolated(unsafe) private static var handlers: [String: AgentHandler] = [:]

    nonisolated static func register(name: String, handler: @escaping AgentHandler) {
        guard handlers[name] == nil else { return }
        handlers[name] = handler
    }

    nonisolated static func handler(for name: String) -> AgentHandler? { handlers[name] }

    nonisolated static func registerDefaultsOnce() { _ = registerToken }

    private nonisolated static let registerToken: Void = {
        for spec in AgentDefinitions.pipeline {
            register(name: spec.name) { input in

                let dieted = AgentPipeline.isSerialLocalBrain(input.brain)
                let history = dieted
                    ? AgentPipeline.recentTail(input.history, maxChars: AgentPipeline.localHistoryBudget)
                    : input.history
                let context = dieted
                    ? String(input.context.prefix(AgentPipeline.localContextBudget))
                    : input.context

                if spec.usesTools {

                    let h = history, c = context
                    let m: String
                    if h.isEmpty && c.isEmpty {
                        m = input.mission
                    } else {
                        var preamble = ""
                        if !h.isEmpty { preamble += "Prior conversation:\n\(h)\n\n" }
                        if !c.isEmpty { preamble += "Phase context:\n\(c)\n\n" }
                        m = preamble + "Request: \(input.mission)"
                    }
                    return await LocalLLM.chat(m)
                }
                if spec.isFinal {

                    let body = AgentPipeline.buildPrompt(spec: spec, mission: input.mission,
                                                         history: "", context: context)
                    return await LocalLLM.generateStreaming(body, maxTokens: 700,
                                                            cachePrefix: history) { partial in
                        input.onStream(partial)
                    }
                }
                let prompt = AgentPipeline.buildPrompt(spec: spec, mission: input.mission,
                                                       history: history, context: context)
                return await LocalLLM.generate(prompt, maxTokens: spec.full ? 700 : 110)
            }
        }
        return ()
    }()
}
