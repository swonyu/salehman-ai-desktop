import Testing
import Foundation
@testable import Salehman_AI

// MARK: - AgentPipeline pure-function coverage

// MARK: - AgentPipeline.isErrorReply

struct AgentPipelineIsErrorReplyTests {

    @Test func emptyStringIsError() {
        #expect(AgentPipeline.isErrorReply(""))
    }

    @Test func whitespaceOnlyIsError() {

        #expect(AgentPipeline.isErrorReply("   \n  "),
                "whitespace-only reply must be treated as an error (trimmed empty)")
    }

    @Test func offMessageIsError() {

        #expect(AgentPipeline.isErrorReply(LocalLLM.offMessage))
    }

    @Test func normalAnswerIsNotError() {
        #expect(!AgentPipeline.isErrorReply("The capital of France is Paris."))
        #expect(!AgentPipeline.isErrorReply("Here is the Swift code you asked for."))
    }

    @Test func mentioningErrorMidSentenceIsNotError() {

        #expect(!AgentPipeline.isErrorReply("There was an error in your code; here is the fix."))
    }

    @Test func bracketedErrorWithStatusCode() {

        #expect(AgentPipeline.isErrorReply("[Grok error 500: Internal Server Error]"))
    }

    @Test func bracketedRequestFailed() {

        #expect(AgentPipeline.isErrorReply("[Grok request failed (HTTP 401)]"))
    }

    @Test func bracketedCouldntComplete() {

        #expect(AgentPipeline.isErrorReply("[The on-device model couldn't complete the request]"))
    }

    @Test func bracketedButHarmlessNoteIsNotError() {

        #expect(!AgentPipeline.isErrorReply("[Note: this is just an observation]"))
    }
}

// MARK: - AgentPipeline.looksIncomplete

struct AgentPipelineLooksIncompleteTests {

    @Test func emptyReplyIsFalse() {
        #expect(!AgentPipeline.looksIncomplete(""))
    }

    @Test func errorReplyIsFalse() {

        #expect(!AgentPipeline.looksIncomplete(LocalLLM.offMessage))
        #expect(!AgentPipeline.looksIncomplete("[vLLM error 503: unavailable]"))
    }

    @Test func completeAnswerIsFalse() {
        #expect(!AgentPipeline.looksIncomplete(
            "The capital of France is Paris. That's everything you asked for."))
    }

    @Test func toolCallLimitMessageIsTrue() {

        #expect(AgentPipeline.looksIncomplete(
            "I reached the tool-call limit. Say \"continue\" to keep going."))
    }

    @Test func unclosedCodeFenceIsTrue() {

        let reply = "Here is the code:\n```swift\nlet x = 1"
        #expect(AgentPipeline.looksIncomplete(reply),
                "reply with unclosed code fence must look incomplete")
    }

    @Test func closedCodeFenceIsFalse() {

        let reply = "Here is the code:\n```swift\nlet x = 1\n```"
        #expect(!AgentPipeline.looksIncomplete(reply),
                "reply with matching code fences must NOT look incomplete")
    }

    @Test func shouldIContinueTailTriggerIsTrue() {

        let reply = "I've analyzed the first half of the requirements. Should I continue?"
        #expect(AgentPipeline.looksIncomplete(reply))
    }

    @Test func wordContinueInBodyDoesNotTrigger() {

        let reply = "You should continue developing this feature as planned."
        #expect(!AgentPipeline.looksIncomplete(reply))
    }
}

// MARK: - AgentPipeline.trimmedForLocalWindow

struct AgentPipelineTrimmedWindowTests {

    @Test func shortHistoryReturnedAsIs() {
        let h = "User: hi\nAssistant: hey"
        let result = AgentPipeline.trimmedForLocalWindow(h, budget: 500)
        #expect(result == h, "history within budget must be returned verbatim")
    }

    @Test func longHistoryPrependsTrimmedMarker() {
        let h = "User: hello\nAssistant: hi\nUser: how are you\nAssistant: great"
        let result = AgentPipeline.trimmedForLocalWindow(h, budget: 5)
        #expect(result.hasPrefix("(earlier context trimmed)\n"),
                "trimmed history must start with the trim-marker prefix")
        #expect(!result.contains("User: hello"),
                "oldest turn must be dropped when trimming fires")
    }

    @Test func mostRecentTurnsArePreserved() {
        let h = "User: old\nAssistant: old response\nUser: new message\nAssistant: new response"
        let result = AgentPipeline.trimmedForLocalWindow(h, budget: 5)

        #expect(result.contains("new response"),
                "most-recent content must survive trimming")
    }

    @Test func twoLineMinimumIsRespected() {

        let h = "User: hello world today\nAssistant: hello back"
        let result = AgentPipeline.trimmedForLocalWindow(h, budget: 5)
        #expect(result.hasPrefix("(earlier context trimmed)\n"))
        let body = result.replacingOccurrences(of: "(earlier context trimmed)\n", with: "")
        let lines = body.components(separatedBy: "\n")
        #expect(lines.count == 2, "both lines must survive — two-line minimum is absolute")
    }
}

// MARK: - AgentPipeline.recentTail

struct AgentPipelineRecentTailTests {

    @Test func shortTextReturnedAsIs() {
        let text = "User: hi\nAssistant: hello"
        let result = AgentPipeline.recentTail(text, maxChars: 500)
        #expect(result == text, "text within budget must be returned unchanged")
    }

    @Test func longTextCutsAtFirstNewlineInSuffix() {

        let text = "AAAAAA\n" + String(repeating: "B", count: 18)
        let result = AgentPipeline.recentTail(text, maxChars: 20)
        #expect(result == String(repeating: "B", count: 18),
                "result must be everything after the first newline in the suffix window")
        #expect(!result.contains("A"), "content before the line boundary must not appear")
    }

    @Test func longTextWithNoNewlineIsRawCharCut() {

        let text = String(repeating: "X", count: 30)
        let result = AgentPipeline.recentTail(text, maxChars: 10)
        #expect(result == String(repeating: "X", count: 10),
                "no newline → raw char cut of exactly maxChars from the end")
    }

    @Test func newlineAtEndOfSuffixFallsBackToRawTail() {

        let text = String(repeating: "A", count: 17) + "\n"
        let result = AgentPipeline.recentTail(text, maxChars: 15)
        #expect(!result.isEmpty, "must fall back to raw tail, never empty")
        #expect(result.count == 15)
    }
}

// MARK: - AgentPipeline.isSerialLocalBrain

struct AgentPipelineIsSerialLocalBrainTests {

    @Test func serialBrainsReturnTrue() {
        let serial: [LocalLLM.Brain] = [.ollamaCoder, .salehman, .unslothStudio, .vllm, .uncensored]
        for brain in serial {
            #expect(AgentPipeline.isSerialLocalBrain(brain),
                    "\(brain) must be serial — shared-RAM server cannot handle parallel requests")
        }
    }

    @Test func noneBrainReturnsFalse() {

        #expect(!AgentPipeline.isSerialLocalBrain(.none),
                ".none is not a single-instance local server — must not be serial")
    }
}

// MARK: - AgentPipeline.buildPrompt

struct AgentPipelineBuildPromptTests {

    private func makeSpec(name: String, role: String, full: Bool = false) -> AgentSpec {
        AgentSpec(name: name, icon: "🤖", role: role, full: full)
    }

    @Test func promptContainsAgentNameAndRole() {
        let spec = makeSpec(name: "Code Quality Guardian", role: "review code for safety issues")
        let p = AgentPipeline.buildPrompt(spec: spec, mission: "Fix the bug", history: "", context: "")
        #expect(p.contains("Code Quality Guardian"))
        #expect(p.contains("review code for safety issues"))
    }

    @Test func promptContainsMission() {
        let spec = makeSpec(name: "Analyst", role: "analyse")
        let p = AgentPipeline.buildPrompt(spec: spec, mission: "Summarize the quarterly results", history: "", context: "")
        #expect(p.contains("Summarize the quarterly results"))
    }

    @Test func fullFalseProducesConciseInstruction() {
        let spec = makeSpec(name: "A", role: "r", full: false)
        let p = AgentPipeline.buildPrompt(spec: spec, mission: "q", history: "", context: "")
        #expect(p.contains("Be concise"),
                "full=false must include the conciseness instruction")
        #expect(!p.contains("Write a complete, well-structured"),
                "full=false must NOT include the full-response instruction")
    }

    @Test func fullTrueProducesCompleteResponseInstruction() {
        let spec = makeSpec(name: "A", role: "r", full: true)
        let p = AgentPipeline.buildPrompt(spec: spec, mission: "q", history: "", context: "")
        #expect(p.contains("Write a complete, well-structured response."),
                "full=true must include the complete-response instruction")
    }

    @Test func historyAppearsWhenNonEmpty() {
        let spec = makeSpec(name: "A", role: "r")
        let p = AgentPipeline.buildPrompt(spec: spec, mission: "q",
                                          history: "User: previous question",
                                          context: "")
        #expect(p.contains("Recent conversation:"))
        #expect(p.contains("User: previous question"))
    }

    @Test func emptyHistoryOmitsHistorySection() {
        let spec = makeSpec(name: "A", role: "r")
        let p = AgentPipeline.buildPrompt(spec: spec, mission: "q", history: "", context: "")
        #expect(!p.contains("Recent conversation:"),
                "empty history must not produce a history section")
    }

    @Test func contextStringIsIncludedWhenNonEmpty() {
        let spec = makeSpec(name: "A", role: "r")
        let p = AgentPipeline.buildPrompt(spec: spec, mission: "q", history: "",
                                          context: "Prior agents found: 3 results")
        #expect(p.contains("Prior agents found: 3 results"))
    }

    @Test func promptContainsLanguageMirrorInstruction() {

        let spec = makeSpec(name: "A", role: "r")
        let p = AgentPipeline.buildPrompt(spec: spec, mission: "q", history: "", context: "")
        #expect(p.contains("SAME language") || p.contains("same language"),
                "language-mirror instruction must be present in every agent prompt")
    }
}
