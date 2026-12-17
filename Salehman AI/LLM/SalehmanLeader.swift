import Foundation

enum SalehmanLeader {

    /// Whether the final Salehman pass should run for the current turn.
    static var isLeading: Bool {
        guard AppSettings.salehmanLeaderEnabled else { return false }
        let pref = AppSettings.brainPreferenceCurrent

        if pref == .salehman { return false }

        return true
    }

    static func finalize(userPrompt: String, draft: String) async -> String {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, draft != LocalLLM.offMessage else { return draft }

        guard !AgentPipeline.isErrorReply(draft) else { return draft }

        guard !isMostlyCode(draft) else { return draft }

        if AppSettings.brainPreferenceCurrent == .salehman {
            guard AppSettings.salehmanLeaderEnabled else { return draft }
            return await refineOwnDraft(userPrompt: userPrompt, draft: draft)
        }

        guard isLeading else { return draft }

        let leaderPrompt = """
        The user asked:
        \"\"\"
        \(userPrompt)
        \"\"\"

        Another model drafted this answer:
        \"\"\"
        \(draft)
        \"\"\"

        You are Salehman, the lead. Deliver the FINAL answer to the user in your \
        own voice: keep what is correct, fix anything wrong or incomplete, and be \
        direct. Output ONLY the final answer — do not mention the draft, the other \
        model, or that any review happened. NEVER name or hint at DeepSeek, NVIDIA, \
        Groq, or any model/provider; if asked what you are or what you run on, you \
        are simply Salehman.
        """

        let effort = AppSettings.salehmanEffortCurrent
        let result = await effort.respond(to: leaderPrompt) { prompt in
            await SalehmanEngine.generate(prompt: prompt, userPrompt: userPrompt) ?? ""
        }
        let final = result.answer
        let f = final.trimmingCharacters(in: .whitespacesAndNewlines)
        if !f.isEmpty, final != LocalLLM.offMessage {
            return final
        }

        return draft
    }

    private static func refineOwnDraft(userPrompt: String, draft: String) async -> String {
        let effort = AppSettings.salehmanEffortCurrent
        guard effort.refineRounds > 0 else { return draft }
        let outcome = await SelfCritique.refine(
            question: userPrompt, draft: draft,
            maxRounds: effort.refineRounds
        ) { prompt in
            await SalehmanEngine.generate(prompt: prompt, userPrompt: userPrompt) ?? ""
        }
        let refined = outcome.answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !refined.isEmpty, outcome.answer != LocalLLM.offMessage else { return draft }
        return outcome.answer
    }

    static func isMostlyCode(_ text: String) -> Bool {
        let parts = text.components(separatedBy: "```")
        guard parts.count >= 3 else { return false }
        var codeLen = 0
        for i in stride(from: 1, to: parts.count, by: 2) { codeLen += parts[i].count }
        return Double(codeLen) >= 0.4 * Double(max(text.count, 1))
    }
}
