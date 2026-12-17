import Testing
import Foundation
@testable import Salehman_AI

// MARK: - AgentPipeline.isTrivialMission

struct TrivialMissionTests {

    // MARK: should short-circuit (trivial)

    @Test func greetingsAreTrivial() {
        for g in ["hello", "Hi", "hey!", "thanks", "ok", "Cool.", "how are you",
                  "what's up", "good morning", "test", "ping"] {
            #expect(AgentPipeline.isTrivialMission(g), "\"\(g)\" should be trivial")
        }
    }

    @Test func oneOrTwoPlainWordsAreTrivial() {
        #expect(AgentPipeline.isTrivialMission("yo"))
        #expect(AgentPipeline.isTrivialMission("nice job"))
    }

    @Test func farewellsAreTrivial() {
        for g in ["see you later", "see you soon", "catch you later",
                  "have a good day", "talk to you later", "take care now"] {
            #expect(AgentPipeline.isTrivialMission(g), "\"\(g)\" should be trivial")
        }
    }

    // MARK: should NOT short-circuit (real tasks — the important direction)

    @Test func questionsAreNeverTrivial() {
        #expect(!AgentPipeline.isTrivialMission("what macOS version am I running?"))
        #expect(!AgentPipeline.isTrivialMission("hi?"))
    }

    @Test func imperativesWithThreePlusWordsAreNotTrivial() {
        #expect(!AgentPipeline.isTrivialMission("fix the bug"))
        #expect(!AgentPipeline.isTrivialMission("list my desktop files"))
        #expect(!AgentPipeline.isTrivialMission("change my wallpaper now"))
    }

    @Test func longOrMultilineInputIsNotTrivial() {
        #expect(!AgentPipeline.isTrivialMission(String(repeating: "a", count: 41)))
        #expect(!AgentPipeline.isTrivialMission("hello\nactually write me a function"))
    }

    @Test func codeOrDigitShapedShortInputIsNotTrivial() {
        #expect(!AgentPipeline.isTrivialMission("ls()"))
        #expect(!AgentPipeline.isTrivialMission("buy 100"))
        #expect(!AgentPipeline.isTrivialMission("x = 1"))
    }

    @Test func emptyOrWhitespaceIsNotTrivial() {

        #expect(!AgentPipeline.isTrivialMission(""))
        #expect(!AgentPipeline.isTrivialMission("    "))
    }
}

// MARK: - AgentPipeline.complexity — only .hard unlocks the 15-agent team

struct MissionComplexityTests {

    @Test func greetingsAndShortQuestionsAreSimple() {
        for m in ["hello", "thanks", "who are u", "what's the weather",
                  "who made you", "what can you do"] {
            #expect(AgentPipeline.complexity(of: m) == .simple, "\"\(m)\" should be .simple")
        }
    }

    @Test func normalOneLineRequestsAreModerate() {

        #expect(AgentPipeline.complexity(of: "list the files on my desktop please") == .moderate)
        #expect(AgentPipeline.complexity(of: "tell me the current time in tokyo right now") == .moderate)
    }

    @Test func engineeringTasksAreHard() {
        for m in [
            "build me a SwiftUI login screen with validation",
            "refactor the networking layer to use async/await",
            "debug why the app crashes on launch",
            "analyze this codebase for memory leaks",
            "write a function that parses CSV",
        ] {
            #expect(AgentPipeline.complexity(of: m) == .hard, "\"\(m)\" should be .hard")
        }
    }

    @Test func codeOrMultilineOrLongInputIsHard() {
        #expect(AgentPipeline.complexity(of: "fix this: ```let x = {}```") == .hard)
        #expect(AgentPipeline.complexity(of: "do this\nand also that") == .hard)
        #expect(AgentPipeline.complexity(of: String(repeating: "word ", count: 40)) == .hard)
    }

    @Test func multiSentenceRequestIsHard() {
        #expect(AgentPipeline.complexity(of: "I need a plan. Cover edge cases too.") == .hard)
    }
}

// MARK: - AgentPipeline.stripNarration — reasoning-model <think> block removal

struct StripNarrationThinkTests {

    @Test func closedThinkTagStripped() {
        let raw = "<think>\nsome chain of thought\n</think>\nThe actual answer."
        #expect(AgentPipeline.stripNarration(raw) == "The actual answer.")
    }

    @Test func closedThinkingTagStripped() {
        let raw = "<thinking>reasoning here</thinking>Result text."
        #expect(AgentPipeline.stripNarration(raw) == "Result text.")
    }

    @Test func caseInsensitiveThinkTagStripped() {
        let raw = "<Think>cot</Think>Answer."
        #expect(AgentPipeline.stripNarration(raw) == "Answer.")
    }

    @Test func multipleThinkBlocksStripped() {
        let raw = "<think>step 1</think>middle<think>step 2</think>Final."
        #expect(AgentPipeline.stripNarration(raw) == "middle\nFinal.")
    }

    @Test func unclosedThinkWithNoPriorContentUnchanged() {

        let raw = "<think>\nhalf-baked chain of thought"
        let result = AgentPipeline.stripNarration(raw)

        #expect(!result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    @Test func normalTextUnaffected() {
        let raw = "Here is your answer with no think tags."
        #expect(AgentPipeline.stripNarration(raw) == raw)
    }
}
