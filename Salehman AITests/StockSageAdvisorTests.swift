import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Technical indicators (pure, known-value)

enum TrendFixtures {
    /// Accelerating uptrend of `n` bars from ~`base` (convex up → MACD genuinely bullish).
    static func up(_ n: Int, base: Double = 50, k: Double = 0.0153) -> [Double] {
        (0..<n).map { base + k * pow(Double($0), 2) }
    }
    /// Accelerating downtrend of `n` bars from ~`top` (convex down → MACD genuinely bearish).
    static func down(_ n: Int, top: Double = 1000, k: Double = 0.0153) -> [Double] {
        (0..<n).map { top - k * pow(Double($0), 2) }
    }
}

struct StockSageAdvisorStopTargetTests {
    typealias A = StockSageAdvisor

    @Test func stopTargetIsSymmetricForLongsAndShorts() {

        let long = A.stopTarget(action: .strongBuy, price: 100, atr: 5)
        #expect(long.stop == 90 && long.target == 120)

        let short = A.stopTarget(action: .sell, price: 100, atr: 5)
        #expect(short.stop == 110 && short.target == 80)

        #expect(A.stopTarget(action: .buy, price: 100, atr: nil).stop == 92)
        #expect(A.stopTarget(action: .reduce, price: 100, atr: nil).stop == 108)

        #expect(A.stopTarget(action: .hold, price: 100, atr: 5).stop == nil)
        #expect(A.stopTarget(action: .avoid, price: 100, atr: 5).target == nil)
    }

    @Test func ownDowntrendVetoesALongScore() {

        let vShape: [Double] = (0..<260).map { (i: Int) -> Double in
            let x = Double(i)
            if i <= 244 { return 300.0 - x * (220.0 / 244.0) }
            return 80.0 + Double(i - 244) * (170.0 / 15.0)
        }
        #expect(StockSageIndicators.trendOK(vShape) == false,
                "trendOK must be false on vShape (244-bar decline dominates the 12-1 window)")

        let vAdvice = StockSageAdvisor.advise(closes: vShape)
        #expect(!vAdvice.rationale.contains { $0.contains("12-1 downtrend") },
                "ITER3: binary veto string must be absent — got rationale: \(vAdvice.rationale)")

        #expect(vAdvice.action != .sell && vAdvice.action != .avoid,
                "vShape with strong recovery should not produce a sell/avoid — got \(vAdvice.action.rawValue)")

        let up = (1...260).map(Double.init)
        #expect(!StockSageAdvisor.advise(closes: up).rationale.contains { $0.contains("12-1 downtrend") },
                "clean uptrend must not mention 12-1 downtrend")
    }

    @Test func oversoldBounceRequiresAnIntactUptrend() {

        #expect(StockSageAdvisor.oversoldBounceIsBuyable((1...260).map(Double.init)))
        #expect(!StockSageAdvisor.oversoldBounceIsBuyable((1...260).reversed().map(Double.init)))
        #expect(StockSageAdvisor.oversoldBounceIsBuyable((1...60).map(Double.init)))
    }

    @Test func stopWidthScalesWithRealizedVolatility() {

        #expect(A.stopTarget(action: .buy, price: 100, atr: 5).stop == 90)
        #expect(A.stopTarget(action: .buy, price: 100, atr: nil).stop == 92)

        #expect(A.stopTarget(action: .buy, price: 100, atr: 5, realizedVol: 0.80).stop == 87.5)
        #expect(A.stopTarget(action: .buy, price: 100, atr: 5, realizedVol: 0.50).stop == 90.0)
        #expect(A.stopTarget(action: .buy, price: 100, atr: 5, realizedVol: 0.30).stop == 92.5)

        #expect(A.stopTarget(action: .buy, price: 100, atr: nil, realizedVol: 0.75).stop == 88)
        #expect(A.stopTarget(action: .buy, price: 100, atr: nil, realizedVol: 0.20).stop == 92)

        #expect(A.stopTarget(action: .buy, price: 10, atr: 8, realizedVol: 0.75).stop == nil)
        #expect(A.stopTarget(action: .buy, price: 10, atr: 8, realizedVol: 0.75).target == nil)

        #expect(A.stopMultiple(forVol: nil) == 2.0)
        #expect(A.stopMultiple(forVol: 0.70) == 2.5)
        #expect(A.stopMultiple(forVol: 0.40) == 2.0)
        #expect(A.stopMultiple(forVol: 0.39) == 1.5)
    }

    @Test func stopMultipleNonFiniteVolFallsBackToTheNeutralDefault() {

        #expect(A.stopMultiple(forVol: .nan) == 2.0)
        #expect(A.stopMultiple(forVol: .infinity) == 2.0)
        #expect(A.stopMultiple(forVol: -.infinity) == 2.0)
    }
}

struct StockSageIndicatorTests {

    @Test func smaAveragesTheWindow() {
        #expect(StockSageIndicators.sma([1, 2, 3, 4, 5], period: 5) == 3)
        #expect(StockSageIndicators.sma([2, 4, 6], period: 2) == 5)
        #expect(StockSageIndicators.sma([1, 2], period: 5) == nil)
    }

    @Test func emaOfConstantIsThatConstant() {
        #expect(StockSageIndicators.ema([7, 7, 7, 7, 7], period: 3) == 7)
    }

    @Test func rsiExtremes() {
        let up = (1...20).map(Double.init)
        let down = (1...20).reversed().map(Double.init)
        #expect(StockSageIndicators.rsi(up) == 100)
        #expect(StockSageIndicators.rsi(down) == 0)
    }

    @Test func macdOfConstantIsZero() {
        let flat = Array(repeating: 5.0, count: 40)
        let m = StockSageIndicators.macd(flat)
        #expect(m == StockSageIndicators.MACDValue(macd: 0, signal: 0, histogram: 0))
    }

    @Test func atrOfConstantRange() {

        let highs = Array(repeating: 11.0, count: 6)
        let lows  = Array(repeating: 9.0, count: 6)
        let closes = Array(repeating: 10.0, count: 6)
        #expect(StockSageIndicators.atr(highs: highs, lows: lows, closes: closes, period: 3) == 2)
    }

    @Test func efficiencyRatioTrendVsChop() {
        let trend = (1...6).map(Double.init)
        let chop: [Double] = [1, 2, 1, 2, 1, 2]
        #expect(StockSageIndicators.efficiencyRatio(trend, period: 5) == 1)
        #expect(abs((StockSageIndicators.efficiencyRatio(chop, period: 5) ?? -1) - 0.2) < 1e-9)
    }

    @Test func volatilityOfConstantIsZero() {
        #expect(StockSageIndicators.annualizedVolatility(Array(repeating: 100.0, count: 10)) == 0)
    }

    @Test func returnOverPeriodComputes() {
        #expect(StockSageIndicators.returnOverPeriod([10, 11, 12], period: 2) == 20)
    }

    @Test func indicatorsGuardInsufficientOrMalformedInput() {
        #expect(StockSageIndicators.sma([1, 2], period: 5) == nil)
        #expect(StockSageIndicators.sma([1, 2, 3], period: 0) == nil)
        #expect(StockSageIndicators.rsi([1, 2, 3]) == nil)
        #expect(StockSageIndicators.rsi((1...14).map(Double.init)) == nil)
        #expect(StockSageIndicators.macd((1...34).map(Double.init)) == nil)
        #expect(StockSageIndicators.macd((1...40).map(Double.init)) != nil)

        let n20 = Array(repeating: 1.0, count: 20)
        let n19 = Array(repeating: 1.0, count: 19)
        #expect(StockSageIndicators.atr(highs: n19, lows: n20, closes: n20) == nil)
        #expect(StockSageIndicators.efficiencyRatio([1, 2, 3], period: 20) == nil)
        #expect(StockSageIndicators.annualizedVolatility([1]) == nil)
        #expect(StockSageIndicators.returnOverPeriod([1, 2], period: 5) == nil)
    }
}

// MARK: - Advisor (what / when / how much / when-to-sell)

struct StockSageAdvisorTests {

    @Test func shortHistoryHoldsWithNoSize() {
        let a = StockSageAdvisor.advise(closes: [1, 2, 3])
        #expect(a.action == .hold)
        #expect(a.conviction == 0)
        #expect(a.suggestedWeight == 0)
        #expect(a.stopPrice == nil)
    }

    @Test func cleanUptrendIsABuyWithStopTargetAndSize() {
        let closes = TrendFixtures.up(250)
        let price = closes.last!
        let a = StockSageAdvisor.advise(closes: closes)
        #expect(a.action == .strongBuy)
        #expect(a.conviction > 0.5)
        #expect(a.regime == .bullTrend)
        #expect(a.suggestedWeight > 0)
        if let stop = a.stopPrice, let target = a.targetPrice {
            #expect(stop < price)
            #expect(target > price)
        } else {
            Issue.record("uptrend should produce a stop and target")
        }
    }

    @Test func rangeRegimeDoesNotEmitATrendFollowingStrongBuy() {

        let rise = (0..<230).map { 50.0 + Double($0) * (125.0 / 229) }
        let tail = (0..<20).map { $0 % 2 == 0 ? 170.0 : 178.0 }
        let a = StockSageAdvisor.advise(closes: rise + tail)
        #expect(a.regime == .range)
        #expect(a.action == .avoid)
        #expect(a.stopPrice == nil)
        #expect(a.suggestedWeight == 0)
    }

    @Test func cleanDowntrendIsASellShortSetup() {

        let closes = (0..<250).map { 200.0 - Double($0) * 0.602 }
        let price = closes.last!
        let a = StockSageAdvisor.advise(closes: closes)

        #expect(a.action == .sell || a.action == .reduce,
                "gentle downtrend must produce sell/reduce — got \(a.action.rawValue), rationale: \(a.rationale)")
        #expect(a.regime == .bearTrend)

        if let stop = a.stopPrice { #expect(stop > price, "short stop must be above entry") }
        if let target = a.targetPrice { #expect(target < price, "short target must be below entry") }
    }

    @Test func positionSizeIsHardCapped() {

        let closes = TrendFixtures.up(250)
        let highs = closes.map { $0 + 1 }
        let lows  = closes.map { $0 - 1 }
        let a = StockSageAdvisor.advise(closes: closes, highs: highs, lows: lows)
        #expect(a.suggestedWeight == StockSageAdvisor.maxWeight)
    }

    @Test func everyAdviceCarriesTheHonestCaveat() {
        let a = StockSageAdvisor.advise(closes: (1...60).map(Double.init))
        #expect(a.caveat.contains("not a guarantee"))
    }

    @Test func shortHistoryUsesFiftyDMAOnlyBranch() {
        let a = StockSageAdvisor.advise(closes: TrendFixtures.up(120))
        #expect(a.action == .buy || a.action == .strongBuy)
        #expect(a.rationale.contains { $0.contains("50DMA") })
    }

    @Test func shortHistoryMomentumRationaleDoesNotClaimSixMonths() {
        let closes = TrendFixtures.up(40)
        let a = StockSageAdvisor.advise(closes: closes)
        #expect(!a.rationale.contains { $0.contains("6-month") },
                "40-bar history must not claim 6-month momentum — got \(a.rationale)")
        #expect(a.rationale.contains { $0.contains("39-day window") },
                "40-bar history's rationale should honestly reflect the true 39-day window — got \(a.rationale)")
    }

    @Test func stopTargetWithZeroATRUses8PercentFallback() {
        let st = StockSageAdvisor.stopTarget(action: .buy, price: 100, atr: 0)
        #expect(st.stop == 92)
        #expect(st.target == 116)
    }

    @Test func fiftyBarHistoryUsesLighterTrendScore() {
        let aShort = StockSageAdvisor.advise(closes: TrendFixtures.up(70))
        let aLong  = StockSageAdvisor.advise(closes: TrendFixtures.up(250))
        #expect(aShort.action == .buy)
        #expect(aLong.action == .strongBuy)
        #expect(aShort.conviction < aLong.conviction)
    }

    // MARK: - RANKING_BACKLOG #12 (reframed, pure observer): timeframeConfluence wiring

    @Test func cleanUptrendReportsTimeframeAlignedWithAConfluenceNote() {

        let a = StockSageAdvisor.advise(closes: TrendFixtures.up(300))
        #expect(a.action == .strongBuy)
        #expect(a.timeframeAligned)
        #expect(a.confluenceNote != nil)
        #expect(a.confluenceNote!.contains("confluence"))
        #expect(a.rationale.contains { $0.contains("confluence") })
    }

    @Test func shortHistoryNeverClaimsTimeframeAlignment() {

        let a = StockSageAdvisor.advise(closes: TrendFixtures.up(250))
        #expect(a.action == .strongBuy)
        #expect(!a.timeframeAligned)
        #expect(a.confluenceNote == nil)
    }

    @Test func timeframeFieldsAreByteCompatDefaultsForTheLegacyInitializer() {
        let a = TradeAdvice(action: .buy, conviction: 0.5, regime: .bullTrend, rationale: [],
                            stopPrice: 95, targetPrice: 110, suggestedWeight: 0.05, caveat: "x")
        #expect(a.timeframeAligned == false)
        #expect(a.confluenceNote == nil)
    }

    @Test func timeframeConfluenceNeverChangesTheExistingVerdictOrSizing() {

        let uptrend = TrendFixtures.up(250)
        let a = StockSageAdvisor.advise(closes: uptrend)
        #expect(a.action == .strongBuy)
        #expect(a.conviction > 0.5)
        #expect(a.suggestedWeight > 0)
        let highs = uptrend.map { $0 + 1 }, lows = uptrend.map { $0 - 1 }
        let capped = StockSageAdvisor.advise(closes: uptrend, highs: highs, lows: lows)
        #expect(capped.suggestedWeight == StockSageAdvisor.maxWeight)
    }

    @Test func avoidVerdictNeverShowsABullishConfluenceBadge() {

        let uptrend = (0..<280).map { 100.0 + 0.15 * Double($0) }
        let last = uptrend.last!
        let zigzag = (0..<20).map { i -> Double in
            let base = last + (2.0 * Double(i) / 20)
            return base + (i % 2 == 0 ? 0.5 : -0.5)
        }
        let a = StockSageAdvisor.advise(closes: uptrend + zigzag)

        #expect(!(a.timeframeAligned && (a.action == .avoid || a.action == .hold)))
        if a.action == .avoid || a.action == .hold {
            #expect(!a.timeframeAligned)
            #expect(a.confluenceNote == nil)
            #expect(!a.rationale.contains { $0.contains("Three-timeframe confluence") })
        }
    }

    @Test func timeframeAlignedOnlyEverFiresForAnActionableBuyOrSellVerdict() {

        let fixtures: [[Double]] = [
            TrendFixtures.up(250), TrendFixtures.up(300), TrendFixtures.up(70), TrendFixtures.up(120),
            (0..<250).map { 200.0 - Double($0) * 0.602 },
        ]
        for closes in fixtures {
            let a = StockSageAdvisor.advise(closes: closes)
            if a.timeframeAligned {
                #expect(a.action == .buy || a.action == .strongBuy || a.action == .sell || a.action == .reduce,
                        "timeframeAligned==true but action was \(a.action.rawValue)")
            }
        }
    }

    // MARK: - F34 score→action boundary semantics (deliberate long-side bias, documented)

    @Test func scoreBoundaryPlusFiftyIsStrongBuy() {

        #expect(StockSageAdvisor.actionForScore(0.5, trending: true) == .strongBuy)
        #expect(StockSageAdvisor.actionForScore(0.5, trending: false) == .strongBuy)
        #expect(StockSageAdvisor.actionForScore(0.5001, trending: true) == .strongBuy)
        #expect(StockSageAdvisor.actionForScore(0.4999, trending: true) == .buy)
    }

    @Test func scoreBoundaryMinusFiftyIsReduceNotSell() {

        #expect(StockSageAdvisor.actionForScore(-0.5, trending: true) == .reduce)
        #expect(StockSageAdvisor.actionForScore(-0.5, trending: false) == .reduce)
        #expect(StockSageAdvisor.actionForScore(-0.4999, trending: true) == .reduce)
        #expect(StockSageAdvisor.actionForScore(-0.5001, trending: true) == .sell)
    }

    // MARK: - F37 momentum-window label honesty (threshold raised from >=100 to >=120)

    @Test func fullSixMonthLookbackUsesExactSixMonthLabel() {

        let a = StockSageAdvisor.advise(closes: TrendFixtures.up(127))
        #expect(a.rationale.contains { $0.contains("6-month momentum") },
                "127-bar history (momPeriod=126) must say '6-month momentum' — got \(a.rationale)")
    }

    @Test func momPeriod120BoundaryUsesExactSixMonthLabel() {

        let a = StockSageAdvisor.advise(closes: TrendFixtures.up(121))
        #expect(a.rationale.contains { $0.contains("6-month momentum") },
                "121-bar history (momPeriod=120) must say '6-month momentum' — got \(a.rationale)")
    }

    @Test func momPeriodJustBelowBoundaryUsesDayLabel() {

        let closes = TrendFixtures.up(120)
        let a = StockSageAdvisor.advise(closes: closes)
        #expect(!a.rationale.contains { $0.contains("6-month") },
                "120-bar history (momPeriod=119) must NOT claim 6-month momentum — got \(a.rationale)")
        #expect(a.rationale.contains { $0.contains("119-day window") },
                "120-bar history (momPeriod=119) must say '119-day window' — got \(a.rationale)")
    }

    @Test func momPeriod100HistoryUsesDayLabel() {

        let closes = TrendFixtures.up(101)
        let a = StockSageAdvisor.advise(closes: closes)
        #expect(!a.rationale.contains { $0.contains("6-month") },
                "101-bar history (momPeriod=100) must NOT claim 6-month — got \(a.rationale)")
        #expect(a.rationale.contains { $0.contains("100-day window") },
                "101-bar history (momPeriod=100) must say '100-day window' — got \(a.rationale)")
    }
}
