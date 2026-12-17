import Testing
@testable import Salehman_AI

// MARK: - AgentPipeline.effectiveCap — OOM-prevention regression guard

struct AgentPipelineConcurrencyTests {

    @Test func ollamaForcesSerialExecutionRegardlessOfBaseCap() {

        for baseCap in [1, 2, 4, 8, 16] {
            #expect(AgentPipeline.effectiveCap(brain: .ollamaCoder, baseCap: baseCap) == 1,
                    "Ollama coder must run serial — baseCap=\(baseCap)")
        }
    }

    @Test func nonSerialBrainsUseTheBaseCap() {

        for (baseCap, expected) in [(4, 4), (6, 6), (8, 8), (2, 2)] {
            #expect(AgentPipeline.effectiveCap(brain: .none, baseCap: baseCap) == expected,
                    ".none must honor baseCap=\(baseCap)")
        }
    }

    @Test func capIsFlooredAtOne() {

        #expect(AgentPipeline.effectiveCap(brain: .none, baseCap: 0)  == 1)
        #expect(AgentPipeline.effectiveCap(brain: .none, baseCap: -3) == 1)
    }
}
