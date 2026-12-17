import Foundation

// MARK: - Reward:risk quality

struct RewardRisk: Sendable, Equatable {
    enum Quality: String, Sendable {
        case poor   = "Poor"
        case fair   = "Fair"
        case strong = "Strong"
    }
    let ratio: Double
    let quality: Quality
    let breakevenWinRate: Double

    nonisolated var note: String {

        String(format: "R:R %.1f gross — %@; needs a >%.1f%% win-rate just to break even.",
               ratio, quality.rawValue, breakevenWinRate * 100)
    }
}

enum StockSageRewardRisk {
    nonisolated static func assess(entry: Double, stop: Double, target: Double) -> RewardRisk? {
        let risk = abs(entry - stop)
        let reward = abs(target - entry)
        guard risk > 0, reward > 0 else { return nil }
        let ratio = reward / risk
        let quality: RewardRisk.Quality = ratio >= 2.5 ? .strong : (ratio >= 1.5 ? .fair : .poor)
        return RewardRisk(ratio: ratio, quality: quality, breakevenWinRate: 1 / (1 + ratio))
    }
}
