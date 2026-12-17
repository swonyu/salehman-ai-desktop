import Foundation

// MARK: - Vol-of-vol sizing-reliability read (EDGE_RESEARCH #5)

struct VolStability: Sendable, Equatable {
    /// Population stdev / mean of the rolling annualized-vol series (scale-free, ≥ 0).
    let coeffOfVariation: Double
    /// Categorical stability band based on CoV thresholds.
    let band: Band
    /// 1 / (1 + CoV) ∈ (0, 1]; = 1 at CoV = 0, strictly decreasing in CoV.
    let sizingReliability: Double
    /// One-line plain read of the vol-stability regime.
    let note: String
    /// Standing honesty caveat (always non-empty).
    let caveat: String

    /// Categorical vol-of-vol regime.
    enum Band: Sendable, Equatable {

        case steady

        case choppy

        case erratic
    }
}

enum StockSageVolStability {

    private static let steadyMaxCoV: Double = 0.15
    private static let choppyMaxCoV: Double = 0.35

    nonisolated static let caveat =
        "This measures how STABLE the volatility inputs are (vol-of-vol), not whether the " +
        "trade is good — an erratic-vol name can still be a great setup; it just means your " +
        "ATR-stop width and position size are less trustworthy, so trade it smaller. It is a " +
        "backward-looking dispersion of the rolling realized-vol series, never a forecast of " +
        "future vol, and not an entry/exit signal."

    nonisolated static func volStability(
        closes: [Double],
        volWindow: Int = 21,
        historyWindow: Int = 126
    ) -> VolStability? {

        guard volWindow >= 2, historyWindow >= 2 else { return nil }

        guard closes.count >= volWindow + historyWindow else { return nil }

        var series: [Double] = []
        series.reserveCapacity(historyWindow)
        let firstAnchor = closes.count - historyWindow
        for i in firstAnchor..<closes.count {
            let slice = Array(closes[(i - volWindow + 1)...i])
            guard let v = StockSageIndicators.annualizedVolatility(slice),
                  v.isFinite, v > 0 else { continue }
            series.append(v)
        }

        guard series.count >= Swift.max(5, Int(Double(historyWindow) * 0.6)) else { return nil }

        let n = Double(series.count)
        let mean = series.reduce(0.0, +) / n

        let varP = series.reduce(0.0) { $0 + ($1 - mean) * ($1 - mean) } / n

        guard mean > 0 else { return nil }
        let cov = varP.squareRoot() / mean
        guard cov.isFinite else { return nil }

        let sizingReliability = 1.0 / (1.0 + cov)

        let band: VolStability.Band
        let note: String
        let covPct = cov * 100
        switch cov {
        case ..<steadyMaxCoV:
            band = .steady
            note = String(format: "Vol is steady (vol-of-vol CoV %.0f%%): ATR stops & sizing are reliable.", covPct)
        case ..<choppyMaxCoV:
            band = .choppy
            note = String(format: "Vol is choppy (vol-of-vol CoV %.0f%%): size with some caution — stop width drifts.", covPct)
        default:
            band = .erratic
            note = String(format: "Vol is erratic (vol-of-vol CoV %.0f%%): sizing inputs unstable — trade smaller.", covPct)
        }

        return VolStability(
            coeffOfVariation: cov,
            band: band,
            sizingReliability: sizingReliability,
            note: note,
            caveat: caveat
        )
    }
}
