import Foundation

// MARK: - Drawdown survival (the "stay in the game" check)

struct DrawdownScenario: Sendable, Equatable {
    let losses: Int
    let fraction: Double
    let survivalMultiple: Double

    nonisolated var drawdownPct: Double { 1 - survivalMultiple }

    nonisolated var isSteep: Bool { drawdownPct >= 0.20 }
}

enum StockSageRiskOfRuin {
    /// Account multiple after `losses` consecutive 1R stop-outs at risk `fraction`.
    /// nil for a non-positive streak or a fraction outside (0, 1).
    nonisolated static func scenario(losses: Int, fraction: Double) -> DrawdownScenario? {
        guard losses >= 1, fraction > 0, fraction < 1 else { return nil }
        return DrawdownScenario(losses: losses, fraction: fraction,
                                survivalMultiple: pow(1 - fraction, Double(losses)))
    }
}
