import Foundation

// MARK: - Downside-skew / left-tail read on a symbol's return distribution

struct ReturnShape: Sendable, Equatable {
    /// 3rd standardized moment of daily returns (population formula: mean(((r−μ)/σ)^3)).
    let skewness: Double
    /// max(0, −5th-percentile daily return) — a positive loss fraction.
    let downside95: Double

    let worstDay: Double
    /// True when skewness < −0.5 — historically asymmetric to the downside.
    let isLeftTailed: Bool
    /// One-line plain read of the distribution shape.
    let note: String
    /// The standing honesty caveat (always non-empty).
    let caveat: String
}

enum StockSageReturnShape {
    nonisolated static let caveat =
        "Sample skew over a short daily history is NOISY and dominated by a handful of days — " +
        "it describes the PAST distribution, not the next move, and a single fresh crash can flip it. " +
        "Read it as 'this name has historically had ugly down-days', never as a probability of a " +
        "future crash and never as a sizing input."

    nonisolated static func returnShape(closes: [Double]) -> ReturnShape? {
        let returns = StockSagePortfolioAnalytics.dailyReturns(closes)
        guard returns.count >= 30 else { return nil }

        let n = Double(returns.count)
        let mean = returns.reduce(0, +) / n

        let variance = returns.reduce(0.0) { $0 + ($1 - mean) * ($1 - mean) } / n
        let sd = variance.squareRoot()
        guard sd > 0 else { return nil }

        let skewness = returns.reduce(0.0) { acc, r in
            let z = (r - mean) / sd
            return acc + z * z * z
        } / n

        let downside95 = Swift.max(0, -StockSagePortfolioAnalytics.percentile(returns, 0.05))
        let worstDay = returns.min() ?? 0

        let isLeftTailed = skewness < -0.5 && downside95 > 0.02

        let note = isLeftTailed
            ? String(
                format: "Left-tailed: skew %.2f, worst day %.1f%%, 1-day 95%% downside %.1f%% — historically ugly down-days.",
                skewness, worstDay * 100, downside95 * 100)
            : String(
                format: "Roughly symmetric: skew %.2f, 1-day 95%% downside %.1f%%.",
                skewness, downside95 * 100)

        return ReturnShape(
            skewness: skewness,
            downside95: downside95,
            worstDay: worstDay,
            isLeftTailed: isLeftTailed,
            note: note,
            caveat: caveat)
    }
}
