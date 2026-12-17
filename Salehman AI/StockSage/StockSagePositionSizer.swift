import Foundation

// MARK: - Position-size calculator

struct PositionSize: Sendable, Equatable {
    let shares: Int
    let dollarsAtRisk: Double
    let notional: Double
    let pctOfAccount: Double
    let riskPerShare: Double
}

enum StockSagePositionSizer {
    /// Size so a stop-out loses ≈ `riskFraction` of `account`. nil for invalid
    /// inputs (non-positive) or entry == stop (undefined risk → not infinite size).
    nonisolated static func size(account: Double, riskFraction: Double,
                                 entry: Double, stop: Double) -> PositionSize? {

        guard account > 0, riskFraction > 0, entry > 0, stop > 0,
              account.isFinite, riskFraction.isFinite, entry.isFinite, stop.isFinite else { return nil }
        let riskPerShare = abs(entry - stop)
        guard riskPerShare > 0 else { return nil }
        let riskBudget = account * riskFraction

        let raw = (riskBudget / riskPerShare).rounded(.down)
        guard raw.isFinite, raw >= 0, let shares = Int(exactly: raw) else { return nil }
        let notional = Double(shares) * entry
        return PositionSize(
            shares: shares,
            dollarsAtRisk: Double(shares) * riskPerShare,
            notional: notional,
            pctOfAccount: notional / account * 100,
            riskPerShare: riskPerShare)
    }

    nonisolated static func size(accountUSD: Double, riskFraction: Double,
                                 entry: Double, stop: Double,
                                 rawUnitToUSD: Double) -> PositionSize? {
        guard rawUnitToUSD > 0, rawUnitToUSD.isFinite else { return nil }
        return size(account: accountUSD / rawUnitToUSD, riskFraction: riskFraction,
                    entry: entry, stop: stop)
    }

    nonisolated static func size(account: Double, riskFraction: Double,
                                 entry: Double, stop: Double,
                                 symbol: String, fxRatesToUSD: [String: Double]) -> PositionSize? {
        if let rawUnit = rawQuoteUnitToUSD(symbol: symbol, fxRatesToUSD: fxRatesToUSD) {
            return size(accountUSD: account, riskFraction: riskFraction, entry: entry, stop: stop,
                        rawUnitToUSD: rawUnit)
        }
        return size(account: account, riskFraction: riskFraction, entry: entry, stop: stop)
    }

    nonisolated static func rawQuoteUnitToUSD(symbol: String, fxRatesToUSD: [String: Double]) -> Double? {
        let ccy = StockSageCurrency.conversionCurrencyForSymbol(symbol)
        guard ccy != "USD", let rate = fxRatesToUSD[ccy] else { return nil }
        return StockSageCurrency.majorUnitValue(symbol: symbol, rawValue: 1) * rate
    }

    nonisolated static func summaryLine(_ ps: PositionSize, riskPct: Double, symbol: String = "",
                                        pctOverride: Double? = nil) -> String {
        let atRisk = symbol.isEmpty ? String(format: "≈$%.0f", ps.dollarsAtRisk)
                                    : StockSageCurrency.approxAmount(ps.dollarsAtRisk, symbol: symbol)
        let base = String(format: "%d shares %@ at risk (%.0f%% of acct) at %.1f%%/trade — sizes the LOSS, not a profit promise.",
               ps.shares, atRisk, pctOverride ?? ps.pctOfAccount, riskPct)
        guard ps.shares == 0 else { return base }
        return base + " Below the 1-share minimum at your account size — not fundable as sized."
    }
}
