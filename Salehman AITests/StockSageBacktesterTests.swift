import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Backtester aggregation (pure) — the metrics the owner actually sees.

struct StockSageBacktesterTests {

    private func trade(_ r: Double, hold: Int = 1) -> BacktestTrade {
        BacktestTrade(entryIndex: 0, exitIndex: hold, entry: 100, exit: 100 + r,
                      r: r, outcome: r > 0 ? .target : .stop)
    }

    @Test func tStatGaugesSignificanceAgainstTheT3Bar() {

        let atBar = BacktestResult(trades: 36, wins: 20, winRate: 0.56, avgR: 0.1, totalR: 3.6,
                                   maxDrawdownR: 2, sharpe: 0.5, avgHoldBars: 5)
        #expect(abs(atBar.tStat - 3.0) < 1e-9)
        #expect(atBar.clearsMultipleTestingBar == false)

        let strong = BacktestResult(trades: 100, wins: 60, winRate: 0.6, avgR: 0.2, totalR: 20,
                                    maxDrawdownR: 3, sharpe: 0.4, avgHoldBars: 5)
        #expect(strong.tStat > 3.0 && strong.clearsMultipleTestingBar)
        #expect(strong.significanceVerdict.contains("clears the t>3"))

        let thin = BacktestResult(trades: 10, wins: 8, winRate: 0.8, avgR: 0.5, totalR: 5,
                                  maxDrawdownR: 1, sharpe: 2.0, avgHoldBars: 5)
        #expect(thin.significanceVerdict.contains("not statistically meaningful"))
    }

    @Test func summarizeAggregatesRMultiples() {

        let r = StockSageBacktester.summarize([trade(2), trade(-1), trade(2), trade(-1)])
        #expect(r.trades == 4)
        #expect(r.wins == 2)
        #expect(abs(r.winRate - 0.5) < 1e-9)
        #expect(abs(r.totalR - 2) < 1e-9)
        #expect(abs(r.avgR - 0.5) < 1e-9)
        #expect(abs(r.avgWinR - 2) < 1e-9)
        #expect(abs(r.avgLossR - 1) < 1e-9)
        #expect(abs(r.maxDrawdownR - 1) < 1e-9)
        #expect(abs(r.sharpe - 0.5 / 3.0.squareRoot()) < 1e-9)
        #expect(abs(r.avgHoldBars - 1) < 1e-9)
    }

    @Test func summarizePopulatesDeflatedProbabilisticSharpe() {

        let r = StockSageBacktester.summarize([trade(2), trade(-1), trade(3), trade(-1), trade(2), trade(-1)])
        if let psr = r.probabilisticSharpe { #expect(psr >= 0 && psr <= 1) }
        else { Issue.record("PSR should populate for 6 dispersed trades") }

        #expect(StockSageBacktester.summarize([trade(2), trade(-1)]).probabilisticSharpe == nil)

        #expect(StockSageBacktester.summarize(Array(repeating: trade(1), count: 5)).probabilisticSharpe == nil)

        #expect(BacktestResult.empty.probabilisticSharpe == nil)
    }

    @Test func walkForwardDecayFlagsOverfitEdge() {

        let stable = StockSageBacktester.walkForwardDecay(Array(repeating: trade(1), count: 20))
        #expect(abs(stable.decayRatio - 1) < 1e-9 && !stable.isRedFlag)

        let front = StockSageBacktester.walkForwardDecay((0..<20).map { trade($0 < 14 ? 1 : -1) })
        #expect(front.isAvgR > 0 && front.oosAvgR < 0 && front.decayRatio < 0.5)
        #expect(!front.oosSignificant)
        #expect(!front.isRedFlag)

        let bigOverfit = StockSageBacktester.walkForwardDecay((0..<70).map { trade($0 < 49 ? 1 : -1) })
        #expect(bigOverfit.oosSignificant && bigOverfit.isAvgR > 0 && bigOverfit.decayRatio < 0.5)
        #expect(bigOverfit.isRedFlag)

        let mild = StockSageBacktester.walkForwardDecay((0..<20).map { trade($0 < 14 ? 1 : 0.7) })
        #expect(abs(mild.decayRatio - 0.7) < 1e-9 && !mild.isRedFlag)

        let noEdge = StockSageBacktester.walkForwardDecay(Array(repeating: trade(-1), count: 20))
        #expect(noEdge.decayRatio == 0 && !noEdge.isRedFlag)

        #expect(StockSageBacktester.walkForwardDecay([trade(1)]).decayRatio == 0)
    }

    @Test func summarizeEmptyAndSingleTradeAreSafe() {
        #expect(StockSageBacktester.summarize([]) == BacktestResult.empty)
        let one = StockSageBacktester.summarize([trade(2)])
        #expect(one.trades == 1)
        #expect(one.sharpe == 0)
        #expect(abs(one.avgWinR - 2) < 1e-9)
        #expect(one.avgLossR == 0)
        #expect(abs(one.maxDrawdownR) < 1e-9)
    }

    @Test func significanceThresholdIsTwenty() {
        #expect(!BacktestResult.empty.isSignificant)
        #expect(!StockSageBacktester.summarize(Array(repeating: trade(1), count: 19)).isSignificant)
        #expect(StockSageBacktester.summarize(Array(repeating: trade(1), count: 20)).isSignificant)
    }

    @Test func summarizeExposesWorstTradeAndStdevR() {
        let r = StockSageBacktester.summarize([trade(2.0), trade(-1.05), trade(0.5), trade(-1.10)])
        #expect(abs(r.worstTradeR - (-1.10)) < 1e-9)
        #expect(abs(r.stdevR - 1.475564863591793) < 1e-9)
        #expect(abs(r.sharpe - r.avgR / r.stdevR) < 1e-9)
    }

    @Test func emptySentinelCarriesZeroWorstTradeAndStdev() {
        #expect(BacktestResult.empty.worstTradeR == 0)
        #expect(BacktestResult.empty.stdevR == 0)
    }

    private func history(_ closes: [Double]) -> StockSagePriceHistory {
        StockSagePriceHistory(
            symbol: "X",
            dates: closes.enumerated().map { Date(timeIntervalSince1970: Double($0.offset) * 86_400) },
            opens: closes, highs: closes, lows: closes, closes: closes, volumes: closes.map { _ in 0 })
    }

    @Test func runGuardsInsufficientData() {

        #expect(StockSageBacktester.run(history(Array(repeating: 100.0, count: 10))) == BacktestResult.empty)
    }

    @Test func runOnADowntrendNeverGoesLong() {

        let down = history((0..<260).map { Double(260 - $0) })
        #expect(StockSageBacktester.run(down).trades == 0)
    }

    @Test func trailLevelsRatchetUpAndMatchSuggestAtTheEnd() {
        let closes = (1...60).map(Double.init)
        let highs  = closes.map { $0 + 0.5 }
        let lows   = closes.map { $0 - 0.5 }
        let levels = StockSageBacktester.trailLevels(highs: highs, lows: lows, closes: closes,
                                                     entryIndex: 20, atrMult: 3, period: 14)!
        #expect(levels.count == 39)

        #expect(zip(levels, levels.dropFirst()).allSatisfy { $0 <= $1 })

        let s = StockSageTrailingStop.suggest(highs: highs, lows: lows, closes: closes, multiple: 3, period: 14)!
        #expect(abs(levels.last! - s.level) < 1e-9)

        #expect(StockSageBacktester.trailLevels(highs: highs, lows: lows, closes: closes, entryIndex: 59)!.isEmpty)
        #expect(StockSageBacktester.trailLevels(highs: highs, lows: lows, closes: closes, entryIndex: 60) == nil)
    }

    @Test func trailLevelsSurvivesEarlyEntryWhereATRIsNotYetComputable() {

        let closes = (1...60).map(Double.init)
        let highs  = closes.map { $0 + 0.5 }
        let lows   = closes.map { $0 - 0.5 }
        let levels = StockSageBacktester.trailLevels(highs: highs, lows: lows, closes: closes,
                                                     entryIndex: 2, atrMult: 3, period: 14)
        #expect(levels != nil)
        guard let levels else { return }
        #expect(levels.count == 57)

        #expect(zip(levels, levels.dropFirst()).allSatisfy { $0 <= $1 })

        let s = StockSageTrailingStop.suggest(highs: highs, lows: lows, closes: closes, multiple: 3, period: 14)!
        #expect(abs(levels.last! - s.level) < 1e-9)

        let laterLevels = StockSageBacktester.trailLevels(highs: highs, lows: lows, closes: closes,
                                                          entryIndex: 20, atrMult: 3, period: 14)!
        #expect(abs(levels.last! - laterLevels.last!) < 1e-9)
    }

    @Test func exitModeAllAtTargetIsGoldenMaster() {

        let up = history((0..<260).map { 100.0 + Double($0) })
        #expect(StockSageBacktester.run(up, exitMode: .allAtTarget) == StockSageBacktester.run(up))
        let down = history((0..<260).map { Double(260 - $0) })
        #expect(StockSageBacktester.run(down, exitMode: .allAtTarget) == StockSageBacktester.run(down))
        let costed = StockSageNetEdge.CostAssumption(spreadBps: 30, slippageBps: 20, assetClass: "equity")
        #expect(StockSageBacktester.run(up, costs: costed, exitMode: .allAtTarget) == StockSageBacktester.run(up, costs: costed))
    }

    @Test func simulateExitResolvesEachMode() {
        let opens  = [10.0, 10, 10, 10, 10, 10]
        let highs  = [10.0, 10, 10, 10, 10, 10]
        let lows   = [10.0, 10, 10, 10, 10, 10]
        let closes = [10.0, 10, 11, 12, 13, 14]

        let a = StockSageBacktester.simulateExit(entryIdx: 1, stop: 5, target: 20,
                    opens: opens, highs: highs, lows: lows, closes: closes, n: 6, mode: .allAtTarget)
        #expect(a.outcome == .openAtEnd && a.exitIdx == 5 && a.exitPrice == 14)

        let t = StockSageBacktester.simulateExit(entryIdx: 1, stop: 5, target: 20,
                    opens: opens, highs: highs, lows: lows, closes: closes, n: 6, mode: .timeStop(maxBars: 2))
        #expect(t.outcome == .timeStop && t.exitIdx == 3 && t.exitPrice == 12)

        let lows2 = [10.0, 10, 4, 10, 10, 10]
        let s = StockSageBacktester.simulateExit(entryIdx: 1, stop: 5, target: 20,
                    opens: opens, highs: highs, lows: lows2, closes: closes, n: 6, mode: .timeStop(maxBars: 2))
        #expect(s.outcome == .stop && s.exitIdx == 2 && s.exitPrice == 5)
    }

    @Test func simulateExitFillsAreGapHonest() {

        let gd = StockSageBacktester.simulateExit(entryIdx: 1, stop: 5, target: 20,
                    opens: [10,10,3,10,10,10], highs: [10,10,3,10,10,10],
                    lows: [10,10,2,10,10,10], closes: [10,10,3,12,13,14], n: 6, mode: .allAtTarget)
        #expect(gd.outcome == .stop && gd.exitIdx == 2)
        #expect(gd.exitPrice == 3)
        #expect(gd.exitPrice < 5)

        let tu = StockSageBacktester.simulateExit(entryIdx: 1, stop: 5, target: 20,
                    opens: [10,10,22,10,10,10], highs: [10,10,25,10,10,10],
                    lows: [10,10,21,10,10,10], closes: [10,10,24,10,10,10], n: 6, mode: .allAtTarget)
        #expect(tu.outcome == .target && tu.exitIdx == 2)
        #expect(tu.exitPrice == 20)
    }

    @Test func scaleOutLadderBanksRungsHonestlyAtRestingLevels() {

        let blended = StockSagePartialLadder.levels(entry: 100, stop: 90, target: 120, rungs: 2)!.blendedExitR
        #expect(abs(blended - 1.5) < 1e-9)

        let full = StockSageBacktester.scaleOutLadderExit(entryIdx: 0, entry: 100, stop: 90, target: 120,
            opens: [100,105,112,118], highs: [101,111,121,121], lows: [99,104,111,117], closes: [100,110,120,120], n: 4, rungs: 2)!
        #expect(full.exitIdx == 2 && abs(full.blendedR - 1.5) < 1e-9 && full.outcome == .target)

        let partial = StockSageBacktester.scaleOutLadderExit(entryIdx: 0, entry: 100, stop: 90, target: 120,
            opens: [100,105,108], highs: [101,111,109], lows: [99,104,88], closes: [100,110,90], n: 3, rungs: 2)!
        #expect(partial.outcome == .stop && abs(partial.blendedR - 0.0) < 1e-9)
        #expect(partial.blendedR < blended)

        let gap = StockSageBacktester.scaleOutLadderExit(entryIdx: 0, entry: 100, stop: 90, target: 120,
            opens: [100,105,124], highs: [101,109,125], lows: [99,104,123], closes: [100,108,124], n: 3, rungs: 2)!
        #expect(abs(gap.blendedR - 1.5) < 1e-9 && gap.outcome == .target)
    }

    @Test func chandelierTrailBanksTheGainEarlierThanAllAtTarget() {

        let c = [100.0, 103, 106, 110, 114, 118, 122, 124, 123, 121, 118, 115, 113, 112]
        let h = c.map { $0 + 1 }
        let l = c.map { $0 - 1 }
        let o = c
        let n = c.count
        let all = StockSageBacktester.simulateExit(entryIdx: 3, stop: 90, target: 200,
                    opens: o, highs: h, lows: l, closes: c, n: n, mode: .allAtTarget)
        #expect(all.exitIdx == 13 && all.exitPrice == 112 && all.outcome == .openAtEnd)
        let trail = StockSageBacktester.simulateExit(entryIdx: 3, stop: 90, target: 200,
                    opens: o, highs: h, lows: l, closes: c, n: n, mode: .chandelierTrail(atrMult: 1.5, period: 3))
        #expect(trail.outcome == .stop)
        #expect(trail.exitIdx == 10 && trail.exitPrice == 118)
        #expect(trail.exitIdx < all.exitIdx)
        #expect(trail.exitPrice > all.exitPrice)
    }

    @Test func foldRangesTileThePostWarmupRegion() {
        let r = StockSageBacktester.foldRanges(n: 350, warmup: 50, folds: 3)
        #expect(r.count == 3)
        #expect(r.first?.lowerBound == 50)
        #expect(r.last?.upperBound == 350)
        for (a, b) in zip(r, r.dropFirst()) { #expect(a.upperBound == b.lowerBound) }
        #expect(StockSageBacktester.foldRanges(n: 50, warmup: 50, folds: 3).isEmpty)
    }

    @Test func walkForwardSurfacesRegimeAcrossFolds() {

        let down = history((0..<350).map { Double(350 - $0) })
        let dWF = StockSageBacktester.walkForward(down, warmup: 50, folds: 3)
        #expect(dWF.count == 3)
        #expect(dWF.allSatisfy { $0.trades == 0 })

        let up = history((0..<350).map { 100.0 + 0.0075 * pow(Double($0), 2) })
        let uWF = StockSageBacktester.walkForward(up, warmup: 50, folds: 3)
        #expect(uWF.count == 3)
        #expect(uWF.reduce(0) { $0 + $1.trades } > 0)
        #expect(uWF.allSatisfy { !$0.isSignificant })
    }

    @Test func costsNeverFlatterAndNilIsByteForByte() {

        let up = history((0..<260).map { 100.0 + Double($0) })
        let free = StockSageBacktester.run(up)

        #expect(StockSageBacktester.run(up, costs: nil) == free)

        let wide = StockSageNetEdge.CostAssumption(spreadBps: 50, slippageBps: 50, assetClass: "crypto")
        let costed = StockSageBacktester.run(up, costs: wide)
        #expect(costed.trades == free.trades)
        #expect(costed.totalR <= free.totalR)
        if free.trades > 0 { #expect(costed.totalR < free.totalR) }

        let wider = StockSageNetEdge.CostAssumption(spreadBps: 100, slippageBps: 100, assetClass: "crypto")
        if free.trades > 0 { #expect(StockSageBacktester.run(up, costs: wider).totalR < costed.totalR) }
    }

    @Test func summarizeAdverseGapFillsAtWorseThanStopPrice() {
        let trade = BacktestTrade(entryIndex: 0, exitIndex: 1, entry: 100, exit: 96, r: -4.0/3.0, outcome: .stop)
        let result = StockSageBacktester.summarize([trade])
        #expect(result.trades == 1)
        #expect(abs(result.avgR - (-4.0/3.0)) < 1e-9)
    }

    @Test func summarizerBreakevenTradeExcludedFromWinLossSplit() {
        let trades = [
            BacktestTrade(entryIndex: 0, exitIndex: 1, entry: 100, exit: 101, r: 1, outcome: .target),
            BacktestTrade(entryIndex: 1, exitIndex: 2, entry: 101, exit: 101, r: 0, outcome: .openAtEnd),
            BacktestTrade(entryIndex: 2, exitIndex: 3, entry: 101, exit: 100, r: -1, outcome: .stop)
        ]
        let result = StockSageBacktester.summarize(trades)
        #expect(result.trades == 3)
        #expect(result.wins == 1)
        #expect(abs(result.winRate - 1.0/3.0) < 1e-9)
        #expect(abs(result.totalR) < 1e-9)
        #expect(abs(result.avgWinR - 1) < 1e-9)
        #expect(abs(result.avgLossR - 1) < 1e-9)
        #expect(abs(result.maxDrawdownR - 1) < 1e-9)
    }

    @Test func summarizeMaxDrawdownTracksPeakToTrough() {
        let trades = [
            BacktestTrade(entryIndex: 0, exitIndex: 1, entry: 100, exit: 105, r: 5, outcome: .target),
            BacktestTrade(entryIndex: 1, exitIndex: 2, entry: 105, exit: 103, r: -2, outcome: .stop),
            BacktestTrade(entryIndex: 2, exitIndex: 3, entry: 103, exit: 101, r: -2, outcome: .stop),
            BacktestTrade(entryIndex: 3, exitIndex: 4, entry: 101, exit: 99, r: -2, outcome: .stop)
        ]
        let result = StockSageBacktester.summarize(trades)
        #expect(abs(result.maxDrawdownR - 6) < 1e-9)
    }

    @Test func summarizeComputesAverageHoldBarsCorrectly() {
        let trades = [
            BacktestTrade(entryIndex: 5, exitIndex: 6, entry: 100, exit: 101, r: 1, outcome: .target),
            BacktestTrade(entryIndex: 10, exitIndex: 20, entry: 100, exit: 110, r: 2, outcome: .target)
        ]
        let result = StockSageBacktester.summarize(trades)
        #expect(abs(result.avgHoldBars - 5.5) < 1e-9)
    }
}
