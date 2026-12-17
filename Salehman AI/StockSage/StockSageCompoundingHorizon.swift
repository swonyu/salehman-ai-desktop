import Foundation

// MARK: - Hypothetical compounding horizon (time-to-double)

enum StockSageCompoundingHorizon {
    nonisolated static let caveat =
        "A HYPOTHETICAL scenario, not a forecast — actual is typically slower and riskier " +
        "(slippage, partial fills, reversal losses, regime shifts). Compounding an uncertain " +
        "weekly estimate over months multiplies its uncertainty; treat this as a rough " +
        "order-of-magnitude, not a plan."

    nonisolated static func weeksToTarget(weeklyReturn: Double, target: Double = 2.0) -> Double? {
        guard weeklyReturn.isFinite, target.isFinite else { return nil }
        guard target > 1 else { return 0 }
        guard weeklyReturn > 0 else { return nil }
        let base = 1 + weeklyReturn
        guard base > 0 else { return nil }
        let weeks = log(target) / log(base)
        guard weeks.isFinite, weeks >= 0 else { return nil }
        return weeks
    }
}
