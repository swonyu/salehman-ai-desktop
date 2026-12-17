import Foundation

// MARK: - Earnings-date proximity warning

struct EarningsProximity: Sendable, Equatable {
    enum Severity: String, Sendable {
        case imminent = "Imminent"
        case soon     = "Soon"
        case clear    = "Clear"
    }
    let daysUntil: Int
    let severity: Severity

    nonisolated var isWarning: Bool { severity == .imminent || severity == .soon }

    nonisolated var note: String {
        switch severity {
        case .imminent:
            return "Earnings in ~\(daysUntil) day\(daysUntil == 1 ? "" : "s") — expect an overnight gap; a protective stop may NOT hold through it. Size for that or wait until after."
        case .soon:
            return "Earnings in ~\(daysUntil) days — event risk is approaching; decide now whether you'll hold through the report."
        case .clear:
            return "Next earnings ~\(daysUntil) days out — no immediate event risk."
        }
    }
}

enum StockSageEarnings {
    nonisolated static func severity(daysUntil: Int) -> EarningsProximity.Severity {
        if daysUntil <= 3 { return .imminent }
        if daysUntil <= 10 { return .soon }
        return .clear
    }

    nonisolated static func proximity(now: Date, earnings: Date) -> EarningsProximity {
        let days = Int((earnings.timeIntervalSince(now) / 86_400).rounded())
        let d = Swift.max(0, days)
        return EarningsProximity(daysUntil: d, severity: severity(daysUntil: d))
    }

    private static let ua = StockSageQuoteService.ua

    static func fetchNextEarnings(for symbol: String) async -> Date? {
        guard ToolPolicy.isExternalAllowed else { return nil }
        guard StockSageAllocation.assetClass(symbol) == "Equity" else { return nil }
        guard let encoded = symbol.addingPercentEncoding(withAllowedCharacters: .urlHostAllowed),
              let url = URL(string: "https://query1.finance.yahoo.com/v10/finance/quoteSummary/\(encoded)?modules=calendarEvents")
        else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await PublicAccess.disabled.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return parseEarningsDate(data)
    }

    /// Parse the soonest earnings epoch from a quoteSummary `calendarEvents` body.
    nonisolated static func parseEarningsDate(_ data: Data) -> Date? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let qs = root["quoteSummary"] as? [String: Any],
              let results = qs["result"] as? [[String: Any]],
              let first = results.first,
              let cal = first["calendarEvents"] as? [String: Any],
              let earnings = cal["earnings"] as? [String: Any],
              let dates = earnings["earningsDate"] as? [[String: Any]] else { return nil }

        let epochs = dates.compactMap { $0["raw"] as? Double }.filter { $0 > 0 }
        guard let soonest = epochs.min() else { return nil }
        return Date(timeIntervalSince1970: soonest)
    }
}
