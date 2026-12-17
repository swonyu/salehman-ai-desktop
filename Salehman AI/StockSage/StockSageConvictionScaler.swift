import Foundation

// MARK: - Conviction-scaled, regime-gated per-trade risk cap (FASTMONEY_BACKLOG #6)

enum StockSageConvictionScaler {
    nonisolated static let caveat =
        "Conviction scales SIZE, not odds — conviction is rule strength, not win probability; " +
        "bigger positions amplify both wins and losses. Never skip the stop."

    nonisolated static let maxRiskFraction = 0.02
    /// Floor: even rock-bottom conviction in a crisis regime still risks at least this much — the
    /// scaler shrinks size, it does not fully zero out a genuine buy signal.
    nonisolated static let minRiskFraction = 0.005

    nonisolated static func scaledRiskFraction(base: Double = 0.01, conviction: Double,
                                               regimeBias: Double) -> Double {
        guard base.isFinite, base > 0 else { return 0 }
        let c = conviction.isFinite ? Swift.max(0, Swift.min(1, conviction)) : 0
        let bias = (regimeBias.isFinite && regimeBias > 0) ? regimeBias : 1.0
        let convictionMultiplier = Swift.min(1.5, 0.5 + c)
        let raw = base * convictionMultiplier * bias

        let floor = Swift.min(minRiskFraction, base * 0.5)
        return Swift.max(floor, Swift.min(maxRiskFraction, raw))
    }
}
