import Foundation

// MARK: - Portfolio risk analytics

struct PortfolioAnalytics: Sendable, Equatable {
    let annualizedReturn: Double
    let annualizedVolatility: Double
    let sharpe: Double?
    let sortino: Double?
    let maxDrawdown: Double
    let calmar: Double?
    let valueAtRisk95: Double
    let cVaR95: Double
    let avgCorrelation: Double
    let diversificationScore: Double
    let holdingsAnalyzed: Int
    let observations: Int
    let caveat: String
}

/// A labeled correlation matrix for the heatmap (symbols + symmetric matrix).
struct CorrelationMatrix: Sendable, Equatable {
    let symbols: [String]
    let matrix: [[Double]]

    var defined: [[Bool]] = []

    nonisolated func isDefined(_ i: Int, _ j: Int) -> Bool {
        guard i < defined.count, j < defined[i].count else { return true }
        return defined[i][j]
    }
}

enum StockSagePortfolioAnalytics {
    nonisolated static let caveat = "Backward-looking risk stats over the available history — not a forecast. Small samples and shifting correlations limit reliability."

    /// Compute the suite. `holdings` = each a (dollar weight, daily closes newest-last).
    /// Weights are normalized; histories are aligned on their common (shortest) tail.
    /// Returns nil when there isn't enough overlapping history.
    nonisolated static func compute(holdings: [(weight: Double, closes: [Double])],
                                    periodsPerYear: Double = 252) -> PortfolioAnalytics? {
        guard !holdings.isEmpty else { return nil }
        let series = holdings.map { dailyReturns($0.closes) }
        let minLen = series.map(\.count).min() ?? 0
        guard minLen >= 5 else { return nil }
        let aligned = series.map { Array($0.suffix(minLen)) }

        let rawW = holdings.map { $0.weight.isFinite ? Swift.max($0.weight, 0) : 0 }
        let wSum = rawW.reduce(0, +)
        guard wSum > 0, wSum.isFinite else { return nil }
        let w = rawW.map { $0 / wSum }

        var port = [Double](repeating: 0, count: minLen)
        for i in 0..<aligned.count {
            let wi = w[i], ri = aligned[i]
            for t in 0..<minLen { port[t] += wi * ri[t] }
        }

        let mean = port.reduce(0, +) / Double(port.count)

        let variance = port.count > 1
            ? port.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(port.count - 1) : 0
        let sd = variance.squareRoot()
        let annVol = sd * periodsPerYear.squareRoot() * 100

        let growth = port.reduce(1.0) { $0 * (1 + $1) }
        let annReturn = (growth > 0 ? pow(growth, periodsPerYear / Double(port.count)) - 1 : -1) * 100

        let sharpe: Double? = (annVol.isFinite && annVol != 0) ? annReturn / annVol : nil

        let downSq = port.reduce(0) { $0 + Swift.min($1, 0) * Swift.min($1, 0) }
        let downVar = port.isEmpty ? 0 : downSq / Double(port.count)
        let downDev = downVar.squareRoot() * periodsPerYear.squareRoot() * 100
        let sortino: Double? = (downDev.isFinite && downDev != 0) ? annReturn / downDev : nil

        let maxDD = maxDrawdown(port) * 100

        let calmar: Double? = maxDD != 0 ? annReturn / maxDD : nil

        let var95 = Swift.max(0, -percentile(port, 0.05) * 100)

        let cVar95: Double = {
            let cutoff = percentile(port, 0.05)
            let tail = port.filter { $0 < cutoff }
            guard !tail.isEmpty else { return var95 }
            return Swift.max(0, -tail.reduce(0, +) / Double(tail.count) * 100)
        }()

        let avgCorr = averageCorrelation(aligned)
        let base = (1 - avgCorr) / 2
        let countFactor = Swift.min(Double(holdings.count), 8) / 8

        let divScore = Swift.max(0, Swift.min(100, (0.7 * base + 0.3 * countFactor) * 100))

        return PortfolioAnalytics(
            annualizedReturn: annReturn, annualizedVolatility: annVol,
            sharpe: sharpe, sortino: sortino, maxDrawdown: maxDD, calmar: calmar,
            valueAtRisk95: var95, cVaR95: cVar95, avgCorrelation: avgCorr,
            diversificationScore: divScore, holdingsAnalyzed: holdings.count,
            observations: minLen, caveat: caveat)
    }

    // MARK: - Pure helpers

    nonisolated static func dailyReturns(_ closes: [Double]) -> [Double] {
        guard closes.count >= 2 else { return [] }
        var out: [Double] = []
        out.reserveCapacity(closes.count - 1)
        for i in 1..<closes.count where closes[i - 1] > 0 {
            out.append((closes[i] - closes[i - 1]) / closes[i - 1])
        }
        return out
    }

    /// Max peak-to-trough drawdown of the equity curve built from a return series. 0…1.
    nonisolated static func maxDrawdown(_ returns: [Double]) -> Double {
        var equity = 1.0, peak = 1.0, maxDD = 0.0
        for r in returns {
            equity *= (1 + r)
            peak = Swift.max(peak, equity)
            if peak > 0 { maxDD = Swift.max(maxDD, (peak - equity) / peak) }
        }
        return maxDD
    }

    /// Nearest-rank percentile (p in 0…1).
    nonisolated static func percentile(_ values: [Double], _ p: Double) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let idx = Swift.max(0, Swift.min(sorted.count - 1, Int((Double(sorted.count - 1) * p).rounded())))
        return sorted[idx]
    }

    nonisolated static func correlation(_ a: [Double], _ b: [Double]) -> Double? {
        let n = Swift.min(a.count, b.count)
        guard n >= 2 else { return nil }
        let aa = Array(a.suffix(n)), bb = Array(b.suffix(n))
        let ma = aa.reduce(0, +) / Double(n), mb = bb.reduce(0, +) / Double(n)
        var cov = 0.0, va = 0.0, vb = 0.0
        for i in 0..<n {
            let da = aa[i] - ma, db = bb[i] - mb
            cov += da * db; va += da * da; vb += db * db
        }
        let denom = (va * vb).squareRoot()
        guard denom > 0 else { return nil }
        return Swift.max(-1, Swift.min(1, cov / denom))
    }

    nonisolated static func datedReturns(dates: [Date], closes: [Double]) -> [(date: Date, ret: Double)] {
        guard dates.count == closes.count, closes.count >= 2 else { return [] }
        var out: [(date: Date, ret: Double)] = []
        out.reserveCapacity(closes.count - 1)
        for t in 1..<closes.count where closes[t - 1] > 0 {
            out.append((date: dates[t], ret: closes[t] / closes[t - 1] - 1))
        }
        return out
    }

    nonisolated static func alignByDate(_ series: [[(date: Date, ret: Double)]]) -> [[Double]] {
        guard !series.isEmpty, series.allSatisfy({ !$0.isEmpty }) else { return series.map { _ in [] } }
        func dayKey(_ d: Date) -> Int { Int((d.timeIntervalSince1970 / 86_400).rounded(.down)) }
        var common = Set(series[0].map { dayKey($0.date) })
        for s in series.dropFirst() { common.formIntersection(s.map { dayKey($0.date) }) }
        guard !common.isEmpty else { return series.map { _ in [] } }
        let ordered = common.sorted()
        return series.map { s in
            let m = Dictionary(s.map { (dayKey($0.date), $0.ret) }, uniquingKeysWith: { a, _ in a })
            return ordered.map { m[$0] ?? 0 }
        }
    }

    /// The value-weighted daily portfolio return series (aligned on the shortest
    /// tail). Exposed so callers can correlate it with a benchmark (e.g. beta).
    nonisolated static func portfolioReturns(holdings: [(weight: Double, closes: [Double])]) -> [Double] {
        let series = holdings.map { dailyReturns($0.closes) }
        let minLen = series.map(\.count).min() ?? 0
        guard minLen >= 1 else { return [] }
        let aligned = series.map { Array($0.suffix(minLen)) }
        let rawW = holdings.map { Swift.max($0.weight, 0) }
        let wSum = rawW.reduce(0, +)
        guard wSum > 0 else { return [] }
        let w = rawW.map { $0 / wSum }
        var port = [Double](repeating: 0, count: minLen)
        for i in 0..<aligned.count {
            let wi = w[i], ri = aligned[i]
            for t in 0..<minLen { port[t] += wi * ri[t] }
        }
        return port
    }

    nonisolated static func beta(portfolio: [Double], market: [Double]) -> Double? {
        let n = Swift.min(portfolio.count, market.count)
        guard n >= 5 else { return nil }
        let p = Array(portfolio.suffix(n)), m = Array(market.suffix(n))
        let pm = p.reduce(0, +) / Double(n), mm = m.reduce(0, +) / Double(n)
        var cov = 0.0, varM = 0.0
        for i in 0..<n {
            cov += (p[i] - pm) * (m[i] - mm)
            varM += (m[i] - mm) * (m[i] - mm)
        }
        guard varM > 0 else { return nil }
        return cov / varM
    }

    nonisolated static func correlationMatrix(_ series: [[Double]]) -> [[Double]] {
        let n = series.count
        var m = Array(repeating: Array(repeating: 1.0, count: n), count: n)
        guard n >= 2 else { return m }
        for i in 0..<n {
            for j in (i + 1)..<n {
                let c = correlation(series[i], series[j]) ?? 0
                m[i][j] = c
                m[j][i] = c
            }
        }
        return m
    }

    nonisolated static func correlationDefinedMask(_ series: [[Double]]) -> [[Bool]] {
        let n = series.count
        var mask = Array(repeating: Array(repeating: true, count: n), count: n)
        guard n >= 2 else { return mask }
        for i in 0..<n {
            for j in (i + 1)..<n {
                let defined = correlation(series[i], series[j]) != nil
                mask[i][j] = defined
                mask[j][i] = defined
            }
        }
        return mask
    }

    nonisolated static func averageCorrelation(_ series: [[Double]]) -> Double {
        guard series.count >= 2 else { return 1 }
        var sum = 0.0, pairs = 0
        for i in 0..<series.count {
            for j in (i + 1)..<series.count {
                if let c = correlation(series[i], series[j]) {
                    sum += c
                    pairs += 1
                }
            }
        }
        return pairs > 0 ? sum / Double(pairs) : 1
    }
}
