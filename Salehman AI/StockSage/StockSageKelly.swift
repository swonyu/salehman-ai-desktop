import Foundation

// MARK: - Fractional Kelly position sizing

struct KellyResult: Sendable, Equatable {
    let edge: Double
    let fullKelly: Double
    let halfKelly: Double
    let quarterKelly: Double

    let suggestedFraction: Double
    let dollarsToAllocate: Double

    let note: String
    let caveat: String

    let costAdjustment: Double
}

struct CostProfile: Sendable, Equatable {
    let commissionPct: Double
    let slippagePct: Double
    let bidAskPct: Double
    nonisolated var roundTripR: Double { Swift.max(0, commissionPct + slippagePct + bidAskPct) / 100 }
}

struct PortfolioKelly: Sendable, Equatable {
    let scaledFractions: [Double]
    let bookRequestedHeat: Double
    let bookHeat: Double
    let scaleApplied: Double
    let maxPortfolioHeat: Double
    let caveat: String
}

enum StockSageKelly {
    nonisolated static let caveat = "Kelly assumes your win-rate and payoff estimates are accurate — they rarely are. Use a fraction (¼–½) and a hard cap; over-betting compounds into ruin."

    nonisolated static func inputs(winRate: Double, avgWinR: Double, avgLossR: Double)
        -> (winRate: Double, payoffRatio: Double)? {
        guard avgWinR > 0, avgLossR > 0 else { return nil }
        return (winRate, avgWinR / avgLossR)
    }

    /// Never suggest risking more than this share of the account, whatever Kelly says.
    nonisolated static let maxFraction = 0.20

    nonisolated static func compute(winRate: Double, payoffRatio: Double, accountSize: Double,
                                    costs: CostProfile? = nil) -> KellyResult {
        let w = Swift.max(0, Swift.min(1, winRate))
        let r = Swift.max(0.0001, payoffRatio)
        let costAdjustment = costs?.roundTripR ?? 0

        let netR = Swift.max(0.0001, r - costAdjustment)
        let edge = w * netR - (1 - w)

        let fStar = Swift.max(0, Swift.min(1, w - (1 - w) / netR))
        let half = fStar / 2
        let quarter = fStar / 4
        let suggested = Swift.min(maxFraction, half)

        let note: String
        if fStar <= 0 {
            note = costAdjustment > 0 && r - costAdjustment <= 0
                ? "Round-trip costs eat the entire reward — no edge left after costs."
                : "No positive edge — Kelly says don't bet."
        } else if half >= maxFraction {
            note = "Half-Kelly exceeds the \(Int(maxFraction * 100))% cap — capped for safety."
        } else if costAdjustment > 0 {
            note = "Half-Kelly recommended (reward cut ~\(String(format: "%.2f", costAdjustment))R for round-trip costs); full Kelly risks deep drawdowns."
        } else {
            note = "Half-Kelly recommended; full Kelly risks deep drawdowns."
        }

        return KellyResult(edge: edge, fullKelly: fStar, halfKelly: half, quarterKelly: quarter,
                           suggestedFraction: suggested,
                           dollarsToAllocate: suggested * Swift.max(0, accountSize),
                           note: note, caveat: caveat, costAdjustment: costAdjustment)
    }

    /// Scale a book of per-position fractions (each already half-Kelly-capped via suggestedFraction)
    /// so their SUM never exceeds `maxPortfolioHeat` — the collective over-bet per-position Kelly
    /// can't see. Uniform scaling preserves the per-position ranking; under the cap it's a no-op.
    nonisolated static func portfolioCap(_ perPositionFractions: [Double],
                                         maxPortfolioHeat: Double = 0.30) -> PortfolioKelly {
        let cap = Swift.min(1, Swift.max(0, maxPortfolioHeat))
        let fracs = perPositionFractions.map { Swift.max(0, $0) }
        let requested = fracs.reduce(0, +)
        let scale = (requested > cap && requested > 0) ? cap / requested : 1
        let scaled = fracs.map { $0 * scale }
        return PortfolioKelly(scaledFractions: scaled, bookRequestedHeat: requested,
                              bookHeat: scaled.reduce(0, +), scaleApplied: scale, maxPortfolioHeat: cap,
                              caveat: caveat + " Caps SUMMED stop-risk, not joint tail risk — correlated names can still gap together past this.")
    }
}
