import Foundation

// MARK: - "What if I add this" portfolio impact

struct WhatIfImpact: Sendable, Equatable {
    let candidateClass: String
    let beforeTopClass: String
    let beforeTopFraction: Double
    let afterTopClass: String
    let afterTopFraction: Double

    let crossesConcentration: Bool

    nonisolated var isWarning: Bool { crossesConcentration }

    nonisolated var note: String {
        let after = Int((afterTopFraction * 100).rounded())
        let before = Int((beforeTopFraction * 100).rounded())
        if crossesConcentration {
            return "Adding this pushes \(afterTopClass) to ~\(after)% of the book — crossing into CONCENTRATED (>60%). Size smaller or pick a different class."
        }

        if afterTopClass != beforeTopClass {
            return "Top class shifts from \(beforeTopClass) (~\(before)%) to \(afterTopClass) (~\(after)%)."
        }
        if afterTopFraction > beforeTopFraction + 0.005 {
            return "Adding this raises \(afterTopClass) to ~\(after)% of the book (from ~\(before)%)."
        }
        return "Adding this keeps the book balanced — top class \(afterTopClass) ~\(after)%."
    }
}

enum StockSageWhatIf {
    nonisolated static let concentratedAbove = 0.60

    nonisolated static func proposedAddValue(sizedNotional: Double?, account: Double?, bookTotal: Double) -> Double {
        if let n = sizedNotional, let acct = account, acct > 0 {
            return Swift.min(n, acct)
        }
        return bookTotal * 0.10
    }

    /// Project concentration after adding `symbol` at `addedValue` to the current
    /// `holdings`, grouped by `classify` (default = asset class; pass
    /// StockSageSector.sector for a by-sector projection). Pure.
    nonisolated static func addingHolding(symbol: String, addedValue: Double,
                                          to holdings: [(symbol: String, value: Double)],
                                          classify: (String) -> String = StockSageAllocation.assetClass) -> WhatIfImpact {
        let before = StockSageAllocation.slices(holdings, by: classify)
        let after = StockSageAllocation.slices(holdings + [(symbol: symbol, value: Swift.max(addedValue, 0))], by: classify)
        let bTop = before.first
        let aTop = after.first
        let beforeFrac = bTop?.fraction ?? 0
        let afterFrac = aTop?.fraction ?? 0
        return WhatIfImpact(
            candidateClass: classify(symbol),
            beforeTopClass: bTop?.label ?? "—",
            beforeTopFraction: beforeFrac,
            afterTopClass: aTop?.label ?? "—",
            afterTopFraction: afterFrac,
            crossesConcentration: afterFrac > concentratedAbove && beforeFrac <= concentratedAbove)
    }
}
