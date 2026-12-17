import Testing
import Foundation
@testable import Salehman_AI

// MARK: - regimeWarningNeeded honesty-disclosure predicate (round-I, 2026-07-09)

struct MarketsRegimeWarningNeededTests {
    typealias M = MarketsView

    @Test func nilRegimeAlwaysWarns() {

        #expect(M.regimeWarningNeeded(regime: nil, isStale: true) == true)
        #expect(M.regimeWarningNeeded(regime: nil, isStale: false) == true)
    }

    @Test func staleRegimeWarnsEvenWhenPresent() {

        let stale = MarketRegime(state: .ranging, riskScore: 0, signals: [], sizingBias: 1.0, caveat: "test")
        #expect(M.regimeWarningNeeded(regime: stale, isStale: true) == true)
    }

    @Test func freshPresentRegimeDoesNotWarn() {

        let fresh = MarketRegime(state: .trendingBull, riskScore: 0.8, signals: [], sizingBias: 1.15, caveat: "test")
        #expect(M.regimeWarningNeeded(regime: fresh, isStale: false) == false)
    }
}
