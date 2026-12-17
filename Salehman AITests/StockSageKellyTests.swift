import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Fractional Kelly (pure)

struct StockSageKellyTests {

    @Test func portfolioCapPinsBookHeatToTheCeiling() {

        let pc = StockSageKelly.portfolioCap(Array(repeating: 0.20, count: 10), maxPortfolioHeat: 0.30)
        #expect(abs(pc.bookRequestedHeat - 2.0) < 1e-9)
        #expect(abs(pc.scaleApplied - 0.15) < 1e-9)
        #expect(abs((pc.scaledFractions.first ?? 0) - 0.03) < 1e-9)
        #expect(abs(pc.bookHeat - 0.30) < 1e-9)

        let under = StockSageKelly.portfolioCap([0.05, 0.04], maxPortfolioHeat: 0.30)
        #expect(under.scaleApplied == 1 && abs(under.bookHeat - 0.09) < 1e-9)

        #expect(StockSageKelly.portfolioCap([], maxPortfolioHeat: 0.30).bookHeat == 0)
        #expect(StockSageKelly.portfolioCap([0.5], maxPortfolioHeat: 0).bookHeat == 0)
    }

    @Test func inputsFromBacktestStats() {

        let i = StockSageKelly.inputs(winRate: 0.55, avgWinR: 2.0, avgLossR: 1.0)!
        #expect(abs(i.winRate - 0.55) < 1e-9)
        #expect(abs(i.payoffRatio - 2.0) < 1e-9)

        #expect(StockSageKelly.inputs(winRate: 1.0, avgWinR: 2.0, avgLossR: 0) == nil)
        #expect(StockSageKelly.inputs(winRate: 0.0, avgWinR: 0, avgLossR: 1.0) == nil)
    }

    @Test func backtestExposesAvgWinAndLossR() {

        let bt = BacktestResult(trades: 3, wins: 2, winRate: 2.0 / 3, avgR: 1.0, totalR: 3,
                                maxDrawdownR: 1, sharpe: 0.5, avgHoldBars: 5, avgWinR: 2.0, avgLossR: 1.0)
        let i = StockSageKelly.inputs(winRate: bt.winRate, avgWinR: bt.avgWinR, avgLossR: bt.avgLossR)!
        #expect(abs(i.payoffRatio - 2.0) < 1e-9)
    }

    @Test func positiveEdgeGivesFractionalKelly() {

        let k = StockSageKelly.compute(winRate: 0.60, payoffRatio: 2.0, accountSize: 10_000)
        #expect(abs(k.fullKelly - 0.40) < 1e-9)
        #expect(abs(k.halfKelly - 0.20) < 1e-9)
        #expect(abs(k.quarterKelly - 0.10) < 1e-9)
        #expect(abs(k.edge - 0.80) < 1e-9)
        #expect(abs(k.suggestedFraction - 0.20) < 1e-9)
        #expect(abs(k.dollarsToAllocate - 2_000) < 1e-6)
    }

    @Test func noEdgeMeansDoNotBet() {

        let k = StockSageKelly.compute(winRate: 0.50, payoffRatio: 1.0, accountSize: 10_000)
        #expect(k.fullKelly == 0)
        #expect(k.suggestedFraction == 0)
        #expect(k.note.contains("don't bet"))
    }

    @Test func negativeEdgeClampsToZero() {

        let k = StockSageKelly.compute(winRate: 0.40, payoffRatio: 1.0, accountSize: 10_000)
        #expect(k.fullKelly == 0)
        #expect(k.edge < 0)
    }

    @Test func suggestionIsHardCapped() {

        let k = StockSageKelly.compute(winRate: 0.70, payoffRatio: 3.0, accountSize: 10_000)
        #expect(abs(k.fullKelly - 0.60) < 1e-9)
        #expect(k.suggestedFraction == StockSageKelly.maxFraction)
        #expect(k.note.contains("cap"))
    }

    @Test func guardsDegenerateInputs() {

        let k = StockSageKelly.compute(winRate: 2.0, payoffRatio: 0.0, accountSize: -5)
        #expect(k.fullKelly >= 0 && k.fullKelly <= 1)
        #expect(k.dollarsToAllocate >= 0)
    }

    // MARK: - HARDENING_BACKLOG #19: cost/slippage haircut

    @Test func nilCostsReproduceTodaysResultByteForByte() {

        let k = StockSageKelly.compute(winRate: 0.55, payoffRatio: 2.0, accountSize: 10_000)
        #expect(abs(k.halfKelly - 0.1625) < 1e-9)
        #expect(k.costAdjustment == 0)
    }

    @Test func costsHaircutTheSuggestedFraction() {

        let costs = CostProfile(commissionPct: 15, slippagePct: 10, bidAskPct: 5)
        #expect(abs(costs.roundTripR - 0.30) < 1e-9)
        let k = StockSageKelly.compute(winRate: 0.55, payoffRatio: 2.0, accountSize: 10_000, costs: costs)
        #expect(k.costAdjustment == costs.roundTripR)
        #expect(k.halfKelly < 0.1625)
        #expect(abs(k.halfKelly - 0.142647058823529) < 1e-9)
        #expect(k.note.localizedCaseInsensitiveContains("cost"))
    }

    @Test func costsExceedingTheRewardZeroTheSize() {

        let costs = CostProfile(commissionPct: 100, slippagePct: 100, bidAskPct: 0)
        let k = StockSageKelly.compute(winRate: 0.55, payoffRatio: 2.0, accountSize: 10_000, costs: costs)
        #expect(k.fullKelly == 0)
        #expect(k.suggestedFraction == 0)
        #expect(k.dollarsToAllocate == 0)
        #expect(k.note.localizedCaseInsensitiveContains("cost"))
    }

    @Test func zeroAccountSizeYieldsZeroDollars() {
        let k = StockSageKelly.compute(winRate: 0.60, payoffRatio: 2.0, accountSize: 0)
        #expect(abs(k.suggestedFraction - 0.20) < 1e-9)
        #expect(k.dollarsToAllocate == 0.0)
    }
}
