import Testing
import Foundation
@testable import Salehman_AI

// MARK: - looksRisky: determinism + actor-safety contract

nonisolated private func _looksRiskyCompileTimeContract() {
    _ = ToolPolicy.CommandRisk.looksRisky("compile-time-only")
}

struct LooksRiskyDelegationTests {

    @Test
    func commandRiskLooksRiskyIsDeterministicAndNonisolated() async {

        for c in ["sudo rm -rf /tmp/x", "ls -la", "git push origin main", "echo hi"] {
            let first = ToolPolicy.CommandRisk.looksRisky(c)
            for _ in 0..<64 { #expect(ToolPolicy.CommandRisk.looksRisky(c) == first) }
        }

        let risky = "sudo rm -rf /"
        let results = await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<32 { group.addTask { ToolPolicy.CommandRisk.looksRisky(risky) } }
            var out: [Bool] = []
            for await r in group { out.append(r) }
            return out
        }
        #expect(results.count == 32)
        #expect(results.allSatisfy { $0 == true })
    }
}
