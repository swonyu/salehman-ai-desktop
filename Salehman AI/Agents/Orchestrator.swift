import Foundation

enum Orchestrator {

    static func runAndReturnResult(mission: String) async -> (output: String, successRating: Double) {
        let answer = await AgentPipeline.run(mission: mission)
        let rating = AgentPipeline.lastOutcome?.successRating ?? (LocalLLM.isAvailable ? 1.0 : 0.0)
        return (output: answer, successRating: rating)
    }

    /// Clears the conversation memory (call when starting a new chat).
    static func reset() async {
        await LocalLLM.resetChat()
        await ConversationStore.shared.reset()
        await MainActor.run { MissionProgress.shared.clear() }
    }
}
