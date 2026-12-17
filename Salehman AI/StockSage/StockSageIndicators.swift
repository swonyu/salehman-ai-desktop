import Foundation

// MARK: - StockSageIndicators

enum StockSageIndicators {

    /// Simple moving average of the last `period` values.
    nonisolated static func sma(_ values: [Double], period: Int) -> Double? {
        guard period > 0, values.count >= period else { return nil }
        return values.suffix(period).reduce(0, +) / Double(period)
    }

    /// Final exponential moving average (seeded with the SMA of the first window).
    nonisolated static func ema(_ values: [Double], period: Int) -> Double? {
        emaSeries(values, period: period).last
    }

    /// Full EMA series — newest last, length `values.count - period + 1`.
    /// Empty when there isn't enough data. Used by MACD.
    nonisolated static func emaSeries(_ values: [Double], period: Int) -> [Double] {
        guard period > 0, values.count >= period else { return [] }
        let k = 2.0 / (Double(period) + 1.0)
        var e = values.prefix(period).reduce(0, +) / Double(period)
        var out = [e]
        for v in values.dropFirst(period) {
            e = v * k + e * (1 - k)
            out.append(e)
        }
        return out
    }

    nonisolated static func rsi(_ closes: [Double], period: Int = 14) -> Double? {
        guard period > 0, closes.count > period else { return nil }
        var gains = 0.0, losses = 0.0
        for i in 1...period {
            let change = closes[i] - closes[i - 1]
            if change >= 0 { gains += change } else { losses -= change }
        }
        var avgGain = gains / Double(period)
        var avgLoss = losses / Double(period)
        if closes.count > period + 1 {
            for i in (period + 1)..<closes.count {
                let change = closes[i] - closes[i - 1]
                let g = change > 0 ? change : 0
                let l = change < 0 ? -change : 0
                avgGain = (avgGain * Double(period - 1) + g) / Double(period)
                avgLoss = (avgLoss * Double(period - 1) + l) / Double(period)
            }
        }
        guard avgLoss != 0 else { return avgGain == 0 ? 50 : 100 }
        let rs = avgGain / avgLoss
        return 100 - 100 / (1 + rs)
    }

    struct MACDValue: Sendable, Equatable {
        let macd: Double
        let signal: Double
        let histogram: Double
    }

    nonisolated static func macd(_ closes: [Double], fast: Int = 12, slow: Int = 26, signalPeriod: Int = 9) -> MACDValue? {
        guard fast < slow, closes.count >= slow + signalPeriod else { return nil }
        let fastSeries = emaSeries(closes, period: fast)
        let slowSeries = emaSeries(closes, period: slow)
        guard !fastSeries.isEmpty, !slowSeries.isEmpty else { return nil }

        let count = min(fastSeries.count, slowSeries.count)
        let macdLine = zip(fastSeries.suffix(count), slowSeries.suffix(count)).map { $0 - $1 }
        guard let signal = ema(macdLine, period: signalPeriod), let last = macdLine.last else { return nil }
        return MACDValue(macd: last, signal: signal, histogram: last - signal)
    }

    nonisolated static func atr(highs: [Double], lows: [Double], closes: [Double], period: Int = 14) -> Double? {
        let n = closes.count
        guard period > 0, n > period, highs.count == n, lows.count == n else { return nil }
        var trs: [Double] = []
        trs.reserveCapacity(n - 1)
        for i in 1..<n {
            let tr = Swift.max(highs[i] - lows[i],
                               abs(highs[i] - closes[i - 1]),
                               abs(lows[i] - closes[i - 1]))
            trs.append(tr)
        }
        guard trs.count >= period else { return nil }
        var atr = trs.prefix(period).reduce(0, +) / Double(period)
        for tr in trs.dropFirst(period) {
            atr = (atr * Double(period - 1) + tr) / Double(period)
        }
        return atr
    }

    /// Kaufman Efficiency Ratio over `period`: |net change| ÷ Σ|step changes|.
    /// 0 = pure chop (mean-reverting), 1 = clean trend. A simple, robust regime
    /// discriminator (substitutes for ADX without its complexity).
    nonisolated static func efficiencyRatio(_ closes: [Double], period: Int = 20) -> Double? {
        guard period > 0, closes.count > period else { return nil }
        let window = Array(closes.suffix(period + 1))
        guard let first = window.first, let last = window.last else { return nil }
        let net = abs(last - first)
        var noise = 0.0
        for i in 1..<window.count { noise += abs(window[i] - window[i - 1]) }
        guard noise != 0 else { return 0 }
        return net / noise
    }

    nonisolated static func annualizedVolatility(_ closes: [Double], periodsPerYear: Double = 252) -> Double? {
        guard closes.count >= 3 else { return nil }
        var rets: [Double] = []
        for i in 1..<closes.count where closes[i - 1] > 0 && closes[i] > 0 {
            rets.append(log(closes[i] / closes[i - 1]))
        }
        guard rets.count >= 2 else { return nil }
        let mean = rets.reduce(0, +) / Double(rets.count)
        let variance = rets.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(rets.count - 1)
        return variance.squareRoot() * periodsPerYear.squareRoot()
    }

    nonisolated static func returnOverPeriod(_ closes: [Double], period: Int) -> Double? {
        guard period > 0, closes.count > period else { return nil }
        let past = closes[closes.count - 1 - period]
        guard past != 0, let last = closes.last else { return nil }
        return (last - past) / past * 100
    }

    nonisolated static func volumeConfirmation(closes: [Double], volumes: [Double],
                                               lookback: Int = 20, recentBars: Int = 3)
        -> (confirmed: Bool, ratio: Double)? {
        guard volumes.count == closes.count, lookback > 0, recentBars > 0,
              volumes.count >= lookback + recentBars else { return nil }
        let recent = volumes.suffix(recentBars)
        let prior  = volumes.dropLast(recentBars).suffix(lookback)
        let recentAvg = recent.reduce(0, +) / Double(recent.count)
        let priorAvg  = prior.reduce(0, +) / Double(prior.count)
        guard priorAvg > 0 else { return nil }
        let ratio = recentAvg / priorAvg
        return (confirmed: ratio >= 1.0, ratio: ratio)
    }

    nonisolated static func relativeStrength(symbolCloses: [Double], benchmarkCloses: [Double],
                                             period: Int = 126) -> Double? {
        guard let symRet = returnOverPeriod(symbolCloses, period: period),
              let benchRet = returnOverPeriod(benchmarkCloses, period: period) else { return nil }
        return symRet - benchRet
    }

    nonisolated static func volAdjustedMomentum(closes: [Double], period: Int = 126, atrPeriod: Int = 14,
                                                highs: [Double], lows: [Double]) -> Double? {
        guard let mom = returnOverPeriod(closes, period: period),
              let a = atr(highs: highs, lows: lows, closes: closes, period: atrPeriod),
              let price = closes.last, price > 0 else { return nil }
        let atrPct = a / price * 100
        guard atrPct > 0 else { return nil }
        return mom / atrPct
    }

    nonisolated static func timeSeriesMomentum(_ closes: [Double], lookback: Int = 252, skipRecent: Int = 21) -> Double? {
        guard lookback > skipRecent, skipRecent >= 0, closes.count > lookback else { return nil }
        let startIdx = closes.count - 1 - lookback
        let endIdx   = closes.count - 1 - skipRecent
        guard startIdx >= 0, endIdx > startIdx else { return nil }
        let past = closes[startIdx]
        guard past != 0 else { return nil }
        return (closes[endIdx] - past) / past * 100
    }

    nonisolated static func trendOK(_ closes: [Double], lookback: Int = 252, skipRecent: Int = 21) -> Bool? {
        timeSeriesMomentum(closes, lookback: lookback, skipRecent: skipRecent).map { $0 > 0 }
    }

    nonisolated static func donchian(highs: [Double], lows: [Double], period: Int = 20)
        -> (upper: Double, lower: Double)? {
        guard period > 0, highs.count >= period, lows.count >= period,
              let upper = highs.suffix(period).max(), let lower = lows.suffix(period).min() else { return nil }
        return (upper, lower)
    }

    /// A long breakout fires when `price` closes STRICTLY above the channel's upper band
    /// (equalling the band is not a breakout). Build `channel` on bars excluding the current
    /// one, then pass the current close, to keep the trigger free of look-ahead.
    nonisolated static func isBreakout(price: Double, channel: (upper: Double, lower: Double)) -> Bool {
        price > channel.upper
    }

    nonisolated static func highProximity(price: Double, highs: [Double], window: Int = 252)
        -> (pth: Double, effectiveWindow: Int)? {
        guard price > 0, !highs.isEmpty, window > 0 else { return nil }
        let w = Swift.min(window, highs.count)
        guard let maxHigh = highs.suffix(w).max(), maxHigh > 0 else { return nil }
        return (pth: price / maxHigh, effectiveWindow: w)
    }

    nonisolated static func timeframeConfluence(closes: [Double], dailyDirection: Int,
                                                shortPeriod: Int = 21, neutralBandPct: Double = 1.0)
    -> (aligned: Bool, direction: Int, long: Int, short: Int?)? {
        guard let longUp = trendOK(closes) else { return nil }
        guard let sma200 = sma(closes, period: 200), let price = closes.last, price > 0 else { return nil }
        guard longUp == (price > sma200) else { return nil }
        let longDir = longUp ? 1 : -1
        guard let shortReturn = returnOverPeriod(closes, period: shortPeriod) else { return nil }
        let shortDir = abs(shortReturn) < neutralBandPct ? 0 : (shortReturn > 0 ? 1 : -1)
        guard shortDir != 0, dailyDirection != 0 else {
            return (aligned: false, direction: 0, long: longDir, short: shortDir == 0 ? nil : shortDir)
        }
        let aligned = longDir == dailyDirection && dailyDirection == shortDir
        return (aligned: aligned, direction: aligned ? dailyDirection : 0, long: longDir, short: shortDir)
    }
}
