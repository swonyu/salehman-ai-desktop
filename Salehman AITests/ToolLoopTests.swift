import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Ollama tool-spec gating (SECURITY)

struct OllamaToolSpecsTests {
    private func names(_ specs: [[String: Any]]) -> [String] {
        specs.compactMap { ($0["function"] as? [String: Any])?["name"] as? String }
    }

    @Test func offlineHidesWebTools() {
        let n = Set(names(LocalLLM.ollamaToolSpecs(externalAllowed: false)))
        #expect(!n.contains("web_search"))
        #expect(!n.contains("fetch_url"))

        #expect(!n.contains("run_terminal_command"))
        #expect(n.contains("search_documents"))
    }

    @Test func externalFlagDoesNotWidenToolScope() {
        let offline = Set(names(LocalLLM.ollamaToolSpecs(externalAllowed: false)))
        let online = Set(names(LocalLLM.ollamaToolSpecs(externalAllowed: true)))

        #expect(online == offline)
    }
}

// MARK: - AgentPipeline OOM-prevention concurrency cap

struct AgentPipelineCapTests {
    @Test func ollamaForcesSerial() {
        #expect(AgentPipeline.effectiveCap(brain: .ollamaCoder, baseCap: 8) == 1)
        #expect(AgentPipeline.effectiveCap(brain: .ollamaCoder, baseCap: 1) == 1)
    }

    @Test func otherBrainsUseBaseCap() {

        #expect(AgentPipeline.effectiveCap(brain: .none, baseCap: 8) == 8)
        #expect(AgentPipeline.effectiveCap(brain: .none, baseCap: 4) == 4)
    }

    @Test func baseCapFlooredAtOne() {
        #expect(AgentPipeline.effectiveCap(brain: .none, baseCap: 0) == 1)
    }
}

// MARK: - Paid-brain hiding

struct PaidBrainHidingTests {
    @Test func selectableCasesExcludeAllPaid() {
        #expect(!BrainPreference.selectableCases.contains { $0.isPaid })

        #expect(BrainPreference.selectableCases == [.salehman, .auto, .unslothStudio, .uncensored])
    }
}

// MARK: - stripNarration (Q3 local model "think out loud" scaffold removal)

struct StripNarrationTests {
    @Test func keepsOnlyTextAfterFinalResponse() {
        let leak = "You are Salehman AI in this conversation.\nThe most likely reading is greeting.\n\nResponse:\nGot it. What do you need?"
        #expect(AgentPipeline.stripNarration(leak) == "Got it. What do you need?")
    }
    @Test func normalReplyUntouched() {
        let ok = "Good code is correct, readable, and testable."
        #expect(AgentPipeline.stripNarration(ok) == ok)

        let mentions = "The server returns a Response object you can inspect."
        #expect(AgentPipeline.stripNarration(mentions) == mentions)
    }
    @Test func doesNotStripToAnotherScaffold() {

        let nested = "Reasoning…\nResponse:\nInterpretation: still analyzing"
        #expect(AgentPipeline.stripNarration(nested) == nested)
    }

    @Test func cutsTrailingReviewerMetaAndFootnotes() {
        let leak = """
        Hi — what do you want to work on today?

        ---

        Thoughts on this response? I'm happy to rephrase / add more detail.

          [1]: https://github.com/SalehmanAI/MLX-Studio
        """
        #expect(AgentPipeline.stripNarration(leak) == "Hi — what do you want to work on today?")
    }
    @Test func cutsSelfContinuedDialogue() {
        let leak = "Sure, here's the plan.\nUser: hi\nSalehman AI: Hi again!"
        #expect(AgentPipeline.stripNarration(leak) == "Sure, here's the plan.")
    }
    @Test func neverStripsToNothing() {

        let onlyMeta = "Thoughts on this response? Happy to rephrase."
        #expect(AgentPipeline.stripNarration(onlyMeta) == onlyMeta)
    }

    @Test func historySanitizerCleansAssistantOnly() {
        let t = Date()
        let leak = "Hi!\n\nThoughts on this response? Happy to rephrase.\n\n  [1]: https://x"
        let saved = [
            ChatMessage(id: UUID(), text: leak, isUser: true,  timestamp: t),
            ChatMessage(id: UUID(), text: leak, isUser: false, timestamp: t),
        ]
        let out = CodeView.sanitizedHistory(saved)
        #expect(out[0].text == leak)
        #expect(out[1].text == "Hi!")
        #expect(out[1].id == saved[1].id)
    }
}

// MARK: - Local-window history trim (14B num_ctx 4096 protection)

struct LocalWindowTrimTests {
    @Test func underBudgetIsUntouched() {
        let h = "User: hi\nSalehman AI: hey"
        #expect(AgentPipeline.trimmedForLocalWindow(h, budget: 1_000) == h)
    }
    @Test func overBudgetDropsOldestKeepsNewest() {
        let lines = (1...50).map { "User: message number \($0) with some padding text" }
        let h = lines.joined(separator: "\n")
        let out = AgentPipeline.trimmedForLocalWindow(h, budget: 400)
        #expect(out.hasPrefix("(earlier context trimmed)"))
        #expect(out.contains("message number 50"))
        #expect(!out.contains("message number 1 "))
        #expect(out.count <= 400 + 60)
    }
}

// MARK: - Complexity judges the ASK, not the Code-tab wrapper boilerplate

struct WrappedMissionComplexityTests {
    private static let preamble = """
    Project folder (your working directory for terminal + file edits): /example/workspace

    You are Salehman in CODING mode — an elite pair-programmer. Use the terminal and file edits to ACTUALLY do the work in the project folder (don't just describe it). Be precise and complete.

    Task:
    """
    @Test func wrappedShortQuestionIsSimple() {
        #expect(AgentPipeline.complexity(of: Self.preamble + "who are you in one sentence") == .simple)
    }
    @Test func wrappedRealCodingTaskStaysHard() {
        #expect(AgentPipeline.complexity(of: Self.preamble + "refactor the auth module and add tests") == .hard)
    }
    @Test func wrappedAttachedFileDoesNotInflateAShortAsk() {
        let m = Self.preamble + "what does this do\n\nAttached file \"x.swift\":\n" + String(repeating: "let x = 1\n", count: 200)
        #expect(AgentPipeline.complexity(of: m) != .hard)
    }
}

// MARK: - AgentPipeline.looksIncomplete (auto-continue trigger)

struct AutoContinueDetectorTests {
    @Test func firesOnCutOffSignals() {
        #expect(AgentPipeline.looksIncomplete("…couldn't wrap it up. Say \"continue\" and I'll pick up where I left off."))
        #expect(AgentPipeline.looksIncomplete("(Reached the tool-call limit.)"))
        #expect(AgentPipeline.looksIncomplete("Here's the start:\n```swift\nfunc foo() {"))
        #expect(AgentPipeline.looksIncomplete("I've outlined the plan. Shall I continue?"))
    }

    @Test func quietOnCompleteAnswers() {
        #expect(!AgentPipeline.looksIncomplete("The capital of France is Paris."))
        #expect(!AgentPipeline.looksIncomplete("Done — here's the code:\n```swift\nlet x = 1\n```\nThat's everything."))
        #expect(!AgentPipeline.looksIncomplete(""))
        #expect(!AgentPipeline.looksIncomplete("[Groq error 429]"))
    }
}

// MARK: - AgentPipeline.isErrorReply (direct unit tests)

struct IsErrorReplyTests {

    @Test func emptyStringIsAnError() {
        #expect(AgentPipeline.isErrorReply(""))
        #expect(AgentPipeline.isErrorReply("   "))
    }

    @Test func bracketedProviderErrorIsAnError() {

        #expect(AgentPipeline.isErrorReply("[Groq error 429: rate limit exceeded]"))
        #expect(AgentPipeline.isErrorReply("[Mistral error 401: unauthorized]"))
        #expect(AgentPipeline.isErrorReply("[OpenRouter error 503: service unavailable]"))
    }

    @Test func requestFailedIsAnError() {

        #expect(AgentPipeline.isErrorReply("[Mistral request failed (HTTP 503). Retry in a moment.]"))
        #expect(AgentPipeline.isErrorReply("[Groq request failed (HTTP 408). Retry in a moment.]"))
    }

    @Test func onDeviceCouldntCompleteIsAnError() {

        #expect(AgentPipeline.isErrorReply("[The on-device model couldn't complete the request]"))
        #expect(AgentPipeline.isErrorReply("[The on-device model couldn't complete the task: timeout]"))
    }

    @Test func realAnswersAreNotErrors() {
        #expect(!AgentPipeline.isErrorReply("The capital of France is Paris."))
        #expect(!AgentPipeline.isErrorReply("Here's a fix for your bug."))

        #expect(!AgentPipeline.isErrorReply("There was an error in your logic — see line 4."))

        #expect(!AgentPipeline.isErrorReply("[OK] The server is running."))
        #expect(!AgentPipeline.isErrorReply("[DONE] All tests passed."))
    }
}

// MARK: - withConversationContext (mission + rolling history wrapper)

struct WithConversationContextTests {

    @Test func emptyHistoryReturnsMissionUnchanged() {
        let m = AgentPipeline.withConversationContext("What is 2+2?", history: "")
        #expect(m == "What is 2+2?")
    }

    @Test func whitespaceHistoryReturnsMissionUnchanged() {
        let m = AgentPipeline.withConversationContext("tell me more", history: "   \n\t  ")
        #expect(m == "tell me more")
    }

    @Test func nonEmptyHistoryWrapsInContextAndMissionLabels() {
        let m = AgentPipeline.withConversationContext("follow-up", history: "User: hi\nAI: hello")
        #expect(m.contains("Conversation so far"))
        #expect(m.contains("New message from the user"))
        #expect(m.contains("follow-up"))
        #expect(m.contains("User: hi\nAI: hello"))
    }

    @Test func historyAppearsBeforeMissionInOutput() {
        let m = AgentPipeline.withConversationContext("the actual ask", history: "User: prior turn")
        let historyRange  = m.range(of: "User: prior turn")!
        let missionRange  = m.range(of: "the actual ask")!
        #expect(historyRange.lowerBound < missionRange.lowerBound,
                "history must appear before the new mission in the wrapped string")
    }

    @Test func hugeHistoryIsTrimmmedForLocalBrain() {

        let bigHistory = String(repeating: "User: padding turn\n", count: 600)
        let m = AgentPipeline.withConversationContext("ask", history: bigHistory)
        #expect(m.contains("(earlier context trimmed)"),
                "over-budget history must carry the trim marker")
    }
}

// MARK: - isSerialLocalBrain (OOM-prevention gate)

struct IsSerialLocalBrainTests {

    @Test func serialBrainsAreExactlyTheLocalModels() {
        let serial: [LocalLLM.Brain] = [.ollamaCoder, .salehman, .unslothStudio, .vllm, .uncensored]
        for b in serial {
            #expect(AgentPipeline.isSerialLocalBrain(b), "\(b) must be serial")
        }
    }

    @Test func noneBrainIsNotSerial() {

        #expect(!AgentPipeline.isSerialLocalBrain(.none), ".none must not be serial")
    }

    @Test func effectiveCapMirrosIsSerialLocalBrain() {

        let serial: [LocalLLM.Brain] = [.ollamaCoder, .salehman, .unslothStudio, .vllm, .uncensored]
        for b in serial {
            #expect(AgentPipeline.effectiveCap(brain: b, baseCap: 8) == 1,
                    "\(b) effectiveCap must be 1 even with baseCap 8")
        }
    }
}

// MARK: - buildPrompt (per-agent prompt assembly)

struct BuildPromptTests {

    private static let terseSpec = AgentSpec(
        name: "Test Analyst", icon: "star",
        role: "analyse the request for correctness", full: false
    )
    private static let fullSpec = AgentSpec(
        name: "Summarizer", icon: "doc",
        role: "write a complete summary", full: true
    )

    @Test func containsSpecNameAndRole() {
        let p = AgentPipeline.buildPrompt(spec: Self.terseSpec, mission: "Q", history: "", context: "")
        #expect(p.contains("Test Analyst"))
        #expect(p.contains("analyse the request for correctness"))
    }

    @Test func containsMission() {
        let p = AgentPipeline.buildPrompt(spec: Self.terseSpec, mission: "What is 42?", history: "", context: "")
        #expect(p.contains("What is 42?"))
    }

    @Test func emptyHistoryProducesNoConversationHeader() {
        let p = AgentPipeline.buildPrompt(spec: Self.terseSpec, mission: "Q", history: "", context: "")
        #expect(!p.contains("Recent conversation:"))
    }

    @Test func nonEmptyHistoryAppearsUnderRecentConversation() {
        let p = AgentPipeline.buildPrompt(spec: Self.terseSpec, mission: "Q",
                                          history: "User: hi\nAI: hey", context: "")
        #expect(p.contains("Recent conversation:"))
        #expect(p.contains("User: hi\nAI: hey"))
    }

    @Test func nonEmptyContextAppearsInOutput() {
        let p = AgentPipeline.buildPrompt(spec: Self.terseSpec, mission: "Q", history: "",
                                          context: "File context: foo.swift")
        #expect(p.contains("File context: foo.swift"))
    }

    @Test func fullSpecGetsCompleteResponseRule() {
        let p = AgentPipeline.buildPrompt(spec: Self.fullSpec, mission: "Q", history: "", context: "")
        #expect(p.contains("Write a complete, well-structured response."))
        #expect(!p.contains("Be concise:"))
    }

    @Test func terseSpecGetsConciseRule() {
        let p = AgentPipeline.buildPrompt(spec: Self.terseSpec, mission: "Q", history: "", context: "")
        #expect(p.contains("Be concise:"))
        #expect(!p.contains("Write a complete, well-structured response."))
    }
}
