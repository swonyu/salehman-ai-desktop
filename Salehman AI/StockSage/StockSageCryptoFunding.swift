import Foundation

// MARK: - Crypto perp funding drag (CRYPTO_RISK #4)

struct CryptoFundingDrag: Sendable, Equatable {
    let leverage: Double
    let holdDays: Double
    let annualFundingBpsLow: Double
    let annualFundingBpsHigh: Double
    let fundingDragRMid: Double
    let fundingDragRHigh: Double
    let netEdgeRAfterFunding: Double
    let stillPositiveMid: Bool
    let note: String
    let caveat: String
}

enum StockSageCryptoFunding {

    nonisolated static let defaultAnnualFundingBps = (low: 300.0, high: 3000.0)

    nonisolated static let caveat = "Funding is the most regime-dependent cost in crypto and the hardest to estimate honestly — this is an owner-tunable ESTIMATE band, not a forecast and never a quote. It can flip sign (a negative-funding regime pays the long side to hold). Applies to perp/levered positions only. The stop is still the floor."

    nonisolated static func drag(spotNetExpectancyR: Double, riskFractionOfEquity: Double,
                                 leverage: Double, holdDays: Double,
                                 annualFundingBps: (low: Double, high: Double) = defaultAnnualFundingBps)
        -> CryptoFundingDrag? {
        guard leverage > 0, holdDays >= 0, riskFractionOfEquity > 0,
              annualFundingBps.low <= annualFundingBps.high else { return nil }
        func dragR(_ annualBps: Double) -> Double {
            leverage * (annualBps / 10_000 / 365) * holdDays / riskFractionOfEquity
        }
        let mid = dragR((annualFundingBps.low + annualFundingBps.high) / 2)
        let high = dragR(annualFundingBps.high)
        let after = spotNetExpectancyR - mid

        let note = String(format: "Est. funding effect over %.0f day(s) at %.1f×: %+.2fR mid (%+.2fR at the high band) off a %+.2fR spot net edge → %+.2fR left (mid). Funding can flip sign — a negative-funding regime PAYS longs to hold. Estimate, not a forecast; the stop is still your floor.",
                          holdDays, leverage, -mid, -high, spotNetExpectancyR, after)
        return CryptoFundingDrag(leverage: leverage, holdDays: holdDays,
                                 annualFundingBpsLow: annualFundingBps.low,
                                 annualFundingBpsHigh: annualFundingBps.high,
                                 fundingDragRMid: mid, fundingDragRHigh: high,
                                 netEdgeRAfterFunding: after, stillPositiveMid: after > 0,
                                 note: note, caveat: caveat)
    }
}
