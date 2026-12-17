import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Aggregate (strategy-wide) backtest (pure)

struct StockSageStrategyBacktestTests {

    private func result(trades: Int, wins: Int, totalR: Double, maxDD: Double) -> BacktestResult {
        BacktestResult(trades: trades, wins: wins,
                       winRate: trades > 0 ? Double(wins) / Double(trades) : 0,
                       avgR: trades > 0 ? totalR / Double(trades) : 0,
                       totalR: totalR, maxDrawdownR: maxDD, sharpe: 0, avgHoldBars: 5)
    }

    @Test func momentCorrectedTStatIsHonestVsRaw() {
        func agg(_ rs: [Double]) -> StrategyBacktest {
            let t = rs.map { BacktestTrade(entryIndex: 0, exitIndex: 1, entry: 100, exit: 100, r: $0,
                                           outcome: .target, conviction: 0.5) }
            return StockSageStrategyBacktest.aggregate([], trades: t)
        }

        let edge = Array(repeating: 1.0, count: 60) + Array(repeating: -1.0, count: 40)
        let a = agg(edge)
        #expect(a.tStat > 0)
        #expect(a.momentCorrectedTStat > 0)
        #expect(a.momentCorrectedTStat < a.tStat)

        let b = agg(edge + [-8.0, -8.0])
        #expect(b.momentCorrectedTStat < b.tStat)

        #expect(agg([0.5, -0.5, 0.5]).momentCorrectedTStat == 0)
    }

    @Test func honestSignificanceGatesOnSampleAndFatTails() {
        func bt(trades: Int, t: Double, adj: Double) -> StrategyBacktest {
            StrategyBacktest(symbolsTested: 1, symbolsWithTrades: 1, symbolsProfitable: 1,
                             totalTrades: trades, wins: trades / 2, blendedWinRate: 0.5, avgR: 0.1,
                             totalR: 1, worstDrawdownR: 1, tStat: t, momentCorrectedTStat: adj, caveat: "x")
        }

        let thin = bt(trades: 40, t: 4.0, adj: 4.0)
        #expect(!thin.passesHonestSignificance)
        #expect(thin.significanceVerdict.contains("isn't statistically meaningful"))

        let fat = bt(trades: 200, t: 4.0, adj: 2.5)
        #expect(!fat.passesHonestSignificance)
        #expect(fat.significanceVerdict.contains("does NOT"))

        let solid = bt(trades: 200, t: 4.0, adj: 3.5)
        #expect(solid.passesHonestSignificance)
        #expect(solid.significanceVerdict.contains("clears the t>3"))

        #expect(bt(trades: 200, t: 4.0, adj: 0).passesHonestSignificance)
    }

    @Test func deflatedSharpeSealRequiresMeaningfulSample() {

        func bt(trades: Int, dsr: Double) -> StrategyBacktest {
            StrategyBacktest(symbolsTested: 1, symbolsWithTrades: 1, symbolsProfitable: 1,
                             totalTrades: trades, wins: trades / 2, blendedWinRate: 0.5, avgR: 0.1,
                             totalR: 1, worstDrawdownR: 1,
                             deflatedSharpe: .init(psr: dsr, dsr: dsr, trials: 5), caveat: "x")
        }

        let thin = bt(trades: 50, dsr: 0.99)
        #expect(thin.deflatedSharpe?.passes == true)
        #expect(!thin.isSignificant)
        #expect(!thin.deflatedSharpeShowsPass)

        #expect(bt(trades: 150, dsr: 0.99).deflatedSharpeShowsPass)

        #expect(!bt(trades: 150, dsr: 0.50).deflatedSharpeShowsPass)

        #expect(!StrategyBacktest(symbolsTested: 1, symbolsWithTrades: 1, symbolsProfitable: 1,
                                  totalTrades: 150, wins: 75, blendedWinRate: 0.5, avgR: 0.1,
                                  totalR: 1, worstDrawdownR: 1, caveat: "x").deflatedSharpeShowsPass)
    }

    @Test func pooledTStatFromTrades() {

        #expect(StockSageStrategyBacktest.aggregate([result(trades: 10, wins: 6, totalR: 5, maxDD: 3)]).tStat == 0)

        let trades = (0..<120).map { i in
            BacktestTrade(entryIndex: 0, exitIndex: 1, entry: 100, exit: 100,
                          r: i.isMultiple(of: 3) ? -1.0 : 2.0, outcome: .target)
        }
        let agg = result(trades: 120, wins: 80, totalR: 80, maxDD: 5)
        let s = StockSageStrategyBacktest.aggregate([agg], trades: trades)
        #expect(s.tStat > 0)
        #expect(s.isSignificant)
        #expect(s.significanceVerdict.contains("t ="))

        let flat = (0..<120).map { _ in BacktestTrade(entryIndex: 0, exitIndex: 1, entry: 100, exit: 100, r: 1.0, outcome: .target) }
        #expect(StockSageStrategyBacktest.aggregate([agg], trades: flat).tStat == 0)
    }

    @Test func aggregatesSumsAndRates() {
        let a = result(trades: 10, wins: 6, totalR: 5, maxDD: 3)
        let b = result(trades: 5, wins: 2, totalR: -1, maxDD: 4)
        let c = result(trades: 0, wins: 0, totalR: 0, maxDD: 0)
        let s = StockSageStrategyBacktest.aggregate([a, b, c])
        #expect(s.symbolsTested == 3)
        #expect(s.symbolsWithTrades == 2)
        #expect(s.symbolsProfitable == 1)
        #expect(s.totalTrades == 15)
        #expect(s.wins == 8)
        #expect(abs(s.blendedWinRate - 8.0 / 15.0) < 1e-9)
        #expect(abs(s.totalR - 4) < 1e-9)
        #expect(abs(s.avgR - 4.0 / 15.0) < 1e-9)
        #expect(s.worstDrawdownR == 4)
        #expect(s.isSignificant == false)
    }

    @Test func emptyAggregatesToZero() {
        let s = StockSageStrategyBacktest.aggregate([])
        #expect(s.symbolsTested == 0)
        #expect(s.totalTrades == 0)
        #expect(s.blendedWinRate == 0)
        #expect(s.avgR == 0)
        #expect(s.isSignificant == false)
    }

    @Test func significanceNeedsHundredTrades() {
        let big = result(trades: 120, wins: 60, totalR: 10, maxDD: 8)
        #expect(StockSageStrategyBacktest.aggregate([big]).isSignificant)
    }

    @Test func sampleIsNonTrivialAndUnique() {
        let s = StockSageStrategyBacktest.sampleSymbols
        #expect(s.count >= 15)
        #expect(Set(s).count == s.count)
    }

    // MARK: - Pooled portfolio-proxy drawdown golden vector

    @Test func pooledDrawdownIsChronologicalAndHonestVsPerName() throws {
        let dayA = [1.0, 3.0, 5.0].map { Date(timeIntervalSince1970: $0 * 86_400) }
        let dayB = [2.0, 4.0, 6.0].map { Date(timeIntervalSince1970: $0 * 86_400) }
        func tr(_ r: Double) -> BacktestTrade {
            BacktestTrade(entryIndex: 0, exitIndex: 1, entry: 100, exit: 100, r: r, outcome: .target)
        }

        let trades = [tr(3), tr(-2), tr(-2),  tr(1), tr(-4), tr(2)]

        let dates  = [dayA[0], dayA[1], dayA[2], dayB[0], dayB[1], dayB[2]]

        let rA = BacktestResult(trades: 3, wins: 1,
                                winRate: 1.0/3, avgR: -1.0/3, totalR: -1,
                                maxDrawdownR: 4, sharpe: 0, avgHoldBars: 1)
        let rB = BacktestResult(trades: 3, wins: 2,
                                winRate: 2.0/3, avgR: -1.0/3, totalR: -1,
                                maxDrawdownR: 4, sharpe: 0, avgHoldBars: 1)
        let s = StockSageStrategyBacktest.aggregate([rA, rB], trades: trades, tradeEntryDates: dates)

        #expect(abs(s.pooledDrawdownR - 8.0) < 1e-9,
                "pooledDrawdownR expected 8.0, got \(s.pooledDrawdownR)")

        #expect(abs(s.worstDrawdownR - 4.0) < 1e-9,
                "worstDrawdownR expected 4.0, got \(s.worstDrawdownR)")

        #expect(s.pooledDrawdownR > s.worstDrawdownR,
                "pooled DD (\(s.pooledDrawdownR)) should exceed worst-name DD (\(s.worstDrawdownR))")
    }

    @Test func pooledDrawdownFallbackNoDatesSingleSymbol() {

        func tr(_ r: Double) -> BacktestTrade {
            BacktestTrade(entryIndex: 0, exitIndex: 1, entry: 100, exit: 100, r: r, outcome: .target)
        }
        let trades = [tr(2), tr(-3), tr(1)]
        let r = BacktestResult(trades: 3, wins: 2,
                               winRate: 2.0/3, avgR: 0, totalR: 0,
                               maxDrawdownR: 3, sharpe: 0, avgHoldBars: 1)
        let s = StockSageStrategyBacktest.aggregate([r], trades: trades)
        #expect(abs(s.pooledDrawdownR - 3.0) < 1e-9,
                "fallback pooledDrawdownR expected 3.0, got \(s.pooledDrawdownR)")
        #expect(s.pooledDrawdownR >= 0)
    }

    @Test func aggregateSymbolWithZeroReturnIsNotProfitable() {
        let symbols = [
            BacktestResult(trades: 10, wins: 5, winRate: 0.5, avgR: 0, totalR: 0, maxDrawdownR: 2, sharpe: 0, avgHoldBars: 5),
            BacktestResult(trades: 5, wins: 2, winRate: 0.4, avgR: -0.2, totalR: -1, maxDrawdownR: 3, sharpe: -0.5, avgHoldBars: 4)
        ]
        let s = StockSageStrategyBacktest.aggregate(symbols)
        #expect(s.symbolsTested == 2)
        #expect(s.symbolsWithTrades == 2)
        #expect(s.symbolsProfitable == 0)
        #expect(abs(s.totalR - (-1)) < 1e-9)
    }
}
