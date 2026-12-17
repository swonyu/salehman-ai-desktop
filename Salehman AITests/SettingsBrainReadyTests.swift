import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Settings brain-readiness (the extracted pure seam)

@MainActor
struct SettingsBrainReadyTests {

    /// All-false baseline; tweak the flags each case cares about.
    private static func flags(
        _ tweak: (inout BrainReadiness) -> Void = { _ in }
    ) -> BrainReadiness {
        var f = BrainReadiness()
        tweak(&f)
        return f
    }

    private static var endpointsButNoCoderFloor: BrainReadiness {
        flags {
            $0.unslothConfigured = true; $0.vllmConfigured = true
            $0.customModelNamed = true
        }
    }

    @Test
    func autoAndOllamaRequireTheLocalCoderFloor() {

        #expect(!Self.flags { $0.ollamaUp = true }.ready(.auto))
        #expect(!Self.flags { $0.hasCoder = true }.ready(.auto))
        let floor = Self.flags { $0.ollamaUp = true; $0.hasCoder = true }
        #expect(floor.ready(.auto))
        #expect(floor.ready(.ollama))

        #expect(!Self.endpointsButNoCoderFloor.ready(.auto))
        #expect(!Self.endpointsButNoCoderFloor.ready(.ollama))
    }

    @Test
    func salehmanIsLocalFirstAndItsFloorNeedsANamedModel() {

        #expect(!Self.flags { $0.ollamaUp = true }.ready(.salehman))

        #expect(Self.flags { $0.ollamaUp = true; $0.customModelNamed = true }
            .ready(.salehman))

        #expect(!Self.flags { $0.customModelNamed = true }.ready(.salehman))

        #expect(Self.flags { $0.vllmConfigured = true }.ready(.salehman))
        #expect(Self.flags { $0.unslothConfigured = true }.ready(.salehman))
    }

    @Test
    func endpointAndUncensoredPinsLightExactlyTheirOwnBrain() {

        #expect(Self.flags { $0.unslothConfigured = true }.ready(.unslothStudio))
        #expect(Self.flags { $0.vllmConfigured = true }.ready(.vllm))
        #expect(!Self.flags { $0.unslothConfigured = true }.ready(.vllm))
        #expect(!Self.flags { $0.vllmConfigured = true }.ready(.unslothStudio))

        #expect(!Self.flags { $0.ollamaUp = true }.ready(.uncensored))
        #expect(!Self.flags { $0.hasUncensored = true }.ready(.uncensored))
        #expect(Self.flags { $0.ollamaUp = true; $0.hasUncensored = true }
            .ready(.uncensored))
    }

    @Test
    func supersededProbeRunNeverPublishesItsVerdictAndSpinnerClearsAtZeroInFlight() {
        var probe = ActiveBrainProbe()
        #expect(!probe.testing && probe.working == nil)

        probe.begin()
        #expect(probe.testing && probe.working == nil)
        probe.finish(verdict: true, superseded: true)
        #expect(!probe.testing)
        #expect(probe.working == nil)

        probe.begin()
        probe.begin()
        probe.finish(verdict: true, superseded: false)
        #expect(probe.testing)
        #expect(probe.working == true)
        probe.finish(verdict: false, superseded: true)
        #expect(!probe.testing)
        #expect(probe.working == true)

        probe.invalidate()
        #expect(probe.working == nil)
    }

    @Test
    func pingVerdictRejectsEmptyAndOffMessageReplies() {
        let off = "[offline]"
        #expect(!BrainPing.verdict(reply: "", offMessage: off))
        #expect(!BrainPing.verdict(reply: "  \n ", offMessage: off))
        #expect(!BrainPing.verdict(reply: off, offMessage: off))
        #expect(BrainPing.verdict(reply: "pong", offMessage: off))

        #expect(BrainPing.verdict(reply: "not \(off)", offMessage: off))
    }
}
