import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Engine boundary sweep (hardening #5)

struct StockSageBoundaryTests {

    @Test func kellyEdgeAtPayoffOne() {

        let k = StockSageKelly.compute(winRate: 0.70, payoffRatio: 1.0, accountSize: 10_000)
        #expect(abs(k.edge - 0.40) < 1e-9)
        #expect(abs(k.fullKelly - 0.40) < 1e-9)
        #expect(abs(k.suggestedFraction - 0.20) < 1e-9)
    }

    @Test func rewardRiskQualityBoundaries() {

        func q(_ target: Double) -> RewardRisk.Quality? {
            StockSageRewardRisk.assess(entry: 100, stop: 90, target: target)?.quality
        }
        #expect(q(125) == .strong)
        #expect(q(124) == .fair)
        #expect(q(115) == .fair)
        #expect(q(114) == .poor)
        #expect(StockSageRewardRisk.assess(entry: 100, stop: 100, target: 110) == nil)
    }

    @Test func rewardRiskNoteFormatIsStableAndLabeledGross() {
        let rr = StockSageRewardRisk.assess(entry: 100, stop: 90, target: 130)!
        #expect(rr.note == "R:R 3.0 gross — Strong; needs a >25.0% win-rate just to break even.")
    }

    @Test func riskOfRuinBoundaries() {

        let s = StockSageRiskOfRuin.scenario(losses: 1, fraction: 0.99)!
        #expect(abs(s.drawdownPct - 0.99) < 1e-9)
        #expect(s.isSteep)
        #expect(StockSageRiskOfRuin.scenario(losses: 5, fraction: 1.0) == nil)
        #expect(StockSageRiskOfRuin.scenario(losses: 0, fraction: 0.01) == nil)
    }

    @Test func rMultipleExactAndUndefined() {
        let t = TradeRecord(symbol: "X", side: .long, entry: 100, stop: 90, target: nil, shares: 1,
                            openedAt: Date(timeIntervalSince1970: 0), exitPrice: nil, closedAt: nil)
        #expect(abs((t.rMultiple(at: 110) ?? 0) - 1.0) < 1e-9)
        let noRisk = TradeRecord(symbol: "X", side: .long, entry: 100, stop: 100, target: nil, shares: 1,
                                 openedAt: Date(timeIntervalSince1970: 0), exitPrice: nil, closedAt: nil)
        #expect(noRisk.rMultiple(at: 110) == nil)
    }

    @Test func netEdgeCostEqualsReward() {

        let e = StockSageNetEdge.evaluate(entry: 100, stop: 90, target: 101, spreadBps: 100, slippageBps: 0)!
        #expect(abs(e.costPerShare - 1.0) < 1e-9)
        #expect(abs(e.netRR - 0.0) < 1e-9)
    }

    @Test func positionSizerTinyAccountZeroShares() {

        let ps = StockSagePositionSizer.size(account: 100, riskFraction: 0.01, entry: 100, stop: 90)!
        #expect(ps.shares == 0 && ps.dollarsAtRisk == 0)
        #expect(StockSagePositionSizer.size(account: 100, riskFraction: 0.01, entry: 100, stop: 100) == nil)
    }

    @Test func currencyAndRebalanceZeroGuards() {
        #expect(StockSageCurrency.breakdown(holdings: [(0, "USD")], ratesToBase: [:], base: "USD") == nil)
        #expect(StockSageRebalance.plan(holdings: [("A", 0)], targets: ["A": 1]) == nil)
    }
}
