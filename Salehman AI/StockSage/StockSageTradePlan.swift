import Foundation

// MARK: - Trade-plan export

enum StockSageTradePlan {

    nonisolated private static func adaptivePrice(_ v: Double) -> String { StockSageCurrency.adaptivePrice(v) }

    nonisolated static func text(symbol: String, market: String, price: Double,
                                 advice: TradeAdvice, rewardRisk: RewardRisk?,
                                 size: PositionSize?, flags: [RiskFlag],
                                 ladder: PartialLadder? = nil,
                                 chandelierLevel: Double? = nil) -> String {
        var lines: [String] = []
        lines.append("TRADE PLAN — \(symbol) (\(market))")

        lines.append("Action: \(advice.action.rawValue) · signal strength \(Int(advice.conviction * 100))/100 · \(advice.regime.rawValue) — rules-based score, not a win probability")
        lines.append("Entry: \(adaptivePrice(price))")
        if let s = advice.stopPrice { lines.append("Stop: \(adaptivePrice(s))") }
        if let t = advice.targetPrice { lines.append("Target: \(adaptivePrice(t))") }
        if let rr = rewardRisk {

            lines.append(String(format: "R:R: %.1f gross (%@) — needs a >%.1f%% win-rate to break even",
                                rr.ratio, rr.quality.rawValue, rr.breakevenWinRate * 100))
        }

        if let ld = ladder, !ld.rungs.isEmpty {
            let rungText = ld.rungs.map { "\(adaptivePrice($0.price)) (+\(String(format: "%.1f", $0.rMultiple))R)" }.joined(separator: " / ")
            lines.append(String(format: "Scale-out (⅓ each): %@ — blended exit +%.1fR. Assumes each level fills.", rungText, ld.blendedExitR))
        }

        if let cl = chandelierLevel {
            lines.append("Chandelier exit: ~\(adaptivePrice(cl)) — a STARTING trailing level; move it up as new highs print, never down. An exit rule, not a target.")
        }
        if let ps = size {

            let atRisk = StockSageCurrency.approxAmount(ps.dollarsAtRisk, symbol: symbol)
            lines.append(String(format: "Size: %d shares · %@ at risk · %.0f%% of account",
                                ps.shares, atRisk, ps.pctOfAccount))

            if ps.pctOfAccount > 100 {
                lines.append(String(format: "⚠ Notional exceeds the account — needs margin/leverage; a gap THROUGH the stop can lose well more than the %@ stated risk.",
                                    atRisk))
            }
        }
        if !flags.isEmpty {
            lines.append("Risk flags: " + flags.map(\.label).joined(separator: ", "))
        }
        if !advice.rationale.isEmpty {
            lines.append("")
            lines.append("Why: " + advice.rationale.joined(separator: "; "))
        }
        lines.append("")
        lines.append(advice.caveat)
        return lines.joined(separator: "\n")
    }
}
