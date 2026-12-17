import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Rebalance-to-target (pure)

struct StockSageRebalanceTests {
    typealias RB = StockSageRebalance

    private func trade(_ p: RebalancePlan, _ sym: String) -> RebalanceTrade? {
        p.trades.first { $0.symbol == sym }
    }

    @Test func computesDriftTradesOutsideBand() {

        let p = RB.plan(holdings: [("A", 6000), ("B", 4000)], targets: ["A": 0.5, "B": 0.5])!
        #expect(abs(p.totalValue - 10_000) < 1e-9)
        #expect(abs(trade(p, "A")!.deltaValue - (-1000)) < 1e-9)
        #expect(abs(trade(p, "B")!.deltaValue - 1000) < 1e-9)
        #expect(trade(p, "A")!.action == "Sell" && trade(p, "B")!.action == "Buy")
    }

    @Test func noTradeBandSuppressesSmallDrift() {

        let p = RB.plan(holdings: [("A", 6000), ("B", 4000)], targets: ["A": 0.59, "B": 0.41], band: 0.02)!
        #expect(p.trades.isEmpty)
        #expect(p.isBalanced)
    }

    @Test func normalizesTargetsAndSellsUntargetedToZero() {

        let p = RB.plan(holdings: [("A", 5000), ("B", 5000)], targets: ["A": 0.8])!
        #expect(abs(trade(p, "A")!.deltaValue - 5000) < 1e-9)
        #expect(abs(trade(p, "B")!.deltaValue - (-5000)) < 1e-9)
    }

    @Test func equalWeightTargetsSumToOne() {
        let t = RB.equalWeightTargets(["A", "B", "C", "A"])
        #expect(t.count == 3)
        #expect(abs((t["A"] ?? 0) - 1.0 / 3) < 1e-9)
        #expect(abs(t.values.reduce(0, +) - 1) < 1e-9)
    }

    @Test func guardsEmptyOrZero() {
        #expect(RB.plan(holdings: [], targets: ["A": 1]) == nil)
        #expect(RB.plan(holdings: [("A", 1000)], targets: [:]) == nil)
        #expect(RB.plan(holdings: [("A", 0)], targets: ["A": 1]) == nil)
    }

    @Test func driftExactlyAtBandEdge() {

        let atBand = StockSageRebalance.plan(holdings: [("A", 2500), ("B", 7500)],
                                             targets: ["A": 0.5, "B": 0.5], band: 0.25)!
        #expect(atBand.trades.isEmpty)
        let aboveBand = StockSageRebalance.plan(holdings: [("A", 2400), ("B", 7600)],
                                                targets: ["A": 0.5, "B": 0.5], band: 0.25)!
        #expect(!aboveBand.trades.isEmpty)
    }

    @Test func nonFiniteHoldingIsExcludedRatherThanPoisoningEveryOtherPositionsRecommendation() {

        let p = RB.plan(holdings: [("A", .infinity), ("B", 6000), ("C", 4000)],
                        targets: ["B": 0.5, "C": 0.5])!
        #expect(p.totalValue.isFinite)
        #expect(abs(p.totalValue - 10_000) < 1e-9)
        #expect(trade(p, "A") == nil)
        for t in p.trades { #expect(t.deltaValue.isFinite) }
    }

    @Test func nonFiniteTargetIsTreatedAsZeroRatherThanCorruptingNormalization() {

        let p = RB.plan(holdings: [("A", 5000), ("B", 5000)], targets: ["A": .nan, "B": 1.0])!
        #expect(abs(trade(p, "A")!.deltaValue - (-5000)) < 1e-9)
        #expect(abs(trade(p, "B")!.deltaValue - 5000) < 1e-9)
    }

    @Test func allNonFiniteHoldingsReturnNilRatherThanACrashOrGarbageOutput() {
        #expect(RB.plan(holdings: [("A", .infinity), ("B", .nan)], targets: ["A": 1]) == nil)
    }
}
