import Foundation

enum SelfCritique {

    /// Outcome of a refine pass.
    struct Outcome: Sendable {
        let answer: String
        let rounds: Int
        let critiques: [String]
        let converged: Bool

        nonisolated init(answer: String, rounds: Int, critiques: [String], converged: Bool) {
            self.answer = answer
            self.rounds = rounds
            self.critiques = critiques
            self.converged = converged
        }
    }

    /// Sentinel the critic emits when the draft needs no changes.
    nonisolated static let approvedToken = "NO_ISSUES"

    nonisolated static func refine(
        question: String,
        draft: String,
        maxRounds: Int = 2,
        generate: @Sendable (String) async -> String
    ) async -> Outcome {
        var current = draft
        var critiques: [String] = []

        let rounds = max(0, maxRounds)
        if rounds == 0 || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return Outcome(answer: current, rounds: 0, critiques: critiques, converged: false)
        }

        for round in 1...rounds {
            let critique = await generate(critiquePrompt(question: question, answer: current))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            critiques.append(critique)

            if isApproved(critique) {
                return Outcome(answer: current, rounds: round, critiques: critiques, converged: true)
            }

            let rewritten = await generate(rewritePrompt(question: question, answer: current, critique: critique))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !rewritten.isEmpty {
                current = rewritten
            }
        }

        return Outcome(answer: current, rounds: rounds, critiques: critiques, converged: false)
    }

    nonisolated static func isApproved(_ critique: String) -> Bool {
        let stripped = AgentPipeline.stripNarration(critique)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if stripped.isEmpty { return true }
        return stripped.uppercased().contains(approvedToken)
    }

    nonisolated static func critiquePrompt(question: String, answer: String) -> String {
        """
        You are a ruthless critic. Find every substantive flaw in the ANSWER as a response to the QUESTION: factual errors, missing steps, weak reasoning, unsupported claims, ambiguity, or anything that makes it less useful. Be specific and terse; list only real problems.
        If the answer has no substantive problems, reply with exactly: \(approvedToken)

        QUESTION:
        \(question)

        ANSWER:
        \(answer)
        """
    }

    nonisolated static func rewritePrompt(question: String, answer: String, critique: String) -> String {
        """
        Rewrite the ANSWER so it fully addresses the QUESTION and fixes every issue in the CRITIQUE. Keep what was correct; repair what was flawed. Output ONLY the improved answer -- no preamble, no commentary, no mention of the critique.

        QUESTION:
        \(question)

        ANSWER:
        \(answer)

        CRITIQUE:
        \(critique)
        """
    }
}
