import Foundation

// MARK: - Market regime ("risk-on / risk-off" meta-gauge)

struct MarketRegime: Sendable, Equatable {
    enum State: String, Sendable {
        case trendingBull = "Risk-On · Bull trend"
        case trendingBear = "Risk-Off · Bear trend"
        case ranging      = "Neutral · Range-bound"
        case crisis       = "Risk-Off · High volatility"
    }
    let state: State
    /// −1 (max risk-off) … +1 (max risk-on).
    let riskScore: Double
    /// Plain-language votes that produced the score.
    let signals: [String]

    let sizingBias: Double
    let caveat: String
}

enum StockSageRegime {

    nonisolated static let breadthSample: [String] = [
        "AAPL", "MSFT", "NVDA", "AMZN", "GOOGL", "META", "JPM", "TSLA",
        "SHEL.L", "SAP.DE", "7203.T", "0700.HK", "RELIANCE.NS", "BHP.AX",
    ]

    nonisolated static let caveat = "A market-wide risk gauge, not a forecast — it biases how much to size, it doesn't predict direction."

    nonisolated static func breadth(_ histories: [StockSagePriceHistory]) -> Double? {
        var eligible = 0, above = 0
        for h in histories {
            guard let sma = StockSageIndicators.sma(h.closes, period: 200), let price = h.latestClose else { continue }
            eligible += 1
            if price > sma { above += 1 }
        }
        return eligible > 0 ? Double(above) / Double(eligible) : nil
    }

    nonisolated static func adjustedWeight(base: Double, bias: Double, cap: Double) -> Double {
        guard base > 0 else { return 0 }
        return Swift.max(0, Swift.min(cap, base * bias))
    }

    nonisolated static func assess(indexCloses: [Double], vix: Double?, breadthAbove200: Double?) -> MarketRegime {
        var signals: [String] = []
        var score = 0.0

        if let sma200 = StockSageIndicators.sma(indexCloses, period: 200), let price = indexCloses.last {
            if price > sma200 { score += 0.40; signals.append("S&P 500 above its 200-day average (uptrend)") }
            else { score -= 0.40; signals.append("S&P 500 below its 200-day average (downtrend)") }
        }

        if let rsi = StockSageIndicators.rsi(indexCloses) {
            if rsi > 55 { score += 0.10; signals.append(String(format: "Index RSI %.0f — firm momentum", rsi)) }
            else if rsi < 45 { score -= 0.10; signals.append(String(format: "Index RSI %.0f — soft momentum", rsi)) }
        }

        if let b = breadthAbove200 {
            if b >= 0.70 { score += 0.25; signals.append(String(format: "Broad strength — %.0f%% of names above their 200DMA", b * 100)) }
            else if b <= 0.30 { score -= 0.25; signals.append(String(format: "Narrow/weak — only %.0f%% above their 200DMA", b * 100)) }
            else { signals.append(String(format: "Mixed breadth — %.0f%% above their 200DMA", b * 100)) }
        }

        var crisis = false
        if let vix {
            if vix >= 40 { score -= 0.40; crisis = true; signals.append(String(format: "VIX %.0f — crisis-level volatility", vix)) }
            else if vix >= 20 { score -= 0.15; signals.append(String(format: "VIX %.0f — elevated volatility", vix)) }
            else { score += 0.10; signals.append(String(format: "VIX %.0f — calm", vix)) }
        }

        let risk = Swift.max(-1.0, Swift.min(1.0, score))
        let state: MarketRegime.State
        if crisis { state = .crisis }
        else if risk >= 0.40 { state = .trendingBull }
        else if risk <= -0.40 { state = .trendingBear }
        else { state = .ranging }

        let sizingBias = crisis ? 0.25 : Swift.max(0.40, Swift.min(1.25, 0.75 + risk * 0.5))

        return MarketRegime(state: state, riskScore: risk, signals: signals,
                            sizingBias: sizingBias, caveat: caveat)
    }
}
