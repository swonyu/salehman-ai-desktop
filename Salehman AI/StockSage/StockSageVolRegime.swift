import Foundation

// MARK: - Per-symbol realized-vol regime brake (Edge Research #1)

struct VolRegime: Sendable, Equatable {

    let current: Double

    let median: Double
    /// Empirical CDF rank of current vol in its own history (0 = calmest, 1 = most elevated).
    let percentile: Double
    /// Position-size multiplier ≤1 that encodes both absolute and relative vol stress. 1.0 = no brake.
    let sizingMultiplier: Double
    let note: String
    let caveat: String
}

enum StockSageVolRegime {
    nonisolated static let caveat = "A risk gate, not a forecast — brakes position SIZE when a name's own realized vol is historically elevated. Does NOT predict direction. The leverage effect is documented strongest for equities/credit; for FX/commodities the brake is a heuristic, not a peer-reviewed result. Percentile-of-own-history is regime-blind: a structurally high-vol era can read 'calm' at absolutely dangerous levels — the absolute-vol anchor corrects for this."

    nonisolated static func regime(closes: [Double],
                                   volWindow: Int = 21,
                                   historyWindow: Int = 252,
                                   periodsPerYear: Double = 252) -> VolRegime? {
        let minBars = volWindow + historyWindow
        guard closes.count >= minBars else { return nil }

        var series: [Double] = []
        series.reserveCapacity(historyWindow)
        let start = closes.count - historyWindow
        for i in start ..< closes.count {
            let window = Array(closes[(i - volWindow + 1)...i])
            guard let v = StockSageIndicators.annualizedVolatility(window, periodsPerYear: periodsPerYear),
                  v.isFinite, v > 0 else { continue }
            series.append(v)
        }
        guard series.count >= 5 else { return nil }

        let current = series.last!
        let sorted = series.sorted()
        let median = StockSagePortfolioAnalytics.percentile(sorted, 0.5)

        let pct = Double(series.filter { $0 <= current }.count) / Double(series.count)

        let mult = sizingMultiplier(percentile: pct, currentVol: current, medianVol: median)

        let pctLabel = Int((pct * 100).rounded())
        let note: String
        if pct < 0.5 {
            note = String(format: "Vol in the %dth percentile of its own 12-month history (%.0f%% realized vs. %.0f%% median) — calm; no brake applied.",
                          pctLabel, current * 100, median * 100)
        } else if mult >= 0.95 {
            note = String(format: "Vol in the %dth percentile (%.0f%% realized vs. %.0f%% median) — slightly elevated; minimal brake (×%.2f).",
                          pctLabel, current * 100, median * 100, mult)
        } else {
            note = String(format: "Vol in the %dth percentile of its own 12-month history (%.0f%% realized vs. %.0f%% median) — elevated; position braked to ×%.2f.",
                          pctLabel, current * 100, median * 100, mult)
        }

        return VolRegime(current: current, median: median, percentile: pct,
                         sizingMultiplier: mult, note: note, caveat: caveat)
    }

    nonisolated static func sizingMultiplier(percentile: Double,
                                             currentVol: Double,
                                             medianVol: Double) -> Double {

        let absFloor = medianVol * 0.01
        let absoluteBrake = Swift.min(1.0, medianVol / Swift.max(absFloor, currentVol))

        let percentileBrake = Swift.max(0.5, 1.0 - Swift.max(0.0, percentile - 0.5))

        return Swift.max(0.25, Swift.min(absoluteBrake, percentileBrake))
    }
}
