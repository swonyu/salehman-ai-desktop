import Foundation

// MARK: - Underwater / drawdown curve

struct UnderwaterCurve: Sendable, Equatable {
    /// % below the running peak at each point (0 at a new high, negative in a drawdown).
    let series: [Double]
    /// Worst depth as a positive magnitude (%).
    let maxDrawdown: Double
    /// Longest run of consecutive underwater points (bars below the prior peak).
    let longestUnderwaterBars: Int

    var isEmpty: Bool { series.isEmpty }
}

enum StockSageDrawdown {

    nonisolated static func underwater(_ values: [Double]) -> UnderwaterCurve {
        guard let first = values.first else {
            return UnderwaterCurve(series: [], maxDrawdown: 0, longestUnderwaterBars: 0)
        }
        var peak = first
        var series: [Double] = []
        series.reserveCapacity(values.count)
        var maxDD = 0.0
        var longest = 0, current = 0
        for v in values {
            if v > peak { peak = v }
            let dd = peak > 0 ? (v / peak - 1) * 100 : 0
            series.append(dd)
            maxDD = Swift.max(maxDD, -dd)
            if dd < 0 {
                current += 1
                longest = Swift.max(longest, current)
            } else {
                current = 0
            }
        }
        return UnderwaterCurve(series: series, maxDrawdown: maxDD, longestUnderwaterBars: longest)
    }
}
