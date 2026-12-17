import Foundation

// MARK: - Pre-trade gate ("should I take this trade?")

struct TradeGateCheck: Sendable, Equatable {
    enum Level: String, Sendable { case pass, warn, fail }
    let level: Level
    let label: String
}

struct TradeGateVerdict: Sendable, Equatable {
    enum Decision: String, Sendable {
        case clear   = "Clear to trade"
        case caution = "Proceed with caution"
        case blocked = "Don't take this trade"
    }
    let decision: Decision
    let checks: [TradeGateCheck]
    nonisolated var caveat: String {
        "A discipline checklist, not a profit signal — clearing it means the trade isn't obviously reckless, not that it wins. Risk control > signal."
    }
    nonisolated var passes: Int { checks.filter { $0.level == .pass }.count }
    nonisolated var warns: Int { checks.filter { $0.level == .warn }.count }
    nonisolated var fails: Int { checks.filter { $0.level == .fail }.count }
}

enum StockSageTradeGate {

    nonisolated static func evaluate(hasStop: Bool,
                                     rewardToRisk: Double?,
                                     riskFraction: Double,
                                     maxRiskFraction: Double = 0.02,
                                     maxCorrelation: Double? = nil,
                                     daysToEarnings: Int? = nil,
                                     rrIsNet: Bool = false) -> TradeGateVerdict {
        var checks: [TradeGateCheck] = []
        let rrPrefix = rrIsNet ? "Net reward:risk (after est. costs)" : "Reward:risk"

        checks.append(hasStop
            ? TradeGateCheck(level: .pass, label: "Stop defined — risk is bounded")
            : TradeGateCheck(level: .fail, label: "No stop — risk is UNDEFINED; set one before entering"))

        if riskFraction <= 0 {
            checks.append(TradeGateCheck(level: .fail, label: "Risk fraction must be positive"))
        } else if riskFraction <= maxRiskFraction {
            checks.append(TradeGateCheck(level: .pass, label: String(format: "Risk %.1f%% within the %.1f%% cap", riskFraction * 100, maxRiskFraction * 100)))
        } else {
            checks.append(TradeGateCheck(level: .fail, label: String(format: "Risk %.1f%% EXCEEDS the %.1f%% cap — size down", riskFraction * 100, maxRiskFraction * 100)))
        }

        if let rr = rewardToRisk {
            if rr >= 2 { checks.append(TradeGateCheck(level: .pass, label: String(format: "%@ %.1f:1 — positive skew", rrPrefix, rr))) }
            else if rr >= 1 { checks.append(TradeGateCheck(level: .warn, label: String(format: "%@ %.1f:1 — thin; below 2:1", rrPrefix, rr))) }

            else if rr >= 0 { checks.append(TradeGateCheck(level: .fail, label: String(format: "%@ %.1f:1 — sub-1R; reward below the risk", rrPrefix, rr))) }
            else { checks.append(TradeGateCheck(level: .fail, label: String(format: "%@ %.1f:1 — costs exceed the reward (net-negative)", rrPrefix, rr))) }
        } else {
            checks.append(TradeGateCheck(level: .warn, label: "No target set — define one to judge skew"))
        }

        if let c = maxCorrelation, c >= 0.8 {
            checks.append(TradeGateCheck(level: .warn, label: String(format: "Highly correlated (%.2f) with a holding — sizes as one bet, not two", c)))
        } else if let c = maxCorrelation, c >= 0.5 {
            checks.append(TradeGateCheck(level: .pass, label: String(format: "Moderate correlation %.2f — partial overlap with your book", c)))
        } else if let c = maxCorrelation {
            checks.append(TradeGateCheck(level: .pass, label: String(format: "Low correlation (%.2f) with the book — adds diversification", c)))
        }

        if let d = daysToEarnings, d >= 0, d <= 3 {
            checks.append(TradeGateCheck(level: .warn, label: "Earnings in \(d) day\(d == 1 ? "" : "s") — overnight gap risk through the stop"))
        }

        let decision: TradeGateVerdict.Decision =
            checks.contains { $0.level == .fail } ? .blocked
            : (checks.contains { $0.level == .warn } ? .caution : .clear)
        return TradeGateVerdict(decision: decision, checks: checks)
    }
}
