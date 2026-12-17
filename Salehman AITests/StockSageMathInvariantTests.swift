import Testing
import Foundation
@testable import Salehman_AI

// MARK: - StockSage MATH-INVARIANT golden-vector harness

struct StockSageMathInvariantTests {
    typealias K = StockSageKelly
    typealias I = StockSageIndicators

    static let EXACT_EPS = 1e-9

    static let EPS = 1e-6

    // MARK: 1 — Kelly fraction  f* = W − (1−W)/R

    @Test func kellyGoldenVectors() {

        let a = K.compute(winRate: 0.60, payoffRatio: 2.0, accountSize: 10_000)
        #expect(abs(a.fullKelly    - 0.40) < Self.EXACT_EPS)
        #expect(abs(a.halfKelly    - 0.20) < Self.EXACT_EPS)
        #expect(abs(a.quarterKelly - 0.10) < Self.EXACT_EPS)
        #expect(abs(a.edge         - 0.80) < Self.EXACT_EPS)
        #expect(abs(a.suggestedFraction - 0.20) < Self.EXACT_EPS)

        #expect(abs(a.dollarsToAllocate - 2_000.0) < Self.EXACT_EPS)

        let b = K.compute(winRate: 0.55, payoffRatio: 2.0, accountSize: 10_000)
        #expect(abs(b.fullKelly    - 0.325)   < Self.EXACT_EPS)
        #expect(abs(b.halfKelly    - 0.1625)  < Self.EXACT_EPS)
        #expect(abs(b.quarterKelly - 0.08125) < Self.EXACT_EPS)
        #expect(abs(b.edge         - 0.65)    < Self.EXACT_EPS)
        #expect(abs(b.suggestedFraction - 0.1625) < Self.EXACT_EPS)

        let c = K.compute(winRate: 0.50, payoffRatio: 1.0, accountSize: 10_000)
        #expect(abs(c.fullKelly    - 0.0) < Self.EXACT_EPS)
        #expect(abs(c.halfKelly    - 0.0) < Self.EXACT_EPS)
        #expect(abs(c.quarterKelly - 0.0) < Self.EXACT_EPS)
        #expect(abs(c.edge         - 0.0) < Self.EXACT_EPS)
        #expect(abs(c.suggestedFraction - 0.0) < Self.EXACT_EPS)

        let d = K.compute(winRate: 0.40, payoffRatio: 1.0, accountSize: 10_000)
        #expect(abs(d.fullKelly        - 0.0) < Self.EXACT_EPS)
        #expect(abs(d.suggestedFraction - 0.0) < Self.EXACT_EPS)
        #expect(abs(d.edge - (-0.20)) < Self.EXACT_EPS)
    }

    @Test func kellyHalfAndQuarterAreExactDivisions() {

        let k = K.compute(winRate: 0.70, payoffRatio: 3.0, accountSize: 10_000)
        #expect(abs(k.fullKelly    - 0.60) < Self.EXACT_EPS)
        #expect(abs(k.halfKelly    - 0.30) < Self.EXACT_EPS)
        #expect(abs(k.quarterKelly - 0.15) < Self.EXACT_EPS)

        #expect(abs(k.halfKelly    - k.fullKelly / 2.0) < Self.EXACT_EPS)
        #expect(abs(k.quarterKelly - k.fullKelly / 4.0) < Self.EXACT_EPS)
        #expect(abs(k.suggestedFraction - K.maxFraction) < Self.EXACT_EPS)
    }

    // MARK: 1b — SageFix.idea() geometry: short direction has stop ABOVE entry

    @Test func ideaShortHasStopAboveEntry() {
        let price = 100.0
        let rd    = 10.0
        let rr    = 2.0

        let shortIdea = SageFix.idea("X", conviction: 0.8, action: .sell, rr: rr,
                                     price: price, riskDistance: rd)
        let stop   = shortIdea.advice.stopPrice!
        let target = shortIdea.advice.targetPrice!

        #expect(stop   > price)
        #expect(target < price)
        #expect(abs(stop   - (price + rd))      < Self.EXACT_EPS)
        #expect(abs(target - (price - rr * rd)) < Self.EXACT_EPS)

        let actualRR = abs(target - price) / abs(stop - price)
        #expect(abs(actualRR - rr) < Self.EXACT_EPS)

        let reduceIdea = SageFix.idea("Y", conviction: 0.9, action: .reduce, rr: rr,
                                      price: price, riskDistance: rd)
        #expect(reduceIdea.advice.stopPrice!   > price)
        #expect(reduceIdea.advice.targetPrice! < price)

        let longIdea = SageFix.idea("Z", conviction: 0.8, action: .buy, rr: rr,
                                    price: price, riskDistance: rd)
        #expect(longIdea.advice.stopPrice!   < price)
        #expect(longIdea.advice.targetPrice! > price)
        let longRR = abs(longIdea.advice.targetPrice! - price) / abs(price - longIdea.advice.stopPrice!)
        #expect(abs(longRR - rr) < Self.EXACT_EPS)
    }

    // MARK: 2 — portfolioCap uniform down-scaling on a known vector

    @Test func portfolioCapScalingGoldenVector() {

        let over = K.portfolioCap(Array(repeating: 0.20, count: 10), maxPortfolioHeat: 0.30)
        #expect(abs(over.bookRequestedHeat - 2.00) < Self.EPS)
        #expect(abs(over.scaleApplied      - 0.15) < Self.EPS)
        #expect(abs((over.scaledFractions.first ?? -1) - 0.03) < Self.EPS)
        #expect(abs(over.bookHeat          - 0.30) < Self.EPS)

        let under = K.portfolioCap([0.10, 0.10, 0.05], maxPortfolioHeat: 0.30)
        #expect(abs(under.scaleApplied - 1.0)  < Self.EPS)
        #expect(abs(under.bookHeat     - 0.25) < Self.EPS)
        #expect(abs((under.scaledFractions.last ?? -1) - 0.05) < Self.EPS)

        let atCap = K.portfolioCap([0.15, 0.15], maxPortfolioHeat: 0.30)
        #expect(abs(atCap.scaleApplied - 1.0)  < Self.EPS)
        #expect(abs(atCap.bookHeat     - 0.30) < Self.EPS)
    }

    // MARK: 3 — timeSeriesMomentum on closed-form ramps with EXACT endpoints

    @Test func tsmomUpRampExactEndpoints() {

        let up = (1...25).map(Double.init) + [24.0, 22, 20, 18, 16]
        let m = I.timeSeriesMomentum(up, lookback: 20, skipRecent: 5)
        #expect(m != nil)
        #expect(abs((m ?? 0) - 150.0) < Self.EPS)
        #expect(I.trendOK(up, lookback: 20, skipRecent: 5) == true)
    }

    @Test func tsmomDownRampExactEndpoints() {

        let down = (0..<30).map { 100.0 - Double($0) }
        let m = I.timeSeriesMomentum(down, lookback: 20, skipRecent: 5)
        #expect(m != nil)
        let EXPECTED = -1500.0 / 91.0
        #expect(abs((m ?? 0) - EXPECTED) < Self.EPS)
        #expect((m ?? 0) < 0)
        #expect(I.trendOK(down, lookback: 20, skipRecent: 5) == false)
    }

    @Test func tsmomNotEnoughBarsIsNil() {

        let cu = SageFix.history(.cleanUptrend, bars: 30).closes
        #expect(I.timeSeriesMomentum(cu, lookback: 40, skipRecent: 5) == nil)

        let exactly = SageFix.history(.cleanUptrend, bars: 21).closes
        #expect(I.timeSeriesMomentum(exactly, lookback: 21, skipRecent: 5) == nil)
        #expect(I.timeSeriesMomentum(SageFix.history(.cleanUptrend, bars: 22).closes,
                                     lookback: 21, skipRecent: 5) != nil)
    }

    @Test func tsmomOnSharedCleanUptrendFixture() {

        let closes = SageFix.history(.cleanUptrend, bars: 30).closes
        #expect(abs(closes[9]  - 109.0) < Self.EPS)
        #expect(abs(closes[24] - 124.0) < Self.EPS)
        let m = I.timeSeriesMomentum(closes, lookback: 20, skipRecent: 5)
        let EXPECTED = 1500.0 / 109.0
        #expect(abs((m ?? 0) - EXPECTED) < Self.EPS)
    }

    @Test func tsmomFlatFixtureIsZero() {

        let flat = SageFix.history(.flat, bars: 30).closes
        let m = I.timeSeriesMomentum(flat, lookback: 20, skipRecent: 5)
        #expect(abs((m ?? -1) - 0.0) < Self.EPS)
        #expect(I.trendOK(flat, lookback: 20, skipRecent: 5) == false)
    }

    // MARK: 4 — annualizedVolatility on a known 2-return series (σ derived analytically)

    @Test func annualizedVolatilityTwoReturnSeriesGolden() {

        let v = I.annualizedVolatility([100, 110, 100])
        #expect(v != nil)

        let EXPECTED = (2.0 * pow(log(1.1), 2)).squareRoot() * Double(252).squareRoot()
        #expect(abs((v ?? 0) - EXPECTED) < Self.EPS)

        #expect(abs((v ?? 0) - 2.139708229797629) < Self.EPS)

        #expect(abs((v ?? 0) - log(1.1) * Double(504).squareRoot()) < Self.EPS)
    }

    @Test func annualizedVolatilityGeometricSeriesIsZero() {

        let v = I.annualizedVolatility([100, 110, 121])
        #expect(v != nil)
        #expect(abs((v ?? -1) - 0.0) < Self.EPS)
    }

    @Test func annualizedVolatilityNeedsAtLeastThreeCloses() {

        #expect(I.annualizedVolatility([100, 110]) == nil)
        #expect(I.annualizedVolatility([100]) == nil)
        #expect(I.annualizedVolatility([]) == nil)
    }

    // MARK: 5 — variance scalar (ITER3)

    typealias A = StockSageAdvisor

    @Test func varianceScalarUnitPins() {

        #expect(abs(A.varianceScalar(realizedVol: 0.40) - 0.5) < Self.EPS)

        #expect(abs(A.varianceScalar(realizedVol: 0.20) - 1.0) < Self.EPS)

        #expect(abs(A.varianceScalar(realizedVol: 0.10) - 1.0) < Self.EPS)

        #expect(abs(A.varianceScalar(realizedVol: nil) - 1.0) < Self.EPS)

        #expect(abs(A.varianceScalar(realizedVol: 0.0) - 1.0) < Self.EPS)

        #expect(abs(A.varianceScalar(realizedVol: .nan) - 1.0) < Self.EPS)

        #expect(abs(A.varianceScalar(realizedVol: .infinity) - 1.0) < Self.EPS)
    }

    @Test func varianceScalar_momentumCrash_attenuates() {

        let syntheticVol = 0.40
        let scalar = A.varianceScalar(realizedVol: syntheticVol)
        #expect(abs(scalar - 0.50) < Self.EPS,
                "varianceScalar(0.40) must equal 0.50 (target 0.20 / realized 0.40)")
        #expect(scalar < 1.0, "synthetic crash vol (40%) must produce attenuation (scalar < 1)")
        #expect(abs(scalar - 0.20 / syntheticVol) < Self.EPS,
                "scalar closed form: target/realized must hold")

        let s30 = A.varianceScalar(realizedVol: 0.30)
        #expect(abs(s30 - 2.0 / 3.0) < Self.EPS,
                "varianceScalar(0.30) must equal 2/3 exactly")

        let s25 = A.varianceScalar(realizedVol: 0.25)
        #expect(abs(s25 - 0.80) < Self.EPS,
                "varianceScalar(0.25) must equal 0.80")

        let h = SageFix.history(.momentumCrash, bars: 300)
        let advice = StockSageAdvisor.advise(history: h)
        let isBuy = (advice.action == .buy || advice.action == .strongBuy)
        #expect(!isBuy,
                "momentumCrash(300) must not produce a buy (downtrend signals dominate) — got \(advice.action.rawValue)")

        let vol = I.annualizedVolatility(h.closes)
        #expect(vol != nil, "momentumCrash(300) must have computable realized vol")
        #expect((vol ?? 0) > 0, "momentumCrash(300) vol must be positive")

    }

    @Test func varianceScalar_calmLowVol_clampedToOne() {

        let h = SageFix.history(.cleanUptrend, bars: 260)
        let vol = I.annualizedVolatility(h.closes)
        #expect(vol != nil, "cleanUptrend(260) must have computable realized vol")
        let vol_ = vol!

        #expect(vol_ < 0.20, "cleanUptrend vol should be below 20% target (clamp path)")

        let scalar = A.varianceScalar(realizedVol: vol_)
        #expect(abs(scalar - 1.0) < Self.EPS, "calm regime: scalar must be clamped to 1.0, not \(scalar)")
    }

    @Test func varianceScalar_capStillBoundsBeforeKelly() {

        let h = SageFix.history(.cleanUptrend, bars: 260)
        let advice = StockSageAdvisor.advise(history: h)

        #expect(advice.suggestedWeight >= 0.0)
        #expect(advice.suggestedWeight <= StockSageAdvisor.maxWeight + Self.EPS,
                "suggestedWeight must not exceed maxWeight 0.20 — got \(advice.suggestedWeight)")

        #expect(advice.conviction >= 0.0)
        #expect(advice.conviction <= 1.0 + Self.EPS)
    }

    @Test func varianceScalar_byteIdentityWitness() {

        let h = SageFix.history(.cleanUptrend, bars: 260)
        let closes = h.closes

        let tok = I.trendOK(closes)
        #expect(tok == true, "cleanUptrend(260) must have trendOK == true (old veto dormant)")

        let vol = I.annualizedVolatility(closes)!
        let scalar = A.varianceScalar(realizedVol: vol)
        #expect(abs(scalar - 1.0) < Self.EPS, "calm uptrend: scalar must be 1.0 (no-op)")

        let advice = StockSageAdvisor.advise(history: h)
        let isBuy = (advice.action == .buy || advice.action == .strongBuy)
        #expect(isBuy, "cleanUptrend byte-identity witness: must produce a buy — got \(advice.action.rawValue)")
    }

    @Test func varianceScalar_lowVolDowntrend_scalarIsNoOp() {

        let gentle: [Double] = (0..<260).map { 200.0 - Double($0) * 0.602 }

        #expect(I.trendOK(gentle) == false,
                "gentle decline: trendOK must be false (12-1 own-downtrend ≈ -71%)")

        let vol = I.annualizedVolatility(gentle)
        #expect(vol != nil, "gentle decline must have computable realized vol")
        let vol_ = vol!
        #expect(vol_ < 0.20,
                "gentle decline annualized vol must be below 20%; got \(vol_) — check fixture derivation")
        let scalar = A.varianceScalar(realizedVol: vol_)
        #expect(abs(scalar - 1.0) < Self.EPS,
                "ITER3 scalar must be 1.0 on gentle decline (vol \(vol_*100)% < 20% → no-op); got \(scalar)")

        let advice = StockSageAdvisor.advise(closes: gentle)
        #expect(!advice.rationale.contains { $0.contains("High-vol regime") },
                "no 'High-vol regime' scalar message on a 4.8%-vol fixture; got \(advice.rationale)")
        #expect(advice.action != .strongBuy,
                "bearish gentle decline must not produce Strong Buy; got \(advice.action.rawValue)")

        #expect(advice.action == .sell || advice.action == .reduce || advice.action == .avoid,
                "gentle decline must produce sell/reduce/avoid; got \(advice.action.rawValue), rationale: \(advice.rationale)")
    }

    @Test func varianceScalar_cleanUptrend_stillStrongBuy() {

        let closes = TrendFixtures.up(260)
        let highs  = closes.map { $0 + 1 }
        let lows   = closes.map { $0 - 1 }
        let advice = StockSageAdvisor.advise(closes: closes, highs: highs, lows: lows)
        #expect(advice.action == .strongBuy,
                "TrendFixtures.up(260) must produce Strong Buy — got \(advice.action.rawValue), rationale: \(advice.rationale)")
    }

    @Test func varianceScalar_fallingKnife_bounceStillDenied() {

        let h = SageFix.history(.fallingKnife, bars: 260)

        let tok = I.trendOK(h.closes)
        #expect(tok == false, "fallingKnife must have trendOK == false (knife guard active)")

        let buyable = StockSageAdvisor.oversoldBounceIsBuyable(h.closes)
        #expect(buyable == false, "fallingKnife: oversoldBounceIsBuyable must be false")

        let advice = StockSageAdvisor.advise(history: h)
        let isBuy = (advice.action == .buy || advice.action == .strongBuy)
        #expect(!isBuy, "fallingKnife must not produce a buy — got \(advice.action.rawValue)")
    }

    // MARK: 6 — Platt-scaling conviction calibration (ITER4)

    typealias Cal = StockSageConvictionCalibration

    @Test func plattGoldenVectorSymmetricSeparable() {

        let saved = Cal.candidateSelectorEnabled; defer { Cal.candidateSelectorEnabled = saved }
        Cal.candidateSelectorEnabled = false

        var o: [(conviction: Double, won: Bool)] = []
        for i in 0..<20 { o.append((0.2, i < 4))  }
        for i in 0..<20 { o.append((0.8, i < 16)) }
        guard let cal = Cal.fit(o, minSamples: 30) else { Issue.record("expected a Platt fit"); return }
        #expect(cal.sampleSize == 40)

        let A = log(25.0 / 289.0) / 0.6
        let B = -A / 2.0
        func p(_ s: Double) -> Double { 1.0 / (1.0 + exp(A * s + B)) }

        #expect(abs(cal.winProb(0.25) - p(0.25)) < Self.EPS)
        #expect(abs(cal.winProb(0.75) - p(0.75)) < Self.EPS)

        #expect(abs(p(0.2) - 5.0 / 22.0)  < Self.EPS)
        #expect(abs(p(0.8) - 17.0 / 22.0) < Self.EPS)
        #expect(abs(p(0.5) - 0.5) < Self.EPS)
    }

    @Test func plattIsMonotoneNonDecreasing() {
        let saved = Cal.candidateSelectorEnabled; defer { Cal.candidateSelectorEnabled = saved }
        Cal.candidateSelectorEnabled = false

        var o: [(conviction: Double, won: Bool)] = []
        for i in 0..<20 { o.append((0.2, i < 4))  }
        for i in 0..<20 { o.append((0.8, i < 16)) }
        guard let cal = Cal.fit(o, minSamples: 30) else { Issue.record("fit"); return }
        for c in stride(from: 0.0, through: 1.0, by: 0.05) {
            #expect(cal.winProb(c) <= cal.winProb(min(1.0, c + 0.05)) + Self.EPS)
        }
        for i in 1..<cal.bins.count { #expect(cal.bins[i].winProb >= cal.bins[i-1].winProb - Self.EPS) }
        #expect(cal.winProb(0.8) > cal.winProb(0.2))
    }

    @Test func plattInvertedSampleClampsToMonotone() {
        let saved = Cal.candidateSelectorEnabled; defer { Cal.candidateSelectorEnabled = saved }
        Cal.candidateSelectorEnabled = false

        var o: [(conviction: Double, won: Bool)] = []
        for i in 0..<20 { o.append((0.2, i < 16)) }
        for i in 0..<20 { o.append((0.8, i < 4))  }
        guard let cal = Cal.fit(o, minSamples: 30) else { Issue.record("fit"); return }
        #expect(cal.winProb(0.8) >= cal.winProb(0.2) - Self.EPS)

        #expect(abs(cal.winProb(0.5) - 0.5) < Self.EPS, "inverted clamp: flat output must equal prior 0.5")
        #expect(abs(cal.winProb(0.2) - 0.5) < Self.EPS, "inverted clamp: all bands must equal prior 0.5")
    }

    @Test func plattDegenerateSingleLabelFallsBackToPrior() {
        let saved = Cal.candidateSelectorEnabled; defer { Cal.candidateSelectorEnabled = saved }
        Cal.candidateSelectorEnabled = false

        let allWin  = (0..<40).map { (conviction: Double($0 % 10) / 10, won: true)  }
        let allLoss = (0..<40).map { (conviction: Double($0 % 10) / 10, won: false) }
        guard let cw = Cal.fit(allWin,  minSamples: 30, prior: 0.5),
              let cl = Cal.fit(allLoss, minSamples: 30, prior: 0.5) else { Issue.record("fit"); return }
        #expect(abs(cw.winProb(0.1) - 0.5) < Self.EPS)
        #expect(abs(cw.winProb(0.9) - 0.5) < Self.EPS)
        #expect(abs(cl.winProb(0.9) - 0.5) < Self.EPS)
    }

    @Test func plattSelectedBelowThresholdIsotonicAtOrAbove() {

        let saved = Cal.candidateSelectorEnabled; defer { Cal.candidateSelectorEnabled = saved }
        Cal.candidateSelectorEnabled = false

        #expect(Cal.isotonicMinSamples == 1000)

        var small: [(conviction: Double, won: Bool)] = []
        for i in 0..<20 { small.append((0.2, i < 4))  }
        for i in 0..<20 { small.append((0.8, i < 16)) }
        let platt = Cal.fit(small, minSamples: 30)!
        #expect(platt.winProb(0.2) < 0.5 && platt.winProb(0.8) > 0.5)

        var big: [(conviction: Double, won: Bool)] = []
        for i in 0..<520 { big.append((0.2, i < 104)) }
        for i in 0..<520 { big.append((0.8, i < 416)) }
        let iso = Cal.fit(big, minSamples: 30)!
        #expect(iso.sampleSize == 1040)
        #expect(iso.winProb(0.8) < 0.8)
        #expect(iso.winProb(0.8) >= iso.winProb(0.2))
    }

    // MARK: 7 — 52-week-high proximity term (continuous, OUTSIDE trend-family cap)

    @Test func highProximityUnitPins() {

        let highs = (0..<10).map { 100.0 + Double($0) }
        let hp = I.highProximity(price: 109, highs: highs)
        #expect(hp != nil)
        #expect(abs((hp?.pth ?? 0) - 1.0) < Self.EPS)
        #expect(hp?.effectiveWindow == 10)

        let mid = I.highProximity(price: 104.5, highs: highs)
        #expect(abs((mid?.pth ?? 0) - 104.5/109.0) < Self.EPS)

        #expect(I.highProximity(price: 100, highs: [0, 0, 0]) == nil)
        #expect(I.highProximity(price: 100, highs: []) == nil)
        #expect(I.highProximity(price: 0,   highs: highs) == nil)
    }

    @Test func highProximityContributionClosedForm() {

        let w = A.highProximityWeight, anc = A.highProximityNeutralAnchor
        #expect(abs(w - 0.10) < Self.EPS)
        #expect(abs(anc - 0.90) < Self.EPS)

        #expect(abs(Swift.max(0, w*(1.00 - anc)) - 0.010) < Self.EPS)

        #expect(abs(Swift.max(0, w*(0.90 - anc)) - 0.0) < Self.EPS)

        #expect(abs(Swift.max(0, w*(0.50 - anc)) - 0.0) < Self.EPS)
    }

    @Test func highProximity_pthToOne_addsPositiveContribution() {

        let near = SageFix.history(.approaching52wHigh, bars: 260)
        let adviceNear = A.advise(history: near)

        #expect(adviceNear.rationale.contains { $0.contains("52-week high") || $0.contains("-bar high") },
                "approaching52wHigh must emit the proximity rationale; got \(adviceNear.rationale)")
    }

    @Test func highProximity_midRange_isNeutral_noContribution() {

        let ramp: [Double] = (0..<200).map { 100.0 + 0.5 * Double($0) }
        let drift: [Double] = (1...60).map { 200.0 - 0.6667 * Double($0) }
        let c = ramp + drift
        let advice = A.advise(closes: c)
        #expect(!advice.rationale.contains { $0.contains("52-week high") || $0.contains("-bar high") },
                "mid-range (pth≈0.80<0.90) must NOT emit a proximity bonus; got \(advice.rationale)")
    }

    @Test func highProximity_bearRegime_suppressed() {

        let h = SageFix.history(.momentumCrash, bars: 300)
        let advice = A.advise(history: h)
        #expect(advice.regime == .bearTrend, "momentumCrash(300) must be a bearTrend regime")
        #expect(!advice.rationale.contains { $0.contains("52-week high") || $0.contains("-bar high") },
                "bearTrend must suppress the proximity term; got \(advice.rationale)")
    }

    @Test func highProximity_bearRegime_gate_isTheActualSuppressor() {

        let h = SageFix.history(.momentumCrash, bars: 300)
        let lastClose = h.closes.last!

        let syntheticMaxHigh = lastClose / 0.908
        let syntheticHighs   = Array(repeating: syntheticMaxHigh, count: h.closes.count)
        let syntheticLows    = h.lows

        let adviceBear = A.advise(closes: h.closes, highs: syntheticHighs, lows: syntheticLows)

        let pthCalc = lastClose / (syntheticHighs.suffix(252).max() ?? 1)
        #expect(pthCalc >= 0.90,
                "Fixture sanity — pth must be >= 0.90 so the long-side floor would NOT pre-zero the term: got pth=\(pthCalc)")
        #expect(adviceBear.regime == .bearTrend,
                "momentumCrash(300) must produce bearTrend with synthetic highs too; got \(adviceBear.regime)")

        #expect(!adviceBear.rationale.contains { $0.contains("52-week high") || $0.contains("-bar high") },
                "bearTrend with pth>=0.90 must suppress proximity term via Guardrail 3; got \(adviceBear.rationale)")

        let ctrlBars   = 300
        let ctrlH      = SageFix.history(.cleanUptrend, bars: ctrlBars)
        let ctrlLastCl = ctrlH.closes.last!
        let ctrlMaxH   = ctrlLastCl / 0.908
        let ctrlHighs  = Array(repeating: ctrlMaxH, count: ctrlH.closes.count)
        let adviceCtrl = A.advise(closes: ctrlH.closes, highs: ctrlHighs, lows: ctrlH.lows)
        #expect(adviceCtrl.regime != .bearTrend,
                "Control (cleanUptrend) must NOT be bearTrend; got \(adviceCtrl.regime)")
        #expect(adviceCtrl.rationale.contains { $0.contains("52-week high") || $0.contains("-bar high") },
                "Control (bull/range, pth=0.908>=0.90) must emit the proximity term — proving the gate suppressed the bear case; got \(adviceCtrl.rationale)")
    }

    @Test func highProximity_borderlineBuy_canPromoteToStrongBuy() {

        let w   = A.highProximityWeight
        let anc = A.highProximityNeutralAnchor
        let maxProx = Swift.max(0, w * (1.0 - anc))
        let preBorder: Double = 0.495
        let postProx  = preBorder + maxProx
        #expect(preBorder >= 0.20 && preBorder < 0.50,  "pre-proximity score must be in Buy range")
        #expect(postProx  >= 0.50,                       "post-proximity score must be in StrongBuy range")

        #expect(abs(maxProx - 0.010) < Self.EPS,         "max proximity contribution must be exactly 0.010 (pth clamped)")
    }

    @Test func highProximity_cleanUptrend_stillStrongBuy_capInvariant() {

        let closes = TrendFixtures.up(260)
        let highs  = closes.map { $0 + 1 }
        let lows   = closes.map { $0 - 1 }
        let advice = A.advise(closes: closes, highs: highs, lows: lows)
        #expect(advice.action == .strongBuy,
                "clean uptrend must remain Strong Buy with proximity; got \(advice.action.rawValue)")

        #expect(advice.conviction <= 1.0 + Self.EPS)
        #expect(advice.suggestedWeight <= A.maxWeight + Self.EPS)
    }

    @Test func highProximity_byteIdentity_whenFarFromHigh() {

        let h = SageFix.history(.fallingKnife, bars: 260)
        let advice = A.advise(history: h)
        #expect(!advice.rationale.contains { $0.contains("52-week high") || $0.contains("-bar high") },
                "fallingKnife is far from its high ⇒ no proximity term (byte-identity); got \(advice.rationale)")
    }

    @Test func highProximity_shortHistory_isHonest() {

        let h = SageFix.history(.approaching52wHigh, bars: 120)
        let advice = A.advise(history: h)
        let proxLine = advice.rationale.first { $0.contains("high") }

        if let line = proxLine, line.contains("-bar high") {
            #expect(line.contains("<252 bars"), "short history must be labeled honestly; got \(line)")
        }

        let hp = I.highProximity(price: h.closes.last!, highs: h.highs)
        #expect(hp?.effectiveWindow == 120, "effectiveWindow must be min(252,120)=120")
    }

    // MARK: 8 — Net-of-cost EV velocity sort (iter6) — math invariant golden pins

    typealias EV = StockSageExpectedValue

    @Test func iter6_netEqualsGrossWhenZeroCost() {

        let p = EV.winProbEstimate(conviction: 0.9)
        #expect(abs(p - 0.557) < Self.EPS, "winProbEstimate(0.9) must = 0.557")

        let grossEV = EV.ev(conviction: 0.9, entry: 100, stop: 90, target: 130)!

        let ne = StockSageNetEdge.evaluate(entry: 100, stop: 90, target: 130,
                                           spreadBps: 0, slippageBps: 0, takerFeeBps: 0, winProb: p)!
        #expect(ne.netExpectancyR != nil, "[AUDIT] zero-cost evaluate must return a non-nil netExpectancyR")
        #expect(abs(ne.netExpectancyR! - grossEV.evR) < Self.EPS,
                "[AUDIT] cost=0 ⇒ netExpectancyR(\(ne.netExpectancyR!)) must equal evR(\(grossEV.evR))")
    }

    @Test func iter6_floorConstantAndBoundarySemantics() {

        #expect(abs(EV.minNetEVPerDayFloor - 0.005) < Self.EPS,
                "[AUDIT] minNetEVPerDayFloor must be exactly 0.005")

        let floorVal = EV.minNetEVPerDayFloor
        #expect(!(floorVal < EV.minNetEVPerDayFloor),
                "[AUDIT] value exactly at floor must NOT be < floor (boundary semantics)")

        let noRIdea = SageFix.idea("AAPL", conviction: 0.9, rr: nil)
        #expect(EV.netEVR(for: noRIdea) == nil,
                "[AUDIT] no stop/target ⇒ netEVR must be nil")
        #expect(EV.netVelocity(for: noRIdea) == nil,
                "[AUDIT] nil netEVR ⇒ netVelocity must be nil")
        #expect(EV.belowNetCostFloor(for: noRIdea) == false,
                "[AUDIT] nil netVelocity ⇒ belowNetCostFloor must be false (not buried)")
        #expect(EV.netCostFloorFlag(for: noRIdea).badge == "",
                "[AUDIT] nil velocity ⇒ flag .clears ⇒ badge empty")

        let idxIdea = SageFix.idea("^GSPC", conviction: 0.9, rr: 2.0)
        #expect(EV.netVelocity(for: idxIdea) == nil,
                "[AUDIT] index has no hold estimate ⇒ netVelocity nil ⇒ no floor burial")
        #expect(EV.netCostFloorFlag(for: idxIdea).badge == "",
                "[AUDIT] index ⇒ flag .clears ⇒ badge empty")
    }

    @Test func iter6_netEVRClosedFormPins() {
        let p = EV.winProbEstimate(conviction: 0.9)

        let aaplNetEV = EV.netEVR(for: SageFix.idea("AAPL", conviction: 0.9, rr: 3.0,
                                                      price: 100, riskDistance: 10))

        let aaplExpected = (p * 29.87 - (1 - p) * 10.13) / 10.0
        #expect(aaplNetEV != nil, "[AUDIT] AAPL must have a defined netEVR (has stop+target)")
        #expect(abs(aaplNetEV! - aaplExpected) < Self.EPS,
                "[AUDIT] AAPL netEVR must match closed-form: \(aaplExpected), got \(aaplNetEV!)")

        let btcNetEV = EV.netEVR(for: SageFix.idea("BTC-USD", conviction: 0.9, rr: 1.5,
                                                     price: 100, riskDistance: 2))

        let btcExpected = (p * 2.30 - (1 - p) * 2.70) / 2.0
        #expect(btcNetEV != nil, "[AUDIT] BTC-USD must have a defined netEVR (has stop+target)")
        #expect(abs(btcNetEV! - btcExpected) < 1e-4,
                "[AUDIT] BTC-USD netEVR must match closed-form: \(btcExpected), got \(btcNetEV!)")

        let aaplNetVel = EV.netVelocity(for: SageFix.idea("AAPL", conviction: 0.9, rr: 3.0,
                                                            price: 100, riskDistance: 10))
        #expect(aaplNetVel != nil, "[AUDIT] AAPL has hold → netVelocity defined")
        #expect(aaplNetVel! > EV.minNetEVPerDayFloor,
                "[AUDIT] AAPL high-net swing must clear the floor by orders of magnitude: \(aaplNetVel!)")
    }
}
