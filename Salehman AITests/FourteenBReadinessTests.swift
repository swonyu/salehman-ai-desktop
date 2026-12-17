import Testing
import Foundation
@testable import Salehman_AI

// MARK: - 14B readiness — per-model knobs, context diet, tool-round notes

@Suite(.serialized)
struct FourteenBReadinessTests {

    /// Run `body` with the custom-model-name key saved and restored.
    private func withSavedModelKey(_ body: () -> Void) {
        let key = AppSettings.Keys.customModel
        let prior = UserDefaults.standard.object(forKey: key)
        defer {
            if let prior { UserDefaults.standard.set(prior, forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
        }
        body()
    }

    // MARK: Generation.tuned(for:) — the user's own model stays warm

    @Test func tunedKnobsKeepTheUsersOwnModelWarm() {
        withSavedModelKey {
            UserDefaults.standard.set("salehman14b", forKey: AppSettings.Keys.customModel)
            let gen = OllamaClient.Generation.tuned(for: "salehman14b")

            #expect(gen.keepAlive == "5m")
            #expect(gen.numCtx == 4096)
        }
    }

    @Test func tunedKnobsStayRAMLeanForOtherModels() {
        withSavedModelKey {
            UserDefaults.standard.set("salehman14b", forKey: AppSettings.Keys.customModel)
            let gen = OllamaClient.Generation.tuned(for: "qwen2.5-coder:7b")

            #expect(gen.keepAlive == "30s")
            #expect(gen.numCtx == OllamaClient.defaultNumCtx)
        }
    }

    @Test func tunedKnobsFollowTheDefaultModelName() {
        withSavedModelKey {

            UserDefaults.standard.removeObject(forKey: AppSettings.Keys.customModel)
            #expect(OllamaClient.Generation.tuned(for: "salehman").keepAlive == "5m")
            #expect(OllamaClient.Generation.tuned(for: "anything-else").keepAlive == "30s")
        }
    }

    @Test func tunedKnobsWorkWithTaggedModelNames() {
        withSavedModelKey {

            UserDefaults.standard.set("salehman14b", forKey: AppSettings.Keys.customModel)
            let tagged = OllamaClient.Generation.tuned(for: "salehman14b:latest")
            #expect(tagged.keepAlive == "5m",
                    "'salehman14b:latest' must get warm keep-alive via tag-stripping prefix check")
            #expect(tagged.numCtx == 4096)

            let other = OllamaClient.Generation.tuned(for: "qwen2.5-coder:7b-instruct")
            #expect(other.keepAlive == "30s",
                    "non-salehman tagged model must not get warm knobs")
        }
    }

    @Test func tunedKnobsAreCaseInsensitiveForSalehmanPrefix() {
        withSavedModelKey {

            UserDefaults.standard.removeObject(forKey: AppSettings.Keys.customModel)
            let uppercase = OllamaClient.Generation.tuned(for: "SALEHMAN14B")
            #expect(uppercase.keepAlive == "5m",
                    "uppercase SALEHMAN prefix must get warm knobs via lowercased()")
            #expect(uppercase.numCtx == 4096)

            let upperTagged = OllamaClient.Generation.tuned(for: "SALEHMAN14B:latest")
            #expect(upperTagged.keepAlive == "5m",
                    "uppercase + tagged must get warm knobs")
            #expect(upperTagged.numCtx == 4096)
        }
    }

    // MARK: recentTail — local context diet keeps the most-recent turns

    @Test func recentTailKeepsShortTextWhole() {
        #expect(AgentPipeline.recentTail("User: hi\nAI: hello", maxChars: 100) == "User: hi\nAI: hello")
        #expect(AgentPipeline.recentTail("", maxChars: 100) == "")
    }

    @Test func recentTailKeepsTheNewestTurnsAndCutsAtALineBoundary() {
        let turns = (1...50).map { "User: message number \($0)" }.joined(separator: "\n")
        let tail = AgentPipeline.recentTail(turns, maxChars: 200)
        #expect(tail.count <= 200)

        #expect(tail.hasSuffix("User: message number 50"))
        #expect(tail.hasPrefix("User: "))
    }

    @Test func recentTailNeverReturnsEmptyForAGiantSingleLine() {
        let oneLine = String(repeating: "x", count: 10_000)
        let tail = AgentPipeline.recentTail(oneLine, maxChars: 500)
        #expect(tail.count == 500)
    }

    // MARK: noteToolRound — slow tool rounds show life on the running step

    @MainActor
    @Test func noteToolRoundAnnotatesTheRunningStepIdempotently() {
        let progress = MissionProgress.shared
        defer { progress.clear() }
        let specs = [
            AgentSpec(name: "Reasoning Strategist", icon: "brain.head.profile",
                      role: "test", usesTools: true, phase: 0),
            AgentSpec(name: "Final Output Quality Owner", icon: "checkmark.seal.fill",
                      role: "test", full: true, isFinal: true, phase: 1),
        ]
        progress.begin(specs)
        progress.setRunning(0)

        progress.noteToolRound(2, of: 8)
        #expect(progress.steps[0].adapted == "Reasoning Strategist · tool round 2/8")

        progress.noteToolRound(3, of: 8)
        #expect(progress.steps[0].adapted == "Reasoning Strategist · tool round 3/8")

        #expect(progress.steps[1].adapted == nil)
        progress.clear()
        progress.noteToolRound(1, of: 8)
        #expect(progress.steps.isEmpty)
    }
}
