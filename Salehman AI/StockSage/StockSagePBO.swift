import Foundation

enum StockSagePBO {

    nonisolated static func combinations(_ n: Int, _ k: Int) -> [[Int]] {
        guard k >= 0, k <= n else { return [] }
        var result: [[Int]] = []
        var combo: [Int] = []
        func recurse(_ start: Int) {
            if combo.count == k {
                result.append(combo)
                return
            }
            var i = start
            while i < n {
                combo.append(i)
                recurse(i + 1)
                combo.removeLast()
                i += 1
            }
        }
        recurse(0)
        return result
    }

    nonisolated static func sharpe(_ xs: [Double]) -> Double {
        let n = xs.count
        guard n > 0 else { return 0 }
        let mean = xs.reduce(0, +) / Double(n)
        guard n > 1 else { return 0 }
        let variance = xs.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(n - 1)
        let sd = variance.squareRoot()
        return sd > 0 ? mean / sd : 0
    }

    nonisolated struct Result: Sendable, Equatable {
        let pbo: Double
        let medianLogit: Double
        let splits: Int
        let configs: Int
        let blocks: Int
        let blockLength: Int
    }

    /// `returns`: N candidate-configuration rows, each T aligned observations (e.g. the
    /// cap-ablation arms' weekly net returns). `blocks`: S, the number of contiguous blocks
    /// each row is split into (even; a few observations per block). nil = no selection was
    /// possible to measure (N<2, S<2 or odd, ragged rows, or too few observations per block).
    nonisolated static func cscv(returns: [[Double]], blocks S: Int = 10) -> Result? {
        let N = returns.count
        guard N >= 2 else { return nil }
        guard S >= 2, S % 2 == 0 else { return nil }
        guard let T = returns.first?.count, returns.allSatisfy({ $0.count == T }) else { return nil }
        let blockLen = T / S
        guard blockLen >= 2 else { return nil }

        let half = S / 2
        var logits: [Double] = []
        var weights: [Double] = []
        logits.reserveCapacity(combinations(S, half).count)

        for J in combinations(S, half) {
            let Jset = Set(J)
            let Jbar = (0..<S).filter { !Jset.contains($0) }

            var isSh = [Double](repeating: 0, count: N)
            var oosSh = [Double](repeating: 0, count: N)
            for c in 0..<N {
                var isSeries: [Double] = []
                isSeries.reserveCapacity(J.count * blockLen)
                for b in J { isSeries.append(contentsOf: returns[c][(b * blockLen)..<((b + 1) * blockLen)]) }
                var oosSeries: [Double] = []
                oosSeries.reserveCapacity(Jbar.count * blockLen)
                for b in Jbar { oosSeries.append(contentsOf: returns[c][(b * blockLen)..<((b + 1) * blockLen)]) }
                isSh[c] = sharpe(isSeries)
                oosSh[c] = sharpe(oosSeries)
            }

            var nstar = 0
            for c in 1..<N where isSh[c] > isSh[nstar] { nstar = c }

            let v = oosSh[nstar]
            let below = oosSh.filter { $0 < v }.count
            let tied = oosSh.filter { $0 == v }.count
            let rank = Double(below) + (Double(tied) + 1) / 2
            let omega = rank / Double(N + 1)
            logits.append(Foundation.log(omega / (1 - omega)))

            let mid = Double(N + 1) / 2
            weights.append(rank < mid ? 1.0 : (rank == mid ? 0.5 : 0.0))
        }

        let splits = weights.count
        let pbo = weights.reduce(0, +) / Double(splits)
        let sorted = logits.sorted()
        let mid = sorted.count / 2
        let medianLogit = sorted.count % 2 == 1 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2

        return Result(pbo: pbo, medianLogit: medianLogit, splits: splits, configs: N, blocks: S, blockLength: blockLen)
    }

    nonisolated static let caveat =
        "CSCV only sees the N configs you hand it — hidden or unreported trials it never saw make PBO an UNDERestimate. Contiguous-block recombination assumes rough stationarity across blocks; a regime shift mid-sample leaks information from IS into OOS. PBO measures whether the SELECTED winner's rank is real, not whether any config has true edge — N uniformly bad configs can still score PBO near 0. There is no canonical pass/fail bar the way DSR has 0.95, so this Result has no `passes` field; complements DSR and net-of-cost, replaces neither."
}
