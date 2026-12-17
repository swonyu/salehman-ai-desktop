import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Market regime gauge (pure)

struct StockSageRegimeTests {

    @Test func calmUptrendWithBroadStrengthIsRiskOnBull() {
        let r = StockSageRegime.assess(
            indexCloses: (1...250).map(Double.init),
            vix: 15,
            breadthAbove200: 0.80)
        #expect(r.state == .trendingBull)
        #expect(r.riskScore > 0.4)
        #expect(r.sizingBias > 1.0)
    }

    @Test func highVixForcesCrisisAndHardCutSizing() {
        let r = StockSageRegime.assess(
            indexCloses: (1...250).map(Double.init),
            vix: 50,
            breadthAbove200: 0.80)
        #expect(r.state == .crisis)
        #expect(r.sizingBias == 0.25)
    }

    @Test func downtrendWeakBreadthIsRiskOffBear() {
        let r = StockSageRegime.assess(
            indexCloses: (1...250).reversed().map(Double.init),
            vix: 30,
            breadthAbove200: 0.20)
        #expect(r.state == .trendingBear)
        #expect(r.riskScore < 0)
        #expect(r.sizingBias < 0.75)
    }

    @Test func emptyInputsDegradeToNeutralWithoutCrashing() {
        let r = StockSageRegime.assess(indexCloses: [], vix: nil, breadthAbove200: nil)
        #expect(r.state == .ranging)
        #expect(r.riskScore == 0)
        #expect(r.signals.isEmpty)
    }

    @Test func regimeAdjustedWeightAppliesBiasAndCap() {
        #expect(abs(StockSageRegime.adjustedWeight(base: 0.10, bias: 1.20, cap: 0.20) - 0.12) < 1e-9)
        #expect(abs(StockSageRegime.adjustedWeight(base: 0.15, bias: 0.25, cap: 0.20) - 0.0375) < 1e-9)
        #expect(StockSageRegime.adjustedWeight(base: 0.30, bias: 1.20, cap: 0.20) == 0.20)
        #expect(StockSageRegime.adjustedWeight(base: 0, bias: 1.20, cap: 0.20) == 0)
    }

    private func history(_ closes: [Double]) -> StockSagePriceHistory {
        StockSagePriceHistory(
            symbol: "X",
            dates: closes.enumerated().map { Date(timeIntervalSince1970: Double($0.offset) * 86_400) },
            opens: closes, highs: closes, lows: closes, closes: closes, volumes: closes.map { _ in 0 })
    }

    @Test func breadthExcludesNamesWithoutA200DMA() {
        let up = history((1...250).map(Double.init))
        let down = history((1...250).reversed().map(Double.init))
        let short = history((1...50).map(Double.init))
        #expect(StockSageRegime.breadth([up, down, short]) == 0.5)
        #expect(StockSageRegime.breadth([short]) == nil)
        #expect(StockSageRegime.breadth([]) == nil)
    }

    @Test func zeroBiasSilentlyZerosPosition() {
        #expect(StockSageRegime.adjustedWeight(base: 0.10, bias: 0.0, cap: 0.20) == 0.0)
    }

    @Test func sizingBiasBandClampsAtExactBounds() {

        let bear = StockSageRegime.assess(
            indexCloses: (1...250).reversed().map(Double.init),
            vix: 30, breadthAbove200: 0.20)
        #expect(bear.state == .trendingBear)
        #expect(abs(bear.sizingBias - 0.40) < 1e-9)

        let bull = StockSageRegime.assess(
            indexCloses: (1...250).map(Double.init),
            vix: 15, breadthAbove200: 0.80)
        #expect(bull.state == .trendingBull)
        #expect(abs(bull.sizingBias - 1.175) < 1e-9)
        #expect(bull.sizingBias < 1.25)
    }
}
