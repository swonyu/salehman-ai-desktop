import Foundation

// MARK: - Correlation clusters

struct CorrelationCluster: Sendable, Equatable {
    let symbols: [String]
    let minPairwise: Double

    nonisolated var note: String {
        "\(symbols.joined(separator: ", ")) move as one — \(symbols.count) names but ~1 bet (every pair ≥\(Int(minPairwise * 100))% correlated). Diversification here is an illusion; a drawdown hits them together."
    }
}

enum StockSageCorrelationCluster {
    nonisolated static let threshold = 0.70

    /// Largest set of names all MUTUALLY ≥ threshold correlated. Greedy: from each
    /// seed, repeatedly add the candidate with the highest MINIMUM correlation to
    /// every current member (so the clique property is preserved). nil if no group
    /// of ≥3 qualifies.
    nonisolated static func largest(_ m: CorrelationMatrix, threshold: Double = threshold) -> CorrelationCluster? {
        let n = m.symbols.count
        guard n >= 3, m.matrix.count == n, m.matrix.allSatisfy({ $0.count == n }) else { return nil }

        var best: [Int] = []
        for seed in 0..<n {
            var members = [seed]
            while true {
                var pick = -1
                var pickMin = threshold
                for c in 0..<n where !members.contains(c) {
                    let minToMembers = members.map { m.matrix[$0][c] }.min() ?? -1
                    if minToMembers >= threshold, pick == -1 || minToMembers > pickMin {
                        pick = c
                        pickMin = minToMembers
                    }
                }
                if pick == -1 { break }
                members.append(pick)
            }
            if members.count > best.count { best = members }
        }
        guard best.count >= 3 else { return nil }

        var minPair = 1.0
        for a in 0..<best.count {
            for b in (a + 1)..<best.count { minPair = Swift.min(minPair, m.matrix[best[a]][best[b]]) }
        }
        return CorrelationCluster(symbols: best.map { m.symbols[$0] }.sorted(), minPairwise: minPair)
    }

    nonisolated static func correlationAdjustedWeights(symbols: [String], weights: [Double],
                                                       returns: [[Double]],
                                                       threshold: Double = threshold) -> [Double] {
        guard symbols.count == weights.count, symbols.count == returns.count, symbols.count >= 3 else { return weights }

        guard Set(symbols).count == symbols.count else { return weights }

        let minLen = returns.map(\.count).min() ?? 0
        guard minLen >= 2 else { return weights }
        let aligned = returns.map { Array($0.suffix(minLen)) }
        let m = CorrelationMatrix(symbols: symbols, matrix: StockSagePortfolioAnalytics.correlationMatrix(aligned))
        guard let cluster = largest(m, threshold: threshold), cluster.symbols.count > 1 else { return weights }
        let inCluster = Set(cluster.symbols)
        let k = Double(cluster.symbols.count)
        return zip(symbols, weights).map { inCluster.contains($0.0) ? $0.1 / k : $0.1 }
    }

    nonisolated static func effectiveBets(symbols: [String], returns: [[Double]], minBars: Int = 20) -> EffectiveBets? {
        guard symbols.count == returns.count, symbols.count >= 2 else { return nil }
        guard Set(symbols).count == symbols.count else { return nil }
        let n = symbols.count
        let minLen = returns.map(\.count).min() ?? 0
        guard minLen >= minBars else { return nil }
        let aligned = returns.map { Array($0.suffix(minLen)) }

        var sum = 0.0, pairs = 0
        for i in 0..<n {
            for j in (i + 1)..<n {
                if let c = StockSagePortfolioAnalytics.correlation(aligned[i], aligned[j]) {
                    sum += c
                    pairs += 1
                }
            }
        }
        guard pairs > 0 else { return nil }
        let meanPairwise = sum / Double(pairs)
        let denom = 1 + Double(n - 1) * meanPairwise
        guard denom > 0 else { return nil }
        let nEff = Swift.min(Swift.max(Double(n) / denom, 1), Double(n))
        return EffectiveBets(nEff: nEff, meanPairwise: meanPairwise, n: n, windowBars: minLen)
    }
}

struct EffectiveBets: Sendable, Equatable {
    let nEff: Double
    let meanPairwise: Double
    let n: Int
    let windowBars: Int
}
