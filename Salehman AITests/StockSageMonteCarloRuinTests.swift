import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Monte-Carlo ruin / drawdown distribution (seeded, deterministic)

struct StockSageMonteCarloRuinTests {

    private func tr(_ exit: Double) -> TradeRecord {
        TradeRecord(symbol: "X", side: .long, entry: 100, stop: 90, target: nil,
                    shares: 10, openedAt: Date(timeIntervalSince1970: 0),
                    exitPrice: exit, closedAt: Date(timeIntervalSince1970: 100))
    }

    @Test func ruinDistributionIsHonestAndDeterministic() {

        #expect(StockSageMonteCarloRuin.simulate([tr(90)], riskFraction: 0.1, minTrades: 20) == nil)

        let losers = Array(repeating: tr(90), count: 20)
        #expect(StockSageMonteCarloRuin.simulate(losers, riskFraction: 0.10, sims: 2000)?.pRuin == 1.0)

        let winners = Array(repeating: tr(105), count: 20)
        #expect(StockSageMonteCarloRuin.simulate(winners, riskFraction: 0.10, sims: 2000)?.pRuin == 0.0)

        let mix = (0..<24).map { tr($0 % 2 == 0 ? 110 : 90) }
        let a = StockSageMonteCarloRuin.simulate(mix, riskFraction: 0.02, sims: 1500, seed: 42)
        let b = StockSageMonteCarloRuin.simulate(mix, riskFraction: 0.02, sims: 1500, seed: 42)
        #expect(a == b)

        let hi = StockSageMonteCarloRuin.simulate(mix, riskFraction: 0.10, sims: 1500, seed: 42)
        #expect((hi?.pRuin ?? 0) >= (a?.pRuin ?? 0))
        if let a { #expect(a.p95MaxDD >= a.medianMaxDD) }

        #expect(StockSageMonteCarloRuin.caveat.lowercased().contains("independent"))
    }

    @Test func degenerateMinTradesZeroReturnsNilInsteadOfTrapping() {

        #expect(StockSageMonteCarloRuin.simulate([], riskFraction: 0.1, minTrades: 0) == nil)
        #expect(StockSageMonteCarloRuin.simulate([], riskFraction: 0.1, minTrades: -5) == nil)

        #expect(StockSageMonteCarloRuin.simulate([tr(110)], riskFraction: 0.1, sims: 100, minTrades: 1) != nil)
    }
}
