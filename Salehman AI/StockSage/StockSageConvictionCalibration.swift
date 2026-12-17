import Foundation

// MARK: - Conviction → win-probability calibration

struct StockSageConvictionCalibration: Sendable, Equatable, Codable {
    /// One ascending conviction band and its calibrated win probability.
    struct Bin: Sendable, Equatable, Codable {
        let upper: Double
        let winProb: Double
        let n: Int
    }

    enum Method: String, Sendable, Equatable, Codable {
        case isotonicWilson, beta, platt, identity
    }
    let bins: [Bin]
    let sampleSize: Int
    let method: Method

    // MARK: - Persisted snapshot (calibration runtime activation)

    struct Snapshot: Codable, Sendable, Equatable {
        let calibration: StockSageConvictionCalibration
        let source: String

        let fittedAt: Date
        let oosBrier: Double?
        var sampleCount: Int { calibration.sampleSize }
        var methodLabel: String { calibration.method.rawValue }

        static func load(defaults: UserDefaults = .standard, key: String = "stocksage.calibration.v1") -> Snapshot? {
            guard let data = defaults.data(forKey: key),
                  let decoded = try? PropertyListDecoder().decode(Snapshot.self, from: data) else { return nil }
            return decoded
        }

        func save(defaults: UserDefaults = .standard, key: String = "stocksage.calibration.v1") {
            guard let data = try? PropertyListEncoder().encode(self) else { return }
            defaults.set(data, forKey: key)
        }
    }

    /// Calibrated win probability for a conviction in [0,1]: the band it falls into. Uses the SAME
    /// half-open index math as `fit()`'s bucketing, so a conviction on an exact internal edge is
    /// looked up in the band it was trained into (not the one below).
    nonisolated func winProb(_ conviction: Double) -> Double {
        guard !bins.isEmpty else { return 0.5 }
        let c = Swift.max(0, Swift.min(1, conviction))
        let idx = Swift.min(bins.count - 1, Int(c * Double(bins.count)))
        return bins[idx].winProb
    }

    nonisolated static let isotonicMinSamples = 1000

    nonisolated(unsafe) static var candidateSelectorEnabled = true

    nonisolated static func fit(_ outcomes: [(conviction: Double, won: Bool)],
                                binCount: Int = 5, minSamples: Int = 30, minPerBin: Int = 20,
                                z: Double = 1.0, prior: Double = 0.5) -> StockSageConvictionCalibration? {
        guard binCount > 0, outcomes.count >= minSamples else { return nil }

        if candidateSelectorEnabled {
            return selectCalibration(outcomes, binCount: binCount, minPerBin: minPerBin, z: z, prior: prior)
        }

        if outcomes.count < isotonicMinSamples {
            return fitPlatt(outcomes, binCount: binCount, minPerBin: minPerBin, prior: prior)
        }
        return fitIsotonic(outcomes, binCount: binCount, minPerBin: minPerBin, z: z, prior: prior)
    }

    /// The existing Wilson-lower-bound + isotonic fit, unchanged. Reached only for ≥isotonicMinSamples
    /// outcomes, so for every history that took this path before, it is byte-for-byte identical.
    private nonisolated static func fitIsotonic(_ outcomes: [(conviction: Double, won: Bool)],
                                                binCount: Int, minPerBin: Int,
                                                z: Double, prior: Double) -> StockSageConvictionCalibration? {

        let nBins = Swift.max(2, Swift.min(binCount, Swift.max(1, outcomes.count / Swift.max(1, minPerBin))))

        var wins = [Int](repeating: 0, count: nBins)
        var total = [Int](repeating: 0, count: nBins)
        for o in outcomes {
            let c = Swift.max(0, Swift.min(1, o.conviction))
            let idx = Swift.min(nBins - 1, Int(c * Double(nBins)))
            total[idx] += 1
            if o.won { wins[idx] += 1 }
        }

        var values = [Double](repeating: prior, count: nBins)
        var weights = [Double](repeating: 0.5, count: nBins)
        for k in 0..<nBins where total[k] > 0 {
            values[k] = wilsonLowerBound(wins: wins[k], n: total[k], z: z)
            weights[k] = Double(total[k])
        }

        let smoothed = poolAdjacentViolators(values, weights: weights)

        let width = 1.0 / Double(nBins)
        let bins = (0..<nBins).map { k in
            Bin(upper: Double(k + 1) * width, winProb: smoothed[k], n: total[k])
        }
        return StockSageConvictionCalibration(bins: bins, sampleSize: outcomes.count, method: .isotonicWilson)
    }

    private nonisolated static func fitPlatt(_ outcomes: [(conviction: Double, won: Bool)],
                                             binCount: Int, minPerBin: Int,
                                             prior: Double) -> StockSageConvictionCalibration? {
        let n = outcomes.count
        let nPos = outcomes.lazy.filter { $0.won }.count
        let nNeg = n - nPos

        let nBins = Swift.max(2, Swift.min(binCount, Swift.max(1, n / Swift.max(1, minPerBin))))
        let width = 1.0 / Double(nBins)

        var total = [Int](repeating: 0, count: nBins)
        for o in outcomes {
            let c = Swift.max(0, Swift.min(1, o.conviction))
            total[Swift.min(nBins - 1, Int(c * Double(nBins)))] += 1
        }

        guard nPos > 0, nNeg > 0 else {
            let bins = (0..<nBins).map { k in
                Bin(upper: Double(k + 1) * width, winProb: Swift.max(0, Swift.min(1, prior)), n: total[k])
            }
            return StockSageConvictionCalibration(bins: bins, sampleSize: n, method: .platt)
        }

        let tPos = (Double(nPos) + 1.0) / (Double(nPos) + 2.0)
        let tNeg = 1.0 / (Double(nNeg) + 2.0)

        var A = 0.0
        var B = Foundation.log((Double(nNeg) + 1.0) / (Double(nPos) + 1.0))

        let smoothed = outcomes.map { o -> (s: Double, t: Double) in
            (s: Swift.max(0, Swift.min(1, o.conviction)), t: o.won ? tPos : tNeg)
        }
        for _ in 0..<25 {
            var g0 = 0.0, g1 = 0.0, h00 = 0.0, h01 = 0.0, h11 = 0.0
            for st in smoothed {
                let fz = A * st.s + B
                let p = 1.0 / (1.0 + Foundation.exp(fz))
                let dz = st.t - p
                let w = p * (1.0 - p)
                g0 += dz * st.s;  g1 += dz
                h00 += w * st.s * st.s;  h01 += w * st.s;  h11 += w
            }
            let det = h00 * h11 - h01 * h01
            guard abs(det) > 1e-12 else { break }
            let dA = (h11 * g0 - h01 * g1) / det
            let dB = (h00 * g1 - h01 * g0) / det
            A -= dA;  B -= dB
            if abs(dA) + abs(dB) < 1e-12 { break }
        }

        if A > 0 {
            A = 0
            B = Foundation.log((Double(nNeg) + 1.0) / (Double(nPos) + 1.0))
        }

        let bins = (0..<nBins).map { k -> Bin in
            let mid = (Double(k) + 0.5) * width
            let p = 1.0 / (1.0 + Foundation.exp(A * mid + B))
            return Bin(upper: Double(k + 1) * width,
                       winProb: Swift.max(0, Swift.min(1, p)), n: total[k])
        }
        return StockSageConvictionCalibration(bins: bins, sampleSize: n, method: .platt)
    }

    /// Wilson score interval LOWER bound for a binomial proportion — well-behaved for small n
    /// (unlike the naive p̂ ± z·SE), and never below 0. Conservative by design.
    nonisolated static func wilsonLowerBound(wins: Int, n: Int, z: Double = 1.0) -> Double {
        guard n > 0 else { return 0 }
        let nD = Double(n), p = Double(wins) / nD, z2 = z * z
        let denom = 1 + z2 / nD
        let center = p + z2 / (2 * nD)
        let margin = z * ((p * (1 - p) + z2 / (4 * nD)) / nD).squareRoot()
        return Swift.max(0, (center - margin) / denom)
    }

    nonisolated static func poolAdjacentViolators(_ y: [Double], weights w: [Double]) -> [Double] {
        guard y.count == w.count, !y.isEmpty else { return y }
        struct Block { var value: Double; var weight: Double; var count: Int }
        var blocks: [Block] = []
        for k in 0..<y.count {
            var b = Block(value: y[k], weight: Swift.max(w[k], 1e-9), count: 1)
            while let last = blocks.last, last.value > b.value {
                blocks.removeLast()
                let wgt = last.weight + b.weight
                b = Block(value: (last.value * last.weight + b.value * b.weight) / wgt,
                          weight: wgt, count: last.count + b.count)
            }
            blocks.append(b)
        }
        var out: [Double] = []
        out.reserveCapacity(y.count)
        for b in blocks { out.append(contentsOf: repeatElement(b.value, count: b.count)) }
        return out
    }

    // MARK: - iter7: Beta-3param calibration (Kull, Silva Filho & Flach, AISTATS 2017)

    /// Fitted Beta-3param calibration parameters. Map: p = σ(c + a·ln(s) − b·ln(1−s)).
    /// Monotone iff a ≥ 0 ∧ b ≥ 0 (enforced by fitBeta via drop-and-refit).
    struct BetaCalibration: Sendable, Equatable {
        let a: Double
        let b: Double
        let c: Double
        let activeFeatures: BetaFeatures

        enum BetaFeatures: Sendable, Equatable {
            case full
            case dropA
            case dropB
            case interceptOnly
        }

        /// Evaluate the Beta map for a given conviction s ∈ [0,1].
        /// Clamps s to (eps, 1-eps) to avoid ±∞ features, consistent with the fitting clamp.
        nonisolated func winProb(_ s: Double) -> Double {
            let eps = 1e-6
            let sc = Swift.max(eps, Swift.min(1.0 - eps, s))
            let x1 = Foundation.log(sc)
            let x2 = -Foundation.log(1.0 - sc)
            let z: Double
            switch activeFeatures {
            case .full:          z = c + a * x1 + b * x2
            case .dropA:         z = c + b * x2
            case .dropB:         z = c + a * x1
            case .interceptOnly: z = c
            }
            return 1.0 / (1.0 + Foundation.exp(-z))
        }
    }

    nonisolated static func fitBeta(_ outcomes: [(conviction: Double, won: Bool)]) -> BetaCalibration? {
        let n = outcomes.count
        guard n > 0 else { return nil }
        let nPos = outcomes.lazy.filter { $0.won }.count
        let nNeg = n - nPos
        guard nPos > 0, nNeg > 0 else { return nil }

        let eps = 1e-6

        let rows: [(x0: Double, x1: Double, x2: Double, y: Double)] = outcomes.map { o in
            let sc = Swift.max(eps, Swift.min(1.0 - eps, o.conviction))
            return (x0: 1.0,
                    x1: Foundation.log(sc),
                    x2: -Foundation.log(1.0 - sc),
                    y: o.won ? 1.0 : 0.0)
        }

        func irls(includeX1: Bool, includeX2: Bool) -> (c: Double, a: Double, b: Double) {

            var c: Double
            if includeX1 || includeX2 {
                c = Foundation.log((Double(nNeg) + 1.0) / (Double(nPos) + 1.0))
            } else {
                c = Foundation.log(Double(nPos) / Double(nNeg))
            }
            var a = includeX1 ? 1.0 : 0.0
            var b = includeX2 ? 1.0 : 0.0

            for _ in 0..<25 {

                var g0 = 0.0, g1 = 0.0, g2 = 0.0
                var h00 = 0.0, h01 = 0.0, h02 = 0.0
                var h11 = 0.0, h12 = 0.0, h22 = 0.0

                for row in rows {
                    let z = c * row.x0 + a * row.x1 + b * row.x2
                    let p = 1.0 / (1.0 + Foundation.exp(-z))
                    let dz = row.y - p
                    let w = Swift.max(p * (1.0 - p), 1e-9)

                    g0 += dz * row.x0
                    if includeX1 { g1 += dz * row.x1 }
                    if includeX2 { g2 += dz * row.x2 }

                    h00 += w * row.x0 * row.x0
                    if includeX1 { h01 += w * row.x0 * row.x1; h11 += w * row.x1 * row.x1 }
                    if includeX2 { h02 += w * row.x0 * row.x2; h22 += w * row.x2 * row.x2 }
                    if includeX1 && includeX2 { h12 += w * row.x1 * row.x2 }
                }

                let ridge = 1e-8
                h00 += ridge
                if includeX1 { h11 += ridge }
                if includeX2 { h22 += ridge }

                let (dc, da, db): (Double, Double, Double)
                if includeX1 && includeX2 {

                    let det = h00*(h11*h22 - h12*h12) - h01*(h01*h22 - h12*h02) + h02*(h01*h12 - h11*h02)
                    guard abs(det) > 1e-12 else { break }

                    let c00 =  (h11*h22 - h12*h12)
                    let c01 = -(h01*h22 - h12*h02)
                    let c02 =  (h01*h12 - h11*h02)
                    let c10 = -(h01*h22 - h12*h02)
                    let c11 =  (h00*h22 - h02*h02)
                    let c12 = -(h00*h12 - h01*h02)
                    let c20 =  (h01*h12 - h11*h02)
                    let c21 = -(h00*h12 - h01*h02)
                    let c22 =  (h00*h11 - h01*h01)
                    dc = (c00*g0 + c10*g1 + c20*g2) / det
                    da = (c01*g0 + c11*g1 + c21*g2) / det
                    db = (c02*g0 + c12*g1 + c22*g2) / det
                } else if includeX1 {

                    let det = h00*h11 - h01*h01
                    guard abs(det) > 1e-12 else { break }
                    dc = (h11*g0 - h01*g1) / det
                    da = (h00*g1 - h01*g0) / det
                    db = 0.0
                } else if includeX2 {

                    let det = h00*h22 - h02*h02
                    guard abs(det) > 1e-12 else { break }
                    dc = (h22*g0 - h02*g2) / det
                    da = 0.0
                    db = (h00*g2 - h02*g0) / det
                } else {

                    guard abs(h00) > 1e-12 else { break }
                    dc = g0 / h00
                    da = 0.0
                    db = 0.0
                }
                c += dc; a += da; b += db
                if abs(dc) + abs(da) + abs(db) < 1e-10 { break }
            }
            return (c: c, a: a, b: b)
        }

        let (c0, a0, b0) = irls(includeX1: true, includeX2: true)

        let aNeg = a0 < 0
        let bNeg = b0 < 0

        if !aNeg && !bNeg {
            return BetaCalibration(a: a0, b: b0, c: c0, activeFeatures: .full)
        } else if aNeg && bNeg {

            let (c1, _, _) = irls(includeX1: false, includeX2: false)
            return BetaCalibration(a: 0.0, b: 0.0, c: c1, activeFeatures: .interceptOnly)
        } else if aNeg {

            let (c1, _, b1) = irls(includeX1: false, includeX2: true)

            if b1 <= 0 {
                let (c2, _, _) = irls(includeX1: false, includeX2: false)
                return BetaCalibration(a: 0.0, b: 0.0, c: c2, activeFeatures: .interceptOnly)
            }
            return BetaCalibration(a: 0.0, b: b1, c: c1, activeFeatures: .dropA)
        } else {

            let (c1, a1, _) = irls(includeX1: true, includeX2: false)

            if a1 <= 0 {
                let (c2, _, _) = irls(includeX1: false, includeX2: false)
                return BetaCalibration(a: 0.0, b: 0.0, c: c2, activeFeatures: .interceptOnly)
            }
            return BetaCalibration(a: a1, b: 0.0, c: c1, activeFeatures: .dropB)
        }
    }

    // MARK: - iter7: OOS candidate-selector (leak-free, identity-conservative)

    /// Materialize a calibration function into the standard Bin[] substrate.
    /// `mapFn` is called at each band midpoint; bins are non-decreasing by construction when mapFn is monotone.
    private nonisolated static func materializeBins(
        mapFn: (Double) -> Double,
        nBins: Int,
        bandCounts: [Int]
    ) -> [Bin] {
        let width = 1.0 / Double(nBins)
        return (0..<nBins).map { k in
            let mid = (Double(k) + 0.5) * width
            let p = Swift.max(0.0, Swift.min(1.0, mapFn(mid)))
            return Bin(upper: Double(k + 1) * width, winProb: p, n: bandCounts[k])
        }
    }

    /// Compute OOS Brier score of a calibration on test rows.
    private nonisolated static func brierScore(
        _ cal: StockSageConvictionCalibration,
        test: [(conviction: Double, won: Bool)]
    ) -> Double {
        guard !test.isEmpty else { return Double.greatestFiniteMagnitude }
        let eps = 1e-9
        var sum = 0.0
        for row in test {
            let p = Swift.max(eps, Swift.min(1.0 - eps, cal.winProb(row.conviction)))
            let y = row.won ? 1.0 : 0.0
            sum += (p - y) * (p - y)
        }
        return sum / Double(test.count)
    }

    private nonisolated static func selectCalibration(
        _ outcomes: [(conviction: Double, won: Bool)],
        binCount: Int, minPerBin: Int, z: Double, prior: Double
    ) -> StockSageConvictionCalibration? {
        let n = outcomes.count

        let testFraction = 0.3
        let embargo = 1
        let minTrainSamples = 30

        let testN = Int((Double(n) * testFraction).rounded())
        let gap = Swift.max(0, embargo)
        guard testN >= 1, n - testN - gap >= minTrainSamples else {

            return buildIdentity(outcomes, binCount: binCount, minPerBin: minPerBin, clampToPrior: true)
        }
        let trainEnd = n - testN - gap
        let train = Array(outcomes[0..<trainEnd])
        let test  = Array(outcomes[(n - testN)..<n])
        guard !train.isEmpty, !test.isEmpty else {
            return buildIdentity(outcomes, binCount: binCount, minPerBin: minPerBin, clampToPrior: true)
        }

        let nBinsAll = Swift.max(2, Swift.min(binCount, Swift.max(1, n / Swift.max(1, minPerBin))))

        var bandCountsAll = [Int](repeating: 0, count: nBinsAll)
        for o in outcomes {
            let c = Swift.max(0, Swift.min(1, o.conviction))
            let idx = Swift.min(nBinsAll - 1, Int(c * Double(nBinsAll)))
            bandCountsAll[idx] += 1
        }

        let identityCal = buildIdentity(outcomes, binCount: binCount, minPerBin: minPerBin)
        guard let identityCal else { return nil }
        let identityBrier = brierScore(identityCal, test: test)

        var betaTrainCal: StockSageConvictionCalibration? = nil
        if let beta = fitBeta(train) {
            let bins = materializeBins(mapFn: { beta.winProb($0) },
                                       nBins: nBinsAll, bandCounts: bandCountsAll)
            betaTrainCal = StockSageConvictionCalibration(bins: bins, sampleSize: n, method: .beta)
        }

        var isoTrainCal: StockSageConvictionCalibration? = nil

        assert(train.count >= minTrainSamples,
               "Invariant violated: train.count \(train.count) < minTrainSamples \(minTrainSamples); guard at selectCalibration entry should have prevented this path")
        do {

            let nBinsTrain = Swift.max(2, Swift.min(binCount, Swift.max(1, train.count / Swift.max(1, minPerBin))))
            var trainCounts = [Int](repeating: 0, count: nBinsTrain)
            for o in train {
                let c = Swift.max(0, Swift.min(1, o.conviction))
                let idx = Swift.min(nBinsTrain - 1, Int(c * Double(nBinsTrain)))
                trainCounts[idx] += 1
            }
            var wins = [Int](repeating: 0, count: nBinsTrain)
            var total = [Int](repeating: 0, count: nBinsTrain)
            for o in train {
                let c = Swift.max(0, Swift.min(1, o.conviction))
                let idx = Swift.min(nBinsTrain - 1, Int(c * Double(nBinsTrain)))
                total[idx] += 1
                if o.won { wins[idx] += 1 }
            }
            var values = [Double](repeating: prior, count: nBinsTrain)
            var weights = [Double](repeating: 0.5, count: nBinsTrain)
            for k in 0..<nBinsTrain where total[k] > 0 {
                values[k] = wilsonLowerBound(wins: wins[k], n: total[k], z: z)
                weights[k] = Double(total[k])
            }
            let smoothed = poolAdjacentViolators(values, weights: weights)

            let isoTrainBins = (0..<nBinsAll).map { k -> Bin in
                let mid = (Double(k) + 0.5) / Double(nBinsAll)
                let isoIdx = Swift.min(nBinsTrain - 1, Int(mid * Double(nBinsTrain)))
                return Bin(upper: Double(k + 1) / Double(nBinsAll),
                           winProb: Swift.max(0, Swift.min(1, smoothed[isoIdx])), n: bandCountsAll[k])
            }
            isoTrainCal = StockSageConvictionCalibration(bins: isoTrainBins, sampleSize: n, method: .isotonicWilson)
        }

        let betaBrier = betaTrainCal.map { brierScore($0, test: test) } ?? Double.greatestFiniteMagnitude
        let isoBrier  = isoTrainCal.map  { brierScore($0, test: test) } ?? Double.greatestFiniteMagnitude

        let strictMargin = 1e-9
        var bestBrier = identityBrier
        var winner: String = "identity"

        if betaBrier < bestBrier - strictMargin {
            bestBrier = betaBrier
            winner = "beta"
        }
        if isoBrier < bestBrier - strictMargin {

            winner = "isotonic"
        }

        switch winner {
        case "beta":
            guard let beta = fitBeta(outcomes) else {

                return identityCal
            }
            let bins = materializeBins(mapFn: { beta.winProb($0) },
                                       nBins: nBinsAll, bandCounts: bandCountsAll)
            return StockSageConvictionCalibration(bins: bins, sampleSize: n, method: .beta)
        case "isotonic":
            return fitIsotonic(outcomes, binCount: binCount, minPerBin: minPerBin, z: z, prior: prior)
        default:
            return identityCal
        }
    }

    /// Build an identity (pass-through) calibration: winProb(s) ≈ s.
    /// Materialized at band midpoints so it has the same Bin[] structure as other paths.
    private nonisolated static func buildIdentity(
        _ outcomes: [(conviction: Double, won: Bool)],
        binCount: Int, minPerBin: Int, clampToPrior: Bool = false
    ) -> StockSageConvictionCalibration? {
        let n = outcomes.count
        guard n > 0 else { return nil }
        let nBins = Swift.max(2, Swift.min(binCount, Swift.max(1, n / Swift.max(1, minPerBin))))
        var bandCounts = [Int](repeating: 0, count: nBins)
        for o in outcomes {
            let c = Swift.max(0, Swift.min(1, o.conviction))
            let idx = Swift.min(nBins - 1, Int(c * Double(nBins)))
            bandCounts[idx] += 1
        }

        let mapFn: (Double) -> Double = clampToPrior
            ? { Swift.min($0, StockSageExpectedValue.priorWinProb($0)) }
            : { $0 }
        let bins = materializeBins(mapFn: mapFn, nBins: nBins, bandCounts: bandCounts)

        return StockSageConvictionCalibration(bins: bins, sampleSize: n, method: .identity)
    }
}

// MARK: - Display provenance (F01/F02 — single source for the UI's measured/fitted/assumed wording)
extension StockSageConvictionCalibration {
    /// True when winProb genuinely comes from realized outcomes (isotonic Wilson-LCB or the
    /// OOS-validated Beta refit). False for identity (assumed) — Platt counts as fitted-from-
    /// outcomes but is surfaced as "fitted", not "measured", because it carries no
    /// conservatism haircut and no OOS validation.
    nonisolated var isMeasuredFromOutcomes: Bool {
        switch method {
        case .isotonicWilson, .beta: return true
        case .platt, .identity:      return false
        }
    }

    nonisolated var chipTitle: String {
        switch method {
        case .isotonicWilson: return "win% measured · n=\(sampleSize) (conservative)"
        case .beta:           return "win% measured · n=\(sampleSize) (OOS-validated)"
        case .platt:          return "win% fitted · n=\(sampleSize)"
        case .identity:       return "win% assumed (identity)"
        }
    }

    nonisolated var chipHelp: String {
        switch method {
        case .isotonicWilson:
            return "Win-rate measured from \(sampleSize) realized trades (your journal when it has enough, else the backtest) via Wilson lower-bound bins + isotonic smoothing — conservative and monotonic."
        case .beta:
            return "Win-rate fit from \(sampleSize) realized trades with a Beta-3param map that beat the identity floor out-of-sample. Measured and OOS-validated, but a CENTRAL estimate — not a conservative lower bound."
        case .platt:
            return "Win-rate fit from \(sampleSize) realized trades with Platt scaling — a central MLE estimate, NOT conservative (no sampling-uncertainty haircut)."
        case .identity:
            return "No fitted map beat the honesty floor out-of-sample, so conviction — capped at the conservative ~\(StockSageExpectedValue.assumedWinBandLabel) prior when the sample is too thin to validate out-of-sample — is used as the win probability (identity map) — an ASSUMPTION, not a rate measured from your \(sampleSize) outcomes. More closed trades let a real fit earn 'measured'."
        }
    }
}

// MARK: - Build straight from backtest trades
extension StockSageConvictionCalibration {

    nonisolated static func fit(fromBacktest trades: [BacktestTrade], dates: [Date] = [],
                                binCount: Int = 5, minSamples: Int = 30,
                                z: Double = 1.0, prior: Double = 0.5) -> StockSageConvictionCalibration? {
        let ordered: [BacktestTrade]
        if dates.count == trades.count {
            ordered = zip(dates, trades).sorted { $0.0 < $1.0 }.map { $0.1 }
        } else {
            ordered = trades
        }
        return fit(ordered.map { (conviction: $0.conviction, won: $0.r > 0) },
                   binCount: binCount, minSamples: minSamples, z: z, prior: prior)
    }

    nonisolated static func fit(fromJournal trades: [TradeRecord],
                                binCount: Int = 5, minSamples: Int = 30,
                                z: Double = 1.0, prior: Double = 0.5) -> StockSageConvictionCalibration? {

        let outcomes = trades
            .sorted { ($0.closedAt ?? .distantPast) < ($1.closedAt ?? .distantPast) }
            .compactMap { t -> (conviction: Double, won: Bool)? in
                guard let c = t.conviction, let r = t.realizedR else { return nil }
                return (conviction: c, won: r > 0)
            }
        return fit(outcomes, binCount: binCount, minSamples: minSamples, z: z, prior: prior)
    }

    nonisolated static func chronologicalSplit(_ trades: [TradeRecord],
                                               testFraction: Double = 0.3,
                                               embargo: Int = 1) -> (train: [TradeRecord], test: [TradeRecord]) {
        let closed = trades.filter { $0.closedAt != nil }
            .sorted { ($0.closedAt ?? .distantPast) < ($1.closedAt ?? .distantPast) }
        let f = Swift.max(0, Swift.min(1, testFraction))
        let n = closed.count
        let testN = Int((Double(n) * f).rounded())
        let gap = Swift.max(0, embargo)
        guard testN >= 1, n - testN - gap >= 1 else { return (train: [], test: []) }
        let trainEnd = n - testN - gap
        return (train: Array(closed[0..<trainEnd]), test: Array(closed[(n - testN)..<n]))
    }

    struct OOSCalibrationCheck: Sendable, Equatable {
        let oosBrier: Double
        let baselineBrier: Double
        let oosLogLoss: Double
        let n: Int
        /// The calibration generalizes only if it beats the no-skill base-rate predictor out-of-sample.
        nonisolated var addsSkill: Bool { oosBrier < baselineBrier }
    }

    nonisolated static func validateOutOfSample(_ trades: [TradeRecord],
                                                testFraction: Double = 0.3, embargo: Int = 1,
                                                minTrainSamples: Int = 30) -> OOSCalibrationCheck? {
        let (train, test) = chronologicalSplit(trades, testFraction: testFraction, embargo: embargo)
        guard let cal = fit(fromJournal: train, minSamples: minTrainSamples) else { return nil }

        let trainWon = train.compactMap { t -> Bool? in
            guard t.conviction != nil, let r = t.realizedR else { return nil }
            return r > 0
        }
        guard !trainWon.isEmpty else { return nil }
        let baseRate = Double(trainWon.filter { $0 }.count) / Double(trainWon.count)

        let eps = 1e-9
        var brier = 0.0, baseBrier = 0.0, logloss = 0.0, count = 0
        for t in test {
            guard let c = t.conviction, let r = t.realizedR else { continue }
            let a = r > 0 ? 1.0 : 0.0
            let p = Swift.max(eps, Swift.min(1 - eps, cal.winProb(c)))
            brier += (p - a) * (p - a)
            baseBrier += (baseRate - a) * (baseRate - a)
            logloss += -(a * Foundation.log(p) + (1 - a) * Foundation.log(1 - p))
            count += 1
        }
        guard count >= 1 else { return nil }
        let nD = Double(count)
        return OOSCalibrationCheck(oosBrier: brier / nD, baselineBrier: baseBrier / nD,
                                   oosLogLoss: logloss / nD, n: count)
    }
}
