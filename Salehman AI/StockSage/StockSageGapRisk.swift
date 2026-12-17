import Foundation

// MARK: - Gap risk: a stop is a TRIGGER, not a guaranteed fill

enum TradeSide: Sendable, Equatable { case long, short }

struct GapRiskScenario: Sendable, Equatable {
    let side: TradeSide
    let gapPct: Double
    let entry, stop, gapFillPrice, riskPerShare, lossPerShare, shares: Double
    let plannedRiskDollars, dollarsLost, beyondPlanDollars, rMultiple: Double
    let accountEquity, accountLossPct: Double
    nonisolated var blowsThroughStop: Bool { gapPct > 0 }

    nonisolated var exceedsAccount: Bool { accountLossPct > 1.0 }
    nonisolated var caveat: String { StockSageGapRisk.caveat }
    nonisolated var verdict: String {
        let pct = Int((accountLossPct * 100).rounded())
        if exceedsAccount {
            return String(format: "A %.0f%% gap through your stop ≈ %.1fR (~%d%% of the account — MORE than you have; you could owe the broker).", gapPct * 100, rMultiple, pct)
        }
        return String(format: "A %.0f%% gap through your stop ≈ %.1fR (~%d%% of the account) — worse than the planned −1R.", gapPct * 100, rMultiple, pct)
    }
}

enum StockSageGapRisk {
    nonisolated static let caveat = "A stop is a trigger, not a guaranteed fill. Overnight, weekend, earnings and 24/7-crypto gaps can open far THROUGH your stop — you exit at the gap price, not the stop, so the loss exceeds the planned 1R. With leverage or options the loss can be MORE than your entire account (you can owe the broker). This models ONE clean gap fill; a thin or halted book or a cascading liquidation can be worse still. Never a maximum, never a probability, never advice."

    nonisolated static func scenario(side: TradeSide, entry: Double, stop: Double, shares: Double,
                                     gapPct: Double, accountEquity: Double) -> GapRiskScenario? {
        let riskPerShare = abs(entry - stop)
        guard riskPerShare > 0, shares > 0, accountEquity > 0, gapPct >= 0, entry > 0, stop > 0 else { return nil }
        switch side {
        case .long:  guard stop < entry else { return nil }
        case .short: guard stop > entry else { return nil }
        }
        let gapFill: Double, lossPerShare: Double
        switch side {

        case .long:  gapFill = Swift.max(0, stop * (1 - gapPct)); lossPerShare = entry - gapFill
        case .short: gapFill = stop * (1 + gapPct); lossPerShare = gapFill - entry
        }
        let dollarsLost = shares * lossPerShare
        let planned = shares * riskPerShare
        return GapRiskScenario(side: side, gapPct: gapPct, entry: entry, stop: stop,
                               gapFillPrice: gapFill, riskPerShare: riskPerShare, lossPerShare: lossPerShare,
                               shares: shares, plannedRiskDollars: planned, dollarsLost: dollarsLost,
                               beyondPlanDollars: dollarsLost - planned, rMultiple: lossPerShare / riskPerShare,
                               accountEquity: accountEquity, accountLossPct: dollarsLost / accountEquity)
    }

    nonisolated static func worstCase(side: TradeSide, entry: Double, stop: Double, shares: Double,
                                      accountEquity: Double,
                                      gaps: [Double] = [0.05, 0.08, 0.20, 0.35]) -> [GapRiskScenario] {
        gaps.sorted().compactMap { scenario(side: side, entry: entry, stop: stop, shares: shares, gapPct: $0,
                                            accountEquity: accountEquity) }
    }

    nonisolated static func fromPosition(_ ps: PositionSize, side: TradeSide, stop: Double, entry: Double,
                                         accountEquity: Double, gapPct: Double) -> GapRiskScenario? {
        scenario(side: side, entry: entry, stop: stop, shares: Double(ps.shares), gapPct: gapPct,
                 accountEquity: accountEquity)
    }
}
