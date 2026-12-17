import Foundation

// MARK: - ATR trailing-stop suggestion

struct TrailingStop: Sendable, Equatable {
    let level: Double
    let atr: Double
    let multiple: Double
    let distancePct: Double
}

enum StockSageTrailingStop {

    nonisolated static func suggest(highs: [Double], lows: [Double], closes: [Double],
                                    multiple: Double = 3, period: Int = 14) -> TrailingStop? {
        guard multiple > 0, let last = closes.last, last > 0,
              let anchorHigh = highs.suffix(period).max(),
              let atr = StockSageIndicators.atr(highs: highs, lows: lows, closes: closes, period: period),
              atr > 0 else { return nil }
        let level = anchorHigh - multiple * atr
        guard level > 0, level < last else { return nil }
        return TrailingStop(level: level, atr: atr, multiple: multiple,
                            distancePct: (last - level) / last * 100)
    }

    nonisolated static func recompute(highs: [Double], lows: [Double], closes: [Double],
                                      entryIndex: Int, multiple: Double = 3, period: Int = 14) -> TrailingStop? {
        let n = closes.count
        guard highs.count == n, lows.count == n, multiple > 0,
              entryIndex >= 0, entryIndex < n - 1,
              let last = closes.last, last > 0 else { return nil }
        var anchorHigh = highs[entryIndex]
        var ratchet = -Double.greatestFiniteMagnitude
        var lastATR = 0.0
        for b in (entryIndex + 1)..<n {
            anchorHigh = Swift.max(anchorHigh, highs[b])

            guard let atr = StockSageIndicators.atr(highs: Array(highs[0...b]), lows: Array(lows[0...b]),
                                                    closes: Array(closes[0...b]), period: period),
                  atr > 0 else { continue }
            ratchet = Swift.max(ratchet, anchorHigh - multiple * atr)
            lastATR = atr
        }
        guard lastATR > 0, ratchet > 0, ratchet < last else { return nil }
        return TrailingStop(level: ratchet, atr: lastATR, multiple: multiple,
                            distancePct: (last - ratchet) / last * 100)
    }
}
