import Foundation

// MARK: - Partial-profit ladder (scale-out plan)

struct LadderRung: Sendable, Equatable, Identifiable {
    let price: Double
    let rMultiple: Double
    let fraction: Double
    var id: Double { price }
}

struct PartialLadder: Sendable, Equatable {
    let rungs: [LadderRung]
    let blendedExitR: Double
}

enum StockSagePartialLadder {
    /// Evenly-spaced scale-out rungs (equal fractions) from the first R step up to the target
    /// (the last rung IS the target). Works long and short. nil for a degenerate setup.
    nonisolated static func levels(entry: Double, stop: Double, target: Double, rungs: Int = 3) -> PartialLadder? {

        guard entry.isFinite, stop.isFinite, target.isFinite else { return nil }
        let risk = abs(entry - stop)
        let reward = abs(target - entry)
        guard risk > 0, reward > 0, rungs >= 1, entry > 0 else { return nil }
        let targetR = reward / risk
        let sign: Double = target > entry ? 1 : -1
        let frac = 1.0 / Double(rungs)
        let out = (1...rungs).map { i -> LadderRung in
            let r = targetR * Double(i) / Double(rungs)
            return LadderRung(price: entry + sign * r * risk, rMultiple: r, fraction: frac)
        }
        return PartialLadder(rungs: out, blendedExitR: out.reduce(0.0) { $0 + $1.fraction * $1.rMultiple })
    }
}
