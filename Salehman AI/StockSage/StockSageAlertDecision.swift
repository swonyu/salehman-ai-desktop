import Foundation

// MARK: - Alert decision (what's worth a notification)

struct StockSageAlert: Sendable, Equatable {
    enum Kind: String, Sendable {
        case newStrongBuy  = "Strong Buy"
        case newStrongSell = "Strong Sell"
        case flip          = "Signal flip"
        case stopBreach    = "Stop breached"
        case targetHit     = "Target hit"
    }
    let symbol: String
    let kind: Kind
    let reason: String
}

enum StockSageAlertDecision {
    /// Decide the single most-actionable alert for this update, or nil to stay silent.
    /// Priority: a price level CROSSED this bar (stop, then target) beats a signal change;
    /// signal alerts dedupe against `lastAlertedRecommendation` so the same one never repeats.
    nonisolated static func evaluate(symbol: String,
                                     recommendation: StockSageRecommendation,
                                     price: Double,
                                     priorPrice: Double,
                                     stop: Double?,
                                     target: Double?,
                                     lastAlertedRecommendation: StockSageRecommendation?) -> StockSageAlert? {

        let isShort = recommendation == .sell || recommendation == .strongSell

        if let s = stop, s > 0 {
            let breached: Bool
            if isShort { breached = priorPrice < s && price >= s }
            else { breached = priorPrice > s && price <= s }
            if breached {
                let rel = isShort ? "≥" : "≤"
                return StockSageAlert(symbol: symbol, kind: .stopBreach,
                                      reason: "\(symbol) hit its stop (\(fmt(price)) \(rel) \(fmt(s))) — the setup is invalidated; risk is realized.")
            }
        }

        if let t = target, t > 0 {
            let hit: Bool
            if isShort { hit = priorPrice > t && price <= t }
            else { hit = priorPrice < t && price >= t }
            if hit {
                let rel = isShort ? "≤" : "≥"
                return StockSageAlert(symbol: symbol, kind: .targetHit,
                                      reason: "\(symbol) reached its target (\(fmt(price)) \(rel) \(fmt(t))) — consider taking profit or trailing the stop.")
            }
        }

        let isStrong = recommendation == .strongBuy || recommendation == .strongSell
        guard isStrong, recommendation != lastAlertedRecommendation else { return nil }

        let flipped = (recommendation == .strongBuy && lastAlertedRecommendation == .strongSell)
            || (recommendation == .strongSell && lastAlertedRecommendation == .strongBuy)
        if flipped {
            return StockSageAlert(symbol: symbol, kind: .flip,
                                  reason: "\(symbol) FLIPPED to \(recommendation.rawValue) — re-evaluate any open position.")
        }
        return StockSageAlert(symbol: symbol,
                              kind: recommendation == .strongBuy ? .newStrongBuy : .newStrongSell,
                              reason: "\(symbol): new \(recommendation.rawValue) signal — check the plan before acting.")
    }

    private nonisolated static func fmt(_ v: Double) -> String { StockSageCurrency.adaptivePrice(v) }
}
