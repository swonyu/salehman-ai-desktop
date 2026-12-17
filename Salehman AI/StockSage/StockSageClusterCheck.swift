import Foundation

// MARK: - Correlation-cluster add pre-check

struct ClusterMatch: Sendable, Equatable, Identifiable {
    let symbol: String
    let correlation: Double
    var id: String { symbol }
}

struct ClusterCheck: Sendable, Equatable {
    let candidate: String
    let nearest: ClusterMatch?
    let highlyCorrelated: [ClusterMatch]
    let threshold: Double

    nonisolated var isConcentrating: Bool { !highlyCorrelated.isEmpty }

    nonisolated var note: String {
        guard let top = highlyCorrelated.first ?? nearest else { return "" }
        let c = String(format: "%.2f", top.correlation)
        if isConcentrating {
            return "Adding \(candidate) ≈ doubling down on \(top.symbol) (corr \(c)) — concentration in disguise; correlated names fall together. Correlation is backward-looking and rises in crashes."
        }
        return "\(candidate)'s closest holding is \(top.symbol) (corr \(c)) — adds diversification. Correlation is backward-looking and regime-dependent."
    }
}

enum StockSageClusterCheck {
    /// Correlate `candidateReturns` against each holding's return series; flag any ≥ `threshold`.
    /// nil when there's nothing to compare (no candidate data, or no holdings). The same symbol
    /// already held is skipped (you can't cluster with yourself).
    nonisolated static func check(candidate: String, candidateReturns: [Double],
                                  holdings: [(symbol: String, returns: [Double])],
                                  threshold: Double = 0.8) -> ClusterCheck? {
        guard candidateReturns.count >= 2 else { return nil }
        let others = holdings.filter { $0.symbol.uppercased() != candidate.uppercased() && $0.returns.count >= 2 }
        guard !others.isEmpty else { return nil }

        let matches = others.compactMap { h -> ClusterMatch? in
            StockSagePortfolioAnalytics.correlation(candidateReturns, h.returns).map {
                ClusterMatch(symbol: h.symbol, correlation: $0)
            }
        }
        let nearest = matches.max { $0.correlation < $1.correlation }
        let hot = matches.filter { $0.correlation >= threshold }.sorted { $0.correlation > $1.correlation }
        return ClusterCheck(candidate: candidate, nearest: nearest, highlyCorrelated: hot, threshold: threshold)
    }

    nonisolated static func checkDated(candidate: String,
                                       candidateReturns: [(date: Date, ret: Double)],
                                       holdings: [(symbol: String, returns: [(date: Date, ret: Double)])],
                                       threshold: Double = 0.8,
                                       minOverlap: Int = 5) -> (check: ClusterCheck, skipped: Int)? {
        guard candidateReturns.count >= Swift.max(2, minOverlap) else { return nil }
        let others = holdings.filter { $0.symbol.uppercased() != candidate.uppercased() }
        guard !others.isEmpty else { return nil }

        var skipped = 0
        var matches: [ClusterMatch] = []
        for h in others {
            let aligned = StockSagePortfolioAnalytics.alignByDate([candidateReturns, h.returns])
            guard aligned.count == 2, aligned[0].count >= minOverlap,
                  let corr = StockSagePortfolioAnalytics.correlation(aligned[0], aligned[1]) else {
                skipped += 1
                continue
            }
            matches.append(ClusterMatch(symbol: h.symbol, correlation: corr))
        }
        guard !matches.isEmpty else { return nil }
        let nearest = matches.max { $0.correlation < $1.correlation }
        let hot = matches.filter { $0.correlation >= threshold }.sorted { $0.correlation > $1.correlation }
        return (check: ClusterCheck(candidate: candidate, nearest: nearest,
                                    highlyCorrelated: hot, threshold: threshold),
                skipped: skipped)
    }
}
