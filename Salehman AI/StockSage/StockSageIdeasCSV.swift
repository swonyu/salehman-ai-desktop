import Foundation

// MARK: - Ideas board CSV export

enum StockSageIdeasCSV {
    nonisolated static let header =
        "rank,symbol,market,price,action,conviction,stop,target,weightPct,regime,rationale,heldShares,closedTrades,priceAsOf"

    nonisolated static func csv(
        _ ideas: [StockSageIdea],
        heldShares: [String: Double] = [:],
        closedTrades: [String: Int] = [:]
    ) -> String {
        var rows = [header]
        for (i, idea) in ideas.enumerated() {
            let a = idea.advice
            let sym = idea.symbol.uppercased()
            var f: [String] = []
            f.append(String(i + 1))
            f.append(idea.symbol)
            f.append(idea.market)
            f.append(String(idea.price))
            f.append(a.action.rawValue)

            f.append(String(format: "%.2f", a.conviction))
            f.append(a.stopPrice.map { String($0) } ?? "")
            f.append(a.targetPrice.map { String($0) } ?? "")
            f.append(String(format: "%.1f", a.suggestedWeight * 100))
            f.append(a.regime.rawValue)
            f.append(a.rationale.joined(separator: "; "))
            f.append(heldShares[sym].map { String($0) } ?? "")
            f.append(closedTrades[sym].map { String($0) } ?? "")

            f.append(idea.priceAsOf.map { $0.formatted(.iso8601.year().month().day()) } ?? "")
            rows.append(f.map(escape).joined(separator: ","))
        }
        return rows.joined(separator: "\n")
    }

    nonisolated static func escape(_ field: String) -> String {
        guard field.contains(",") || field.contains("\"") || field.contains("\n") || field.contains("\r")
        else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
