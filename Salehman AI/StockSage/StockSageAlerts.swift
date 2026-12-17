import Foundation

// MARK: - Signal alerts (pure crossing detector)

struct IdeaAlert: Sendable, Equatable, Identifiable {
    enum Kind: String, Sendable {
        case flipBullish = "Turned bullish"
        case flipBearish = "Turned bearish"
        case stopBreach  = "Stop breached"
        case targetHit   = "Target reached"
    }

    let id: UUID
    let symbol: String
    let kind: Kind
    let detail: String
    let price: Double

    nonisolated init(id: UUID = UUID(), symbol: String, kind: Kind, detail: String, price: Double) {
        self.id = id; self.symbol = symbol; self.kind = kind; self.detail = detail; self.price = price
    }

    /// Bearish events (stop breach, turned bearish) read as warnings.
    nonisolated var isWarning: Bool { kind == .stopBreach || kind == .flipBearish }
}

enum StockSageAlerts {
    private nonisolated static let bullish: Set<TradeAdvice.Action> = [.strongBuy, .buy]
    private nonisolated static let bearish: Set<TradeAdvice.Action> = [.sell, .reduce]

    nonisolated static func detect(previous: [StockSageIdea], current: [StockSageIdea]) -> [IdeaAlert] {
        let prevBy = Dictionary(previous.map { ($0.symbol.uppercased(), $0) }, uniquingKeysWith: { a, _ in a })
        var alerts: [IdeaAlert] = []
        for idea in current {
            guard let prev = prevBy[idea.symbol.uppercased()] else { continue }
            let now = idea.advice.action
            let was = prev.advice.action

            if now != was {
                if bullish.contains(now), !bullish.contains(was) {
                    alerts.append(IdeaAlert(symbol: idea.symbol, kind: .flipBullish,
                                            detail: "\(was.rawValue) → \(now.rawValue)", price: idea.price))
                } else if bearish.contains(now), !bearish.contains(was) {
                    alerts.append(IdeaAlert(symbol: idea.symbol, kind: .flipBearish,
                                            detail: "\(was.rawValue) → \(now.rawValue)", price: idea.price))
                }
            }

            let isShort = bearish.contains(idea.advice.action)
            let prevP = prev.price, nowP = idea.price
            if let stop = idea.advice.stopPrice {
                let breached: Bool
                if isShort { breached = prevP < stop && nowP >= stop }
                else { breached = prevP > stop && nowP <= stop }
                if breached {
                    alerts.append(IdeaAlert(symbol: idea.symbol, kind: .stopBreach,
                                            detail: String(format: "Price %.2f broke the %.2f stop", nowP, stop),
                                            price: idea.price))
                }
            }
            if let target = idea.advice.targetPrice {
                let hit: Bool
                if isShort { hit = prevP > target && nowP <= target }
                else { hit = prevP < target && nowP >= target }
                if hit {
                    alerts.append(IdeaAlert(symbol: idea.symbol, kind: .targetHit,
                                            detail: String(format: "Price %.2f reached the %.2f target", nowP, target),
                                            price: idea.price))
                }
            }
        }
        return alerts
    }
}
