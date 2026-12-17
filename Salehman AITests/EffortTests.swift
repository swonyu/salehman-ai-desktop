import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Effort — orchestration of self-critique + candidate fan-out/judge

struct EffortTests {

    /// A scripted, thread-safe generator: returns `reply(for:)` and counts calls.
    nonisolated final class Recorder: @unchecked Sendable {
        private let lock = NSLock()
        private(set) var prompts: [String] = []
        let reply: @Sendable (String, Int) -> String
        init(reply: @escaping @Sendable (String, Int) -> String) { self.reply = reply }
        func generate(_ p: String) -> String {
            lock.lock(); defer { lock.unlock() }
            let idx = prompts.count
            prompts.append(p)
            return reply(p, idx)
        }
        var count: Int { lock.lock(); defer { lock.unlock() }; return prompts.count }
    }

    // MARK: parameter tables

    @Test func instantHasNoCritiqueAndOneCandidate() {
        #expect(Effort.instant.critiqueRounds == 0)
        #expect(Effort.instant.candidates == 1)
    }

    @Test func ultraFansOutToMultipleCandidates() {
        #expect(Effort.ultra.candidates > 1)
        #expect(Effort.high.critiqueRounds >= Effort.balanced.critiqueRounds)
    }

    @Test func approxModelCallsMonotonicWithEffort() {

        #expect(Effort.instant.approxModelCalls <= Effort.balanced.approxModelCalls)
        #expect(Effort.balanced.approxModelCalls <= Effort.high.approxModelCalls)
        #expect(Effort.high.approxModelCalls <= Effort.ultra.approxModelCalls)
    }

    // MARK: refineRounds + approxRefineCalls (the pinned-Salehman-brain path)

    @Test func refineRoundsMonotonicAndUltraCappedAtHigh() {

        #expect(Effort.instant.refineRounds == 0)
        #expect(Effort.instant.refineRounds < Effort.balanced.refineRounds)
        #expect(Effort.balanced.refineRounds < Effort.high.refineRounds)

        #expect(Effort.ultra.refineRounds == Effort.high.refineRounds,
                ".ultra.refineRounds must equal .high.refineRounds — fan-out unavailable for refine path")
    }

    @Test func approxRefineCallsIsRefineRoundsTimesTwo() {
        for e in Effort.allCases {
            #expect(e.approxRefineCalls == e.refineRounds * 2,
                    "approxRefineCalls must equal refineRounds × 2 for \(e)")
        }
    }

    @Test func ultraRefineIsNotCheaperThanHigh() {

        #expect(Effort.instant.approxRefineCalls <= Effort.balanced.approxRefineCalls)
        #expect(Effort.balanced.approxRefineCalls <= Effort.high.approxRefineCalls)
        #expect(Effort.high.approxRefineCalls <= Effort.ultra.approxRefineCalls)
    }

    // MARK: control flow

    @Test func instantReturnsDraftWithoutCritiquing() async {
        let rec = Recorder { _, _ in "the draft answer" }
        let result = await Effort.instant.respond(to: "q") { rec.generate($0) }
        #expect(result.answer == "the draft answer")

        #expect(rec.count == 1)
    }

    @Test func balancedRunsOneCritiqueRoundThatCanRewrite() async {

        let rec = Recorder { _, idx in
            switch idx {
            case 0:  return "first draft"
            case 1:  return "Needs work: be more specific"
            default: return "rewritten better answer"
            }
        }
        let result = await Effort.balanced.respond(to: "q") { rec.generate($0) }
        #expect(rec.count == 3)
        #expect(result.answer == "rewritten better answer")
    }

    @Test func critiqueApprovalStopsEarly() async {

        let rec = Recorder { _, idx in
            idx == 0 ? "already great" : ""
        }
        let result = await Effort.high.respond(to: "q") { rec.generate($0) }
        #expect(result.answer == "already great")
        #expect(rec.count == 2)
    }

    @Test func ultraFansOutThreeDraftsAndJudgePicksSecond() async {

        let rec = Recorder { prompt, _ in
            if prompt == "q" { return "unanimous-answer" }
            if prompt.contains("best answer") { return "2" }
            return ""
        }
        let result = await Effort.ultra.respond(to: "q") { rec.generate($0) }
        #expect(result.candidatesTried == 3)
        #expect(result.answer == "unanimous-answer")
    }

    // MARK: judge + reasoning-model think blocks

    @Test func judgeIgnoresThinkBlockBeforeVerdictNumber() async {

        let rec = Recorder { prompt, _ in
            if prompt.contains("best answer") {
                return "<think>Answer 1 has 3 issues, but answer 2 is clearly better.</think>2"
            }
            if prompt == "q" { return "approved-candidate" }
            return ""
        }
        let result = await Effort.ultra.respond(to: "q") { rec.generate($0) }

        #expect(result.answer == "approved-candidate")
    }

    @Test func firstIntParsesLooseVerdicts() {
        #expect(Effort.firstInt(in: "2") == 2)
        #expect(Effort.firstInt(in: "The best is #3.") == 3)
        #expect(Effort.firstInt(in: "none") == nil)
    }
}
