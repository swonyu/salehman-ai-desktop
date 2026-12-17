import Foundation

// MARK: - TradeAdvice

struct TradeAdvice: Sendable, Equatable {
    enum Action: String, Sendable {
        case strongBuy = "Strong Buy"
        case buy       = "Buy"
        case hold      = "Hold"
        case avoid     = "Avoid"
        case reduce    = "Reduce"
        case sell      = "Sell"
    }
    enum Regime: String, Sendable {
        case bullTrend = "Bullish trend"
        case bearTrend = "Bearish trend"
        case range     = "Range-bound"
    }

    let action: Action
    /// 0–1 rules-based conviction — the strength of the signal confluence, NOT a
    /// probability of profit.
    let conviction: Double
    let regime: Regime
    /// The indicators that fired, in plain language.
    let rationale: [String]

    let stopPrice: Double?
    /// Profit target at ≥2:1 reward:risk vs the stop, if long-biased.
    let targetPrice: Double?
    /// Suggested fraction of the book to size into this idea (0–1): fixed-fractional
    /// risk ÷ stop distance, scaled by conviction, hard-capped.
    let suggestedWeight: Double
    /// Always present — the honest reminder.
    let caveat: String
    /// The ATR multiple used for the stop: 2.0 by default, widened to 2.5 for high-volatility
    /// names (so normal noise doesn't whipsaw the trade out) and tightened to 1.5 for calm ones.
    var stopMultiplier: Double = 2.0

    var stopReason: String? = nil

    var timeframeAligned: Bool = false
    /// Plain-language confluence note ("Three-timeframe confluence — 1-month, daily, and
    /// 1-year trends all up"), appended to `rationale` only when `timeframeAligned`. nil
    /// otherwise (including "unknown," e.g. short history — never claims agreement it can't see).
    var confluenceNote: String? = nil
}

// MARK: - StockSageAdvisor

enum StockSageAdvisor {
    /// Risk budgeted per idea (fraction of equity lost if the stop is hit).
    /// 1% — evidence: smoother equity curve, materially lower max drawdown.
    nonisolated static let riskPerTrade = 0.01
    /// No single idea may be sized above this share of the book, whatever the math says.
    nonisolated static let maxWeight = 0.20

    nonisolated static let trendFamilyCap = 0.65

    nonisolated(unsafe) static var relativeStrengthEnabled = false

        nonisolated(unsafe) static var turnOfMonthEnabled = true

    nonisolated static let caveat = "Rules-based & educational — not a guarantee or financial advice. Markets are uncertain; size small and honor your stop."

    /// Advice straight from a fetched candle history — wires the live OHLC feed
    /// (`StockSageQuoteService.fetchHistory`) to the rules below, ATR stops included.
    nonisolated static func advise(history: StockSagePriceHistory,
                                   benchmark: StockSagePriceHistory? = nil) -> TradeAdvice {
        advise(closes: history.closes, highs: history.highs, lows: history.lows,
               volumes: history.volumes, benchmarkCloses: benchmark?.closes)
    }

    nonisolated static func advise(closes: [Double], highs: [Double]? = nil, lows: [Double]? = nil,
                                   volumes: [Double]? = nil, benchmarkCloses: [Double]? = nil) -> TradeAdvice {
        guard closes.count >= 30, let price = closes.last, price > 0 else {
            return TradeAdvice(action: .hold, conviction: 0, regime: .range,
                               rationale: ["Not enough price history to judge."],
                               stopPrice: nil, targetPrice: nil, suggestedWeight: 0, caveat: caveat)
        }

        let sma50  = closes.count >= 50  ? StockSageIndicators.sma(closes, period: 50)  : nil
        let sma200 = closes.count >= 200 ? StockSageIndicators.sma(closes, period: 200) : nil
        let rsi    = StockSageIndicators.rsi(closes) ?? 50
        let macd   = StockSageIndicators.macd(closes)
        let er     = StockSageIndicators.efficiencyRatio(closes) ?? 0
        let momPeriod = min(closes.count - 1, 126)
        let mom    = StockSageIndicators.returnOverPeriod(closes, period: momPeriod) ?? 0
        var atr: Double? = nil
        if let highs, let lows { atr = StockSageIndicators.atr(highs: highs, lows: lows, closes: closes) }

        var rationale: [String] = []
        var score = 0.0

        if let s50 = sma50, let s200 = sma200 {
            if price > s50, s50 > s200 { score += 0.40; rationale.append("Uptrend — price > 50DMA > 200DMA") }
            else if price < s50, s50 < s200 { score -= 0.40; rationale.append("Downtrend — price < 50DMA < 200DMA") }
            else if price > s200 { score += 0.15; rationale.append("Above the 200DMA (long-term bullish)") }
            else { score -= 0.15; rationale.append("Below the 200DMA (long-term bearish)") }
        } else if let s50 = sma50 {

            if price > s50 { score += 0.20; rationale.append("Above the 50DMA (uptrend, <200 bars history)") }
            else { score -= 0.20; rationale.append("Below the 50DMA (downtrend, <200 bars history)") }
        }

        let momWindowLabel = momPeriod >= 120 ? "6-month momentum" : "momentum (\(momPeriod)-day window)"
        if mom > 0 { score += 0.15; rationale.append(String(format: "+%.0f%% \(momWindowLabel)", mom)) }
        else if mom < 0 { score -= 0.15; rationale.append(String(format: "%.0f%% \(momWindowLabel)", mom)) }

        if let m = macd {
            if m.histogram > 0 { score += 0.10; rationale.append("MACD above signal (bullish)") }
            else if m.histogram < 0 { score -= 0.10; rationale.append("MACD below signal (bearish)") }
        }

        let trendCore = score

        let trending = er >= 0.30
        var rangeOversoldBounce = false
        if !trending {
            if rsi < 30 {

                if Self.oversoldBounceIsBuyable(closes) {
                    score += 0.25; rangeOversoldBounce = true
                    rationale.append(String(format: "RSI %.0f oversold in an intact uptrend — buy-the-dip", rsi))
                } else {
                    rationale.append(String(format: "RSI %.0f oversold but in a 12-1 downtrend — knife, not a dip (no credit)", rsi))
                }
            }
            else if rsi > 70 { score -= 0.25; rationale.append(String(format: "RSI %.0f overbought in a range — fade setup", rsi)) }
        } else {
            if rsi > 80 { score -= 0.10; rationale.append("RSI > 80 — extended; trail stops") }
            else if rsi < 20 { score += 0.10; rationale.append("RSI < 20 — washed out") }
        }

        let scoreBeforeConfirm = score

        if let highs, let lows, mom != 0,
           let vam = StockSageIndicators.volAdjustedMomentum(closes: closes, highs: highs, lows: lows) {
            if abs(vam) >= 5 {
                score += vam > 0 ? 0.05 : -0.05
                rationale.append(String(format: "Volatility-efficient trend (momentum ÷ ATR%% ≈ %.0f)", abs(vam)))
            }
        }

        if Self.relativeStrengthEnabled,
           let benchmarkCloses,
           let rs = StockSageIndicators.relativeStrength(symbolCloses: closes, benchmarkCloses: benchmarkCloses) {
            if rs > 0 { score += 0.08; rationale.append(String(format: "Leading the S&P (relative strength +%.0f%%)", rs)) }
            else if rs < 0 { score -= 0.08; rationale.append(String(format: "Lagging the S&P (relative strength %.0f%%)", rs)) }
        }

        let realizedVol = StockSageIndicators.annualizedVolatility(closes)

        let varScalar = Self.varianceScalar(realizedVol: realizedVol)

        let rawTrendFamily = trendCore + (score - scoreBeforeConfirm)
        let nonFamily      = score - rawTrendFamily

        var scaledFamily = rawTrendFamily * varScalar

        if abs(scaledFamily) > Self.trendFamilyCap {
            scaledFamily = (scaledFamily >= 0 ? 1.0 : -1.0) * Self.trendFamilyCap
        }

        score = scaledFamily + nonFamily

        if varScalar < 1.0, let vol = realizedVol {
            rationale.append(String(format: "High-vol regime — momentum scaled ×%.2f (target %.0f%% / realized %.0f%%)",
                                    varScalar, Self.varianceScalarTargetVol * 100, vol * 100))
        } else if abs(rawTrendFamily) > Self.trendFamilyCap {
            rationale.append(String(format: "Correlated trend signals capped at %.2f (raw ≈ %.2f) — one trend, not many",
                                    Self.trendFamilyCap, abs(rawTrendFamily)))
        }

        let regime: TradeAdvice.Regime = trending ? (score >= 0 ? .bullTrend : .bearTrend) : .range

        if regime != .bearTrend,
           let highs,
           let hp = StockSageIndicators.highProximity(price: price, highs: highs) {
            let w = Self.highProximityWeight

            let clampedPth = Swift.min(hp.pth, 1.0)
            let prox = Swift.max(0.0, w * (clampedPth - Self.highProximityNeutralAnchor))
            if prox > 0 {
                score += prox
                let honest = hp.effectiveWindow >= 252
                    ? String(format: "Near the 52-week high (%.0f%% of it) — anchoring continuation", hp.pth * 100)
                    : String(format: "Near its %d-bar high (%.0f%%, <252 bars — not a full 52wk high)", hp.effectiveWindow, hp.pth * 100)
                rationale.append(honest)
            }
        }

        var action = Self.actionForScore(score, trending: trending)

        if !trending {
            if case .strongBuy = action { action = rangeOversoldBounce ? .buy : .avoid }
            else if case .buy = action, !rangeOversoldBounce { action = .avoid }
        }
        let conviction = Swift.min(abs(score), 1.0)

        let isBuy = action == .buy || action == .strongBuy

        let isSell = action == .sell || action == .reduce

        var timeframeAligned = false
        var confluenceNote: String? = nil
        if isBuy || isSell {
            let dailyDirection = score > 0 ? 1 : (score < 0 ? -1 : 0)
            if let tf = StockSageIndicators.timeframeConfluence(closes: closes, dailyDirection: dailyDirection), tf.aligned {
                timeframeAligned = true
                let word = tf.direction > 0 ? "up" : "down"
                confluenceNote = "Three-timeframe confluence — 1-month, daily, and 1-year trends all \(word)"
                rationale.append(confluenceNote!)
            }
        }

        let (stop, target) = Self.stopTarget(action: action, price: price, atr: atr, realizedVol: realizedVol)
        let stopMult = Self.stopMultiple(forVol: realizedVol)
        let stopReason = realizedVol.map { String(format: "%.1f×ATR stop — sized for %.0f%% annualized volatility", stopMult, $0 * 100) }

        let weight = Self.suggestedWeight(action: action, conviction: conviction, price: price,
                                          stop: stop, target: target, realizedVol: realizedVol,
                                          calibration: nil)

        return TradeAdvice(action: action, conviction: conviction, regime: regime,
                           rationale: rationale, stopPrice: stop, targetPrice: target,
                           suggestedWeight: weight, caveat: caveat,
                           stopMultiplier: stopMult, stopReason: stopReason,
                           timeframeAligned: timeframeAligned, confluenceNote: confluenceNote)
    }

    nonisolated static let varianceScalarTargetVol = 0.20

    /// Epsilon floor for the realized-vol denominator — belt-and-suspenders guard against
    /// any sub-epsilon positive value slipping past the `v > 0` guard.
    nonisolated static let varianceScalarEps = 1e-8

    nonisolated static let highProximityWeight = 0.10

    nonisolated static let highProximityNeutralAnchor = 0.90

    nonisolated static func varianceScalar(realizedVol: Double?) -> Double {
        guard let v = realizedVol, v.isFinite, v > 0 else { return 1.0 }
        let raw = varianceScalarTargetVol / Swift.max(v, varianceScalarEps)
        guard raw.isFinite else { return 1.0 }
        return Swift.min(1.0, raw)
    }

    nonisolated static func suggestedWeight(action: TradeAdvice.Action, conviction: Double,
                                            price: Double, stop: Double?, target: Double?,
                                            realizedVol: Double?,
                                            calibration: StockSageConvictionCalibration? = nil) -> Double {
        let isBuy = action == .buy || action == .strongBuy
        let isSell = action == .sell || action == .reduce
        guard (isBuy || isSell), let stop, let target, price > 0 else { return 0 }
        let stopDistPct = abs(price - stop) / price
        guard stopDistPct > 0 else { return 0 }
        let rr = Swift.min(abs(target - price) / abs(price - stop), 50)
        let w = StockSageExpectedValue.winProbEstimate(conviction: conviction, calibration: calibration)
        let fStar = Swift.max(0, w - (1 - w) / rr)
        var riskFraction = Swift.min(fStar / 2, riskPerTrade)
        if let v = realizedVol { riskFraction /= StockSageExpectedValue.cryptoRiskScaler(annualizedVol: v) }
        return Swift.min(riskFraction / stopDistPct, maxWeight)
    }

    nonisolated static func stopMultiple(forVol realizedVol: Double?) -> Double {

        guard let v = realizedVol, v.isFinite else { return 2.0 }
        if v >= 0.70 { return 2.5 } else if v >= 0.40 { return 2.0 } else { return 1.5 }
    }

    nonisolated static func oversoldBounceIsBuyable(_ closes: [Double]) -> Bool {
        StockSageIndicators.trendOK(closes) ?? true
    }

    nonisolated static func actionForScore(_ score: Double, trending: Bool) -> TradeAdvice.Action {
        switch score {
        case 0.5...:        return .strongBuy
        case 0.2..<0.5:     return .buy
        case -0.2..<0.2:    return trending ? .hold : .avoid
        case -0.5 ..< -0.2: return .reduce
        default:            return .sell
        }
    }

    nonisolated static func stopTarget(action: TradeAdvice.Action, price: Double, atr: Double?,
                                       realizedVol: Double? = nil)
        -> (stop: Double?, target: Double?) {
        let isBuy = action == .buy || action == .strongBuy
        let isSell = action == .sell || action == .reduce
        guard (isBuy || isSell), price > 0 else { return (nil, nil) }

        let mult = stopMultiple(forVol: realizedVol)
        let fallbackPct = realizedVol.map { 0.08 * Swift.max(1.0, $0 / 0.50) } ?? 0.08
        let dist = (atr.map { $0 > 0 ? mult * $0 : price * fallbackPct }) ?? price * fallbackPct
        if isBuy {
            let s = price - dist
            guard s > 0 else { return (nil, nil) }
            return (s, price + 2 * (price - s))
        } else {
            let s = price + dist
            let t = price - 2 * (s - price)
            return (s, t > 0 ? t : nil)
        }
    }
}
