import Testing
import Foundation
@testable import Salehman_AI

@Suite struct SelfCritiqueTests {

    actor Script {
        private var responses: [String]
        private(set) var prompts: [String] = []
        init(_ responses: [String]) { self.responses = responses }
        func next(_ prompt: String) -> String {
            prompts.append(prompt)
            return responses.isEmpty ? "" : responses.removeFirst()
        }
    }

    @Test func stopsImmediatelyWhenCriticApproves() async {
        let script = Script(["NO_ISSUES"])
        let out = await SelfCritique.refine(
            question: "What is 2+2?",
            draft: "4",
            maxRounds: 3,
            generate: { await script.next($0) }
        )
        #expect(out.answer == "4")
        #expect(out.rounds == 1)
        #expect(out.converged == true)
        #expect(out.critiques == ["NO_ISSUES"])
    }

    @Test func refinesThenConverges() async {

        let script = Script(["The answer omits the carry.", "4 (with carry shown)", "NO_ISSUES"])
        let out = await SelfCritique.refine(
            question: "Add 2+2 and show work.",
            draft: "4",
            maxRounds: 3,
            generate: { await script.next($0) }
        )
        #expect(out.answer == "4 (with carry shown)")
        #expect(out.rounds == 2)
        #expect(out.converged == true)
    }

    @Test func stopsAtMaxRoundsWithoutConverging() async {

        let script = Script(["flaw A", "draft v2", "flaw B", "draft v3", "flaw C", "draft v4"])
        let out = await SelfCritique.refine(
            question: "Q",
            draft: "draft v1",
            maxRounds: 2,
            generate: { await script.next($0) }
        )
        #expect(out.rounds == 2)
        #expect(out.converged == false)
        #expect(out.answer == "draft v3")
        #expect(out.critiques.count == 2)
    }

    @Test func emptyDraftReturnsImmediately() async {
        let script = Script(["should not be called"])
        let out = await SelfCritique.refine(
            question: "Q",
            draft: "   ",
            maxRounds: 3,
            generate: { await script.next($0) }
        )
        #expect(out.rounds == 0)
        #expect(out.converged == false)
        let calls = await script.prompts.count
        #expect(calls == 0)
    }

    @Test func blankRewriteKeepsPriorAnswer() async {

        let script = Script(["flaw", "   ", "NO_ISSUES"])
        let out = await SelfCritique.refine(
            question: "Q",
            draft: "good enough",
            maxRounds: 3,
            generate: { await script.next($0) }
        )
        #expect(out.answer == "good enough")
        #expect(out.converged == true)
    }

    @Test func approvalTokenDetectedInsideProse() {
        #expect(SelfCritique.isApproved("Honestly I find NO_ISSUES here.") == true)
        #expect(SelfCritique.isApproved("no_issues") == true)
        #expect(SelfCritique.isApproved("") == true)
        #expect(SelfCritique.isApproved("This is wrong.") == false)
    }

    @Test func thinkBlockContainingTokenDoesNotFalseApprove() {

        let falseApproval = "<think>Should I say NO_ISSUES? No, there are real problems.</think>Issue 1: The draft lacks detail."
        #expect(SelfCritique.isApproved(falseApproval) == false)
    }

    @Test func thinkBlockFollowedByTokenCorrectlyApproves() {

        let correctApproval = "<think>Reviewing the draft… it looks good to me.</think>NO_ISSUES"
        #expect(SelfCritique.isApproved(correctApproval) == true)
    }
}

// MARK: - critiquePrompt + rewritePrompt content pins

struct SelfCritiquePromptTests {

    @Test func critiquePromptContainsQuestionAndAnswer() {
        let p = SelfCritique.critiquePrompt(question: "What is 2+2?", answer: "four")
        #expect(p.contains("What is 2+2?"))
        #expect(p.contains("four"))
    }

    @Test func critiquePromptMentionsApprovedToken() {

        let p = SelfCritique.critiquePrompt(question: "Q", answer: "A")
        #expect(p.contains(SelfCritique.approvedToken),
                "critiquePrompt must include the approvedToken so the model knows what to emit")
    }

    @Test func critiquePromptIsNonTrivial() {

        let p = SelfCritique.critiquePrompt(question: "Q", answer: "A")
        #expect(p.count > 80, "prompt collapsed to \(p.count) chars — likely a regression")
    }

    @Test func rewritePromptContainsQuestionAnswerAndCritique() {
        let p = SelfCritique.rewritePrompt(
            question: "Explain recursion.",
            answer: "It calls itself.",
            critique: "Too terse — add a base case."
        )
        #expect(p.contains("Explain recursion."))
        #expect(p.contains("It calls itself."))
        #expect(p.contains("Too terse — add a base case."))
    }

    @Test func rewritePromptIsNonTrivial() {
        let p = SelfCritique.rewritePrompt(question: "Q", answer: "A", critique: "C")
        #expect(p.count > 60, "rewritePrompt collapsed to \(p.count) chars — likely a regression")
    }

    @Test func promptsDoNotContainTemplatePlaceholders() {

        for p in [
            SelfCritique.critiquePrompt(question: "Q", answer: "A"),
            SelfCritique.rewritePrompt(question: "Q", answer: "A", critique: "C"),
        ] {
            #expect(!p.contains("\\("))
            #expect(!p.contains("%@"))
            #expect(!p.contains("{{"))
        }
    }
}
