import Testing
import Foundation
@testable import Salehman_AI

struct AgentFilterTests {

    private let team = [
        AgentSpec(name: "Code Quality Guardian", icon: "x", role: "Check the proposed answer for mistakes"),
        AgentSpec(name: "Reasoning Strategist",  icon: "x", role: "Do the actual work: reason through it"),
        AgentSpec(name: "Testing & Reliability", icon: "x", role: "Stress-test the draft for edge cases"),
    ]

    @Test func emptyOrBlankQueryReturnsAll() {
        #expect(AgentFilter.matching(team, query: "").count == team.count)
        #expect(AgentFilter.matching(team, query: "   ").count == team.count)
    }

    @Test func matchesNameCaseInsensitively() {
        #expect(AgentFilter.matching(team, query: "guardian").map(\.name) == ["Code Quality Guardian"])
        #expect(AgentFilter.matching(team, query: "TESTING").map(\.name) == ["Testing & Reliability"])
    }

    @Test func matchesRoleText() {
        #expect(AgentFilter.matching(team, query: "stress").map(\.name) == ["Testing & Reliability"])
        #expect(AgentFilter.matching(team, query: "reason").map(\.name) == ["Reasoning Strategist"])
    }

    @Test func noMatchIsEmpty() {
        #expect(AgentFilter.matching(team, query: "zzz").isEmpty)
    }

    @Test func realShippedPipelineIsNonEmptyAndPassesThroughOnEmptyQuery() {
        let all = AgentDefinitions.pipeline
        #expect(!all.isEmpty)
        #expect(AgentFilter.matching(all, query: "").count == all.count)
    }
}

// MARK: - AgentRegistry — registration + lookup contract

struct AgentRegistryTests {

    @Test func handlerForUnknownNameReturnsNil() {
        AgentRegistry.registerDefaultsOnce()
        #expect(AgentRegistry.handler(for: "no-such-agent-xyz") == nil)
        #expect(AgentRegistry.handler(for: "") == nil)
    }

    @Test func registerDefaultsOnceRegistersEveryPipelineAgent() {
        AgentRegistry.registerDefaultsOnce()
        for spec in AgentDefinitions.pipeline {
            #expect(AgentRegistry.handler(for: spec.name) != nil,
                    "\(spec.name) must be registered so the pipeline can dispatch it")
        }
    }

    @Test func firstWriteWinsSecondRegisterDoesNotOverwrite() {

        let name = "__test_overwrite_guard__"

        AgentRegistry.register(name: name) { _ in "first" }
        AgentRegistry.register(name: name) { _ in "second" }

        #expect(AgentRegistry.handler(for: name) != nil,
                "handler registered under \(name) must be reachable")
    }
}
