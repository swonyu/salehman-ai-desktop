import Foundation

// MARK: - Leverage / margin honesty (none of what leverage changes is upside)

struct LeverageRisk: Sendable, Equatable {
    let leverage: Double
    let entry: Double
    let liquidationMovePct: Double
    let liquidationPrice: Double
    let drawdownMultiplier: Double
    let canLoseMoreThanAccount: Bool
    let caveat: String
    nonisolated var verdict: String {
        if leverage <= 1 {
            return canLoseMoreThanAccount
                ? String(format: "%.1f×, but this instrument can lose MORE than the account (options/short/futures).", leverage)
                : String(format: "No leverage (%.1f×) — losses are 1×, and a long position can't be margin-liquidated.", leverage)
        }
        return String(format: "%.1f× — a %.1f%% adverse move wipes you (≈ %.2f); losses hit %.1f× as hard. Can lose MORE than the account.",
                      leverage, liquidationMovePct, liquidationPrice, drawdownMultiplier)
    }
}

enum StockSageLeverage {
    nonisolated static let caveat = "Leverage and options are NOT free upside: they multiply your loss and your risk of ruin by the same factor they multiply gains. At L× a 100/L% adverse move wipes the position, and a gap, funding or slippage THROUGH that level — or any options/futures position — can lose MORE than the entire account, leaving you owing money. Fees, funding and maintenance margin only move liquidation CLOSER."

    nonisolated static func assess(leverage L: Double, entry: Double,
                                   instrumentCanLoseMoreThanAccount: Bool = false,
                                   isShort: Bool = false) -> LeverageRisk? {
        guard L > 0, entry > 0 else { return nil }
        return LeverageRisk(leverage: L, entry: entry,
                            liquidationMovePct: 100 / L,
                            liquidationPrice: isShort
                                ? entry * (1 + 1 / L)
                                : Swift.max(0, entry * (1 - 1 / L)),
                            drawdownMultiplier: L,
                            canLoseMoreThanAccount: L > 1 || isShort || instrumentCanLoseMoreThanAccount,
                            caveat: caveat)
    }

    nonisolated static func assess(account: Double, notional: Double, entry: Double,
                                   instrumentCanLoseMoreThanAccount: Bool = false,
                                   isShort: Bool = false) -> LeverageRisk? {
        guard account > 0, notional > 0 else { return nil }
        return assess(leverage: notional / account, entry: entry,
                      instrumentCanLoseMoreThanAccount: instrumentCanLoseMoreThanAccount,
                      isShort: isShort)
    }
}
