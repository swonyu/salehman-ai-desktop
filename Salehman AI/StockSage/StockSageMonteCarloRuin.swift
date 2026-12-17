import Foundation

nonisolated struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state = state &+ 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

/// Forward-looking tail risk: bootstrap the journal's realized-R outcomes into many simulated
/// futures at the configured risk-per-trade, and report the DISTRIBUTION of drawdown and ruin —
/// the thing one historical path (the streak / underwater curve) cannot show. Estimates drawn
/// from YOUR own sample, never fabricated, and only when the sample is large enough to mean anything.
struct MonteCarloRuin: Sendable, Equatable {
    let pRuin: Double
    let p20DrawdownProb: Double
    let medianMaxDD: Double
    let p95MaxDD: Double
    let sims: Int
    let sampleSize: Int
}

enum StockSageMonteCarloRuin {

    nonisolated static func simulate(_ trades: [TradeRecord], riskFraction: Double,
                                     horizon: Int = 100, sims: Int = 10_000,
                                     seed: UInt64 = 0x5A1E_B0A7, ruinLevel: Double = 0.5,
                                     minTrades: Int = 20) -> MonteCarloRuin? {
        let rs = trades.filter { !$0.isOpen }.compactMap { $0.realizedR }

        guard rs.count >= Swift.max(1, minTrades), riskFraction > 0, horizon > 0, sims > 0 else { return nil }
        let f = riskFraction
        let n = rs.count
        var rng = SplitMix64(seed: seed)
        var ruinCount = 0, dd20Count = 0
        var maxDDs: [Double] = []; maxDDs.reserveCapacity(sims)
        for _ in 0..<sims {
            var equity = 1.0, peak = 1.0, maxDD = 0.0, ruined = false
            for _ in 0..<horizon {
                let r = rs[Int(rng.next() % UInt64(n))]
                equity *= (1 + f * r)
                if equity < 0 || !equity.isFinite { equity = 0 }
                if equity > peak { peak = equity }
                let dd = peak > 0 ? (peak - equity) / peak : 0
                if dd > maxDD { maxDD = dd }
                if equity <= ruinLevel { ruined = true }
            }
            if ruined { ruinCount += 1 }
            if maxDD > 0.20 { dd20Count += 1 }
            maxDDs.append(maxDD)
        }
        maxDDs.sort()
        func pct(_ p: Double) -> Double {
            let idx = Int((Double(maxDDs.count - 1) * p).rounded())
            return maxDDs[Swift.max(0, Swift.min(maxDDs.count - 1, idx))]
        }
        return MonteCarloRuin(pRuin: Double(ruinCount) / Double(sims),
                              p20DrawdownProb: Double(dd20Count) / Double(sims),
                              medianMaxDD: pct(0.5), p95MaxDD: pct(0.95),
                              sims: sims, sampleSize: n)
    }

    nonisolated static let caveat =
        "Bootstraps YOUR closed-trade R outcomes assuming future trades resemble past ones and are independent — it ignores losing streaks that cluster and regime shifts, so it UNDER-states clustered-loss tails. A distribution of maybes, not a forecast."
}
