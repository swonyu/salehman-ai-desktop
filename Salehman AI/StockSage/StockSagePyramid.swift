import Foundation

// MARK: - Pyramiding (scale-in) ladder — mirror image of the scale-out PartialLadder

struct PyramidTier: Sendable, Equatable, Identifiable {
    let price: Double
    let rMultiple: Double
    let addOnFraction: Double
    let cumulativeFraction: Double
    var id: Double { rMultiple }
}

struct PyramidPlan: Sendable, Equatable {
    let tiers: [PyramidTier]
    let requestedFraction: Double
    let totalFraction: Double
    let riskCap: Double
    let scaleApplied: Double
    let caveat: String
}

enum StockSagePyramid {
    nonisolated static let caveat = "Pyramiding locks in early risk but needs more capital and assumes the trend keeps running — in chop, an add-on buys size right before the reversal. Only add to a trade that is already working; never force an add-on to average into a loser, and never let the total position bypass your risk cap."

    nonisolated static func levels(entry: Double, stop: Double, initialFraction: Double,
                                   riskCap: Double = StockSageKelly.maxFraction) -> PyramidPlan? {

        guard entry.isFinite, stop.isFinite, initialFraction.isFinite, riskCap.isFinite,
              entry > 0, initialFraction > 0, initialFraction <= 1, riskCap > 0 else { return nil }
        let risk = abs(entry - stop)
        guard risk > 0, risk.isFinite else { return nil }
        let cap = Swift.min(1, riskCap)
        let sign: Double = entry > stop ? 1 : -1

        let rMultiples: [Double] = [0.0, 0.5, 1.5]
        let rawAddOns: [Double] = [initialFraction, initialFraction * 0.5, initialFraction * 0.25]
        let requested = rawAddOns.reduce(0, +)
        let scale = requested > cap ? cap / requested : 1

        var running = 0.0
        let tiers = (0..<3).map { i -> PyramidTier in
            let addOn = rawAddOns[i] * scale
            running += addOn
            return PyramidTier(price: entry + sign * rMultiples[i] * risk, rMultiple: rMultiples[i],
                               addOnFraction: addOn, cumulativeFraction: running)
        }
        return PyramidPlan(tiers: tiers, requestedFraction: requested, totalFraction: running,
                           riskCap: cap, scaleApplied: scale, caveat: caveat)
    }
}
