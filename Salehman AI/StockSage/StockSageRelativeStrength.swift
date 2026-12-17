import Foundation

// MARK: - Cross-sectional relative-strength ranking (HARDENING_BACKLOG #32)

struct RelativeStrengthRank: Sendable, Equatable, Identifiable {
    let symbol: String

    let inputReturnPct: Double
    /// 0 (weakest of the group) … 1 (strongest of the group). A group of exactly one holding
    /// has no peer to compare against, so it is NEUTRAL (0.5), not trivially "strongest."
    let percentile: Double
    var id: String { symbol }
}

enum StockSageRelativeStrength {
    nonisolated static let caveat =
        "Ranks symbols only against EACH OTHER in this book, by a single trailing return window — " +
        "not a forecast, and not validated by any backtest yet. Momentum and mean-reversion both " +
        "exist in real markets, so a high or low rank here is a tiebreaker at most, never a signal " +
        "to act on alone."

    nonisolated static func rank(_ returns: [String: Double]) -> [RelativeStrengthRank] {

        let returns = returns.filter { $0.value.isFinite }
        guard !returns.isEmpty else { return [] }
        guard returns.count > 1 else {
            let only = returns.first!
            return [RelativeStrengthRank(symbol: only.key, inputReturnPct: only.value, percentile: 0.5)]
        }
        let sorted = returns.sorted { $0.value < $1.value }
        let n = sorted.count

        var percentileBySymbol: [String: Double] = [:]
        var i = 0
        while i < n {
            var j = i
            while j + 1 < n, sorted[j + 1].value == sorted[i].value { j += 1 }
            let avgIdx = Double(i + j) / 2.0
            let pct = avgIdx / Double(n - 1)
            for k in i...j { percentileBySymbol[sorted[k].key] = pct }
            i = j + 1
        }
        return sorted.map { entry in
            RelativeStrengthRank(symbol: entry.key, inputReturnPct: entry.value,
                                 percentile: percentileBySymbol[entry.key] ?? 0.5)
        }
    }
}
