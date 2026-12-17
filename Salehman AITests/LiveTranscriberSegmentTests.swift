import Testing
import Foundation
@testable import Salehman_AI

// MARK: - LiveTranscriber recycle / segment / partial surface

struct LiveTranscriberSegmentTests {

    @Test @MainActor
    func stopIsSafeAndLeavesTranscriberIdle() {

        let t = LiveTranscriber.shared
        t.stop()
        #expect(t.isRunning == false)
        t.stop()
        #expect(t.isRunning == false)
    }

    @Test(.disabled("needs an injectable recognition seam to feed .isFinal/partial without real capture"))
    func afterCommitRecsRepopulatedWhileCapturingRemainsTrue() {}

    @Test(.disabled("needs an injectable recognition seam to drive two .isFinal callbacks"))
    func feedingTwoFinalResultsProducesTwoSegments() {}

    @Test func bestPartialReturnsLongestOfMultiplePartials() {

        #expect(LiveTranscriber.longestPartial(["hi", "hello there", "hey"]) == "hello there")

        #expect(LiveTranscriber.longestPartial(["only one"]) == "only one")
        #expect(LiveTranscriber.longestPartial([]) == "")

        #expect(LiveTranscriber.longestPartial(["", "x", ""]) == "x")
    }

    @Test(.disabled("needs a seam; start() would trigger real Screen-Recording/Speech TCC"))
    func staleRecognitionCallbackFromPriorSegmentIsIgnored() {}

    @Test func publishPartialThrottlesToApprox9Hz() {
        let interval = 0.11

        #expect(LiveTranscriber.shouldPublishPartial(
            text: "new", lastPublished: "old", now: 1.05, lastPublishAt: 1.0,
            minInterval: interval) == false)

        #expect(LiveTranscriber.shouldPublishPartial(
            text: "new", lastPublished: "old", now: 1.20, lastPublishAt: 1.0,
            minInterval: interval) == true)

        #expect(LiveTranscriber.shouldPublishPartial(
            text: "same", lastPublished: "same", now: 99.0, lastPublishAt: 1.0,
            minInterval: interval) == false)

        #expect(LiveTranscriber.shouldPublishPartial(
            text: "new", lastPublished: "old", now: 1.0 + interval, lastPublishAt: 1.0,
            minInterval: interval) == true)
    }
}

// MARK: - LiveTranscriptionView.answerPrompt — LLM prompt contract

@MainActor
struct LiveTranscriptionViewPromptTests {

    @Test func transcriptAppearsVerbatimInPrompt() {
        let sample = "Can you explain what a mutex is?\nAlso, what is a semaphore?"
        let prompt = LiveTranscriptionView.answerPrompt(transcript: sample)
        #expect(prompt.contains(sample),
                "the raw transcript must appear verbatim so the model sees the correct text")
    }

    @Test func promptContainsKeyStructuralMarkers() {
        let prompt = LiveTranscriptionView.answerPrompt(transcript: "hello")
        #expect(prompt.contains("TRANSCRIPT:"),
                "prompt must contain the TRANSCRIPT: header that precedes the injected text")
        #expect(!prompt.contains("web_search"))
        #expect(!prompt.contains("run_terminal_command"))
        #expect(prompt.contains("Use only the supplied transcript"))
        #expect(prompt.contains("uncertain"))
    }

    @Test func emptyTranscriptProducesNonEmptyPrompt() {

        let prompt = LiveTranscriptionView.answerPrompt(transcript: "")
        #expect(!prompt.isEmpty,
                "empty transcript must still produce the instruction prompt")
        #expect(prompt.contains("TRANSCRIPT:"),
                "the TRANSCRIPT: section must be present even for empty capture")
    }
}
