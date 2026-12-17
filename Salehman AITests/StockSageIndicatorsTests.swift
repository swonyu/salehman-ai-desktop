import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Technical indicators (pure) — the foundation every signal rests on.

struct StockSageIndicatorsTests {
    typealias I = StockSageIndicators

    @Test func smaAveragesLastPeriod() {
        #expect(I.sma([1, 2, 3, 4, 5], period: 3)! == 4)
        #expect(I.sma([1, 2], period: 3) == nil)
        #expect(I.sma([], period: 1) == nil)
    }

    @Test func emaSeedsWithSMAThenSmooths() {

        let s = I.emaSeries([1, 2, 3, 4], period: 2)
        #expect(s.count == 3)
        #expect(abs(s[0] - 1.5) < 1e-9)
        #expect(abs(s[1] - 2.5) < 1e-9)
        #expect(abs(s[2] - 3.5) < 1e-9)
        #expect(abs(I.ema([1, 2, 3, 4], period: 2)! - 3.5) < 1e-9)
        #expect(I.ema([1], period: 2) == nil)
    }

    @Test func rsiHitsExtremesAndMidpoint() {
        #expect(abs(I.rsi([1, 2, 3, 4], period: 2)! - 100) < 1e-9)
        #expect(abs(I.rsi([5, 4, 3, 2], period: 2)! - 0) < 1e-9)
        #expect(abs(I.rsi([5, 5, 5, 5], period: 2)! - 50) < 1e-9)
        #expect(I.rsi([1, 2], period: 2) == nil)
    }

    @Test func atrIsWilderTrueRange() {

        let atr = I.atr(highs: [10, 12, 11], lows: [8, 9, 9], closes: [9, 11, 10], period: 2)!
        #expect(abs(atr - 2.5) < 1e-9)
        #expect(I.atr(highs: [1, 2], lows: [0, 1], closes: [1, 1], period: 2) == nil)
    }

    @Test func efficiencyRatioCleanTrendVsChop() {
        #expect(abs(I.efficiencyRatio([1, 2, 3, 4, 5], period: 4)! - 1) < 1e-9)
        #expect(abs(I.efficiencyRatio([1, 2, 1, 2, 1], period: 4)! - 0) < 1e-9)
    }

    @Test func returnOverPeriodIsPercent() {
        #expect(abs(I.returnOverPeriod([100, 105, 110], period: 2)! - 10) < 1e-9)
        #expect(I.returnOverPeriod([100, 110], period: 2) == nil)
    }

    @Test func annualizedVolatilityFromLogReturns() {

        let v = I.annualizedVolatility([100, 110, 100])!
        let expected = (2 * pow(log(1.1), 2)).squareRoot() * Double(252).squareRoot()
        #expect(abs(v - expected) < 1e-9)
        #expect(I.annualizedVolatility([100, 110]) == nil)
    }

    @Test func macdHistogramIsMacdMinusSignalAndGuardsShortData() {
        #expect(I.macd(Array(repeating: 1.0, count: 34)) == nil)
        let closes = (0..<60).map { 100.0 + Double($0) }
        let m = I.macd(closes)!
        #expect(abs(m.histogram - (m.macd - m.signal)) < 1e-9)
    }

    @Test func volumeConfirmationComparesRecentToPriorRealVolume() {
        let closes = (0..<25).map { Double($0) }

        let surge = Array(repeating: 100.0, count: 22) + Array(repeating: 200.0, count: 3)
        let up = I.volumeConfirmation(closes: closes, volumes: surge)!
        #expect(abs(up.ratio - 2.0) < 1e-9)
        #expect(up.confirmed)

        let fade = Array(repeating: 100.0, count: 22) + Array(repeating: 50.0, count: 3)
        let down = I.volumeConfirmation(closes: closes, volumes: fade)!
        #expect(abs(down.ratio - 0.5) < 1e-9)
        #expect(!down.confirmed)

        #expect(I.volumeConfirmation(closes: closes, volumes: Array(repeating: 0.0, count: 25)) == nil)

        #expect(I.volumeConfirmation(closes: closes, volumes: Array(repeating: 1.0, count: 24)) == nil)
        #expect(I.volumeConfirmation(closes: Array(closes.prefix(10)),
                                     volumes: Array(repeating: 1.0, count: 10)) == nil)
    }

    @Test func relativeStrengthIsSymbolReturnMinusBenchmark() {

        #expect(abs(I.relativeStrength(symbolCloses: [100, 130], benchmarkCloses: [100, 110], period: 1)! - 20) < 1e-9)

        #expect(I.relativeStrength(symbolCloses: [100, 110], benchmarkCloses: [100, 130], period: 1)! < 0)

        #expect(I.relativeStrength(symbolCloses: [100, 130], benchmarkCloses: [100], period: 1) == nil)
        #expect(I.relativeStrength(symbolCloses: [100], benchmarkCloses: [100, 110], period: 1) == nil)
    }

    @Test func volAdjustedMomentumPrefersTheCalmerClimber() {
        let closes = (1...200).map(Double.init)

        let calm  = I.volAdjustedMomentum(closes: closes, highs: closes.map { $0 + 0.5 }, lows: closes.map { $0 - 0.5 })!
        let jumpy = I.volAdjustedMomentum(closes: closes, highs: closes.map { $0 + 5 },   lows: closes.map { $0 - 5 })!
        #expect(calm > 0 && jumpy > 0)
        #expect(calm > jumpy)

        let short = (1...10).map(Double.init)
        #expect(I.volAdjustedMomentum(closes: short, highs: short, lows: short) == nil)
        let flat = Array(repeating: 100.0, count: 200)
        #expect(I.volAdjustedMomentum(closes: flat, highs: flat, lows: flat) == nil)
    }

    @Test func timeSeriesMomentumSkipsTheRecentWindow() {
        let up = (1...30).map(Double.init)
        #expect((I.timeSeriesMomentum(up, lookback: 20, skipRecent: 5) ?? -1) > 0)
        let down = (1...30).reversed().map(Double.init)
        #expect((I.timeSeriesMomentum(down, lookback: 20, skipRecent: 5) ?? 1) < 0)

        let c = (1...25).map(Double.init) + [24.0, 22, 20, 18, 16]
        #expect(abs((I.timeSeriesMomentum(c, lookback: 20, skipRecent: 5) ?? 0) - 150) < 1e-9)
        #expect(I.trendOK(c, lookback: 20, skipRecent: 5) == true)
        #expect(I.trendOK(down, lookback: 20, skipRecent: 5) == false)
        #expect(I.timeSeriesMomentum(up, lookback: 40, skipRecent: 5) == nil)
    }

    @Test func donchianChannelAndLookAheadFreeBreakout() {
        let highs = (1...30).map(Double.init)
        let lows  = highs.map { $0 - 0.5 }
        let ch = I.donchian(highs: highs, lows: lows, period: 20)!
        #expect(ch.upper == 30)
        #expect(ch.lower == 10.5)
        #expect(I.donchian(highs: Array(highs.prefix(10)), lows: Array(lows.prefix(10)), period: 20) == nil)

        let prior = I.donchian(highs: Array(highs.prefix(30)), lows: Array(lows.prefix(30)), period: 20)!
        #expect(I.isBreakout(price: 31, channel: prior))
        #expect(!I.isBreakout(price: 29, channel: prior))
        #expect(!I.isBreakout(price: 30, channel: prior))
    }

    @Test func returnOverPeriodRejectsZeroPastPrice() {
        #expect(StockSageIndicators.returnOverPeriod([0, 100, 110], period: 2) == nil)
    }

    @Test func macdRejectsFastNotLessThanSlow() {
        let closes = (0..<60).map { 100.0 + Double($0) }
        #expect(StockSageIndicators.macd(closes, fast: 26, slow: 12) == nil)
        #expect(StockSageIndicators.macd(closes, fast: 12, slow: 12) == nil)
    }

    @Test func efficiencyRatioFlatPriceReturnsZero() {
        #expect(StockSageIndicators.efficiencyRatio([5.0, 5.0, 5.0, 5.0, 5.0], period: 3)! == 0.0)
    }

    @Test func emaSeriesRejectsPeriodZero() {
        #expect(StockSageIndicators.emaSeries([1, 2, 3], period: 0) == [])
    }

    @Test func rsiRejectsPeriodZero() {
        #expect(StockSageIndicators.rsi([1, 2, 3], period: 0) == nil)
    }

    @Test func atrRejectsPeriodZero() {
        #expect(StockSageIndicators.atr(highs: [10, 12, 11], lows: [8, 9, 9], closes: [9, 11, 10], period: 0) == nil)
    }

    @Test func efficiencyRatioRejectsPeriodZero() {
        #expect(StockSageIndicators.efficiencyRatio([1, 2, 3], period: 0) == nil)
    }

    @Test func returnOverPeriodRejectsPeriodZero() {
        #expect(StockSageIndicators.returnOverPeriod([100, 110], period: 0) == nil)
    }

    @Test func annualizedVolatilitySkipsZeroPrice() {
        #expect(StockSageIndicators.annualizedVolatility([100.0, 0, 110.0]) == nil)
        #expect(StockSageIndicators.annualizedVolatility([100.0, 100.0, 110.0]) != nil)
    }

    @Test func annualizedVolatilitySkipsInteriorBadTickInsteadOfNaN() {

        let v = StockSageIndicators.annualizedVolatility([100.0, 100.0, 0.0, 100.0])
        #expect(v == nil)
        if let v { #expect(!v.isNaN) }

        let vNegative = StockSageIndicators.annualizedVolatility([100.0, 100.0, -50.0, 100.0])
        #expect(vNegative == nil)
        if let vNegative { #expect(!vNegative.isNaN) }
    }

    // MARK: - RANKING_BACKLOG #12 (reframed, pure observer): timeframeConfluence

    private func up300() -> [Double] { (0..<300).map { 50.0 + 0.0153 * pow(Double($0), 2) } }

    private func down300() -> [Double] { (0..<300).map { 5000.0 - 0.05 * pow(Double($0), 2) } }

    @Test func allThreeLegsAlignedUpReportsAligned() {

        let tf = I.timeframeConfluence(closes: up300(), dailyDirection: 1)
        #expect(tf != nil)
        #expect(tf!.aligned)
        #expect(tf!.direction == 1)
        #expect(tf!.long == 1)
        #expect(tf!.short == 1)
    }

    @Test func allThreeLegsAlignedDownReportsAligned() {

        let tf = I.timeframeConfluence(closes: down300(), dailyDirection: -1)
        #expect(tf != nil)
        #expect(tf!.aligned)
        #expect(tf!.direction == -1)
        #expect(tf!.long == -1)
        #expect(tf!.short == -1)
    }

    @Test func dailyDirectionDisagreeingWithBothRealLegsIsNeverAligned() {

        let tf = I.timeframeConfluence(closes: up300(), dailyDirection: -1)
        #expect(tf != nil)
        #expect(!tf!.aligned)
        #expect(tf!.direction == 0)
        #expect(tf!.long == 1)
    }

    @Test func genuineLongVsShortDisagreementIsNeverAligned() {

        let base = (0..<280).map { 50.0 + 0.0153 * pow(Double($0), 2) }
        let last = base.last!
        let decline = (1...21).map { last - (last * 0.12) * (Double($0) / 21) }
        let tf = I.timeframeConfluence(closes: base + decline, dailyDirection: 1)
        #expect(tf != nil)
        #expect(tf!.long == 1)
        #expect(tf!.short == -1)
        #expect(!tf!.aligned)
    }

    @Test func trendOKAndTwoHundredDMADisagreementReturnsNilNotAGuess() {

        let base = (0..<280).map { 50.0 + 0.0153 * pow(Double($0), 2) }
        let last = base.last!
        let crash = (1...21).map { last - (last * 0.5) * (Double($0) / 21) }
        #expect(I.timeframeConfluence(closes: base + crash, dailyDirection: 1) == nil)
    }

    @Test func shortHistoryReturnsNilNeverFalseAlignment() {

        #expect(I.timeframeConfluence(closes: Array(up300().prefix(250)), dailyDirection: 1) == nil)
    }

    @Test func flatShortLegWithinNeutralBandIsNotAligned() {

        var closes = up300()
        let pinned = closes[closes.count - 22]
        for i in (closes.count - 22)..<closes.count { closes[i] = pinned }
        let tf = I.timeframeConfluence(closes: closes, dailyDirection: 1)
        #expect(tf != nil)
        #expect(!tf!.aligned)
        #expect(tf!.short == nil)
    }

    @Test func zeroDailyDirectionIsNeverAligned() {

        let tf = I.timeframeConfluence(closes: up300(), dailyDirection: 0)
        #expect(tf != nil)
        #expect(!tf!.aligned)
        #expect(tf!.direction == 0)
    }

    @Test func customNeutralBandIsHonored() {

        let tf = I.timeframeConfluence(closes: up300(), dailyDirection: 1, neutralBandPct: 20.0)
        #expect(tf != nil)
        #expect(!tf!.aligned)
        #expect(tf!.short == nil)
    }
}
