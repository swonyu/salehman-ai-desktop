import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Leverage risk (pure) — none of what leverage changes is upside.

struct StockSageLeverageTests {
    typealias L = StockSageLeverage

    @Test func leverageQuantifiesLiquidationAndAmplification() {

        let l3 = L.assess(leverage: 3, entry: 100)!
        #expect(abs(l3.liquidationMovePct - 100.0 / 3) < 1e-9)
        #expect(abs(l3.liquidationPrice - 100 * (1 - 1.0 / 3)) < 1e-9)
        #expect(abs(l3.drawdownMultiplier - 3) < 1e-9 && l3.canLoseMoreThanAccount)
        #expect(l3.caveat.lowercased().contains("more than") && l3.verdict.lowercased().contains("wipes"))

        let book = L.assess(account: 10_000, notional: 30_000, entry: 100)!
        #expect(abs(book.leverage - 3) < 1e-9 && book.canLoseMoreThanAccount)

        let cash = L.assess(leverage: 1, entry: 100)!
        #expect(!cash.canLoseMoreThanAccount && cash.liquidationPrice == 0)

        #expect(L.assess(leverage: 1, entry: 100, instrumentCanLoseMoreThanAccount: true)!.canLoseMoreThanAccount)

        #expect(L.assess(leverage: 0, entry: 100) == nil)
        #expect(L.assess(account: 0, notional: 30_000, entry: 100) == nil)
    }

    @Test func shortSideLiquidationIsAboveEntryNotBelow() {

        let s3 = L.assess(leverage: 3, entry: 100, isShort: true)!
        #expect(abs(s3.liquidationPrice - 100 * (1 + 1.0 / 3)) < 1e-9)
        #expect(s3.liquidationPrice > s3.entry)

        #expect(L.assess(leverage: 1, entry: 100, isShort: true)!.canLoseMoreThanAccount)

        let defaulted = L.assess(leverage: 3, entry: 100)!
        #expect(abs(defaulted.liquidationPrice - 100 * (1 - 1.0 / 3)) < 1e-9)

        let bookShort = L.assess(account: 10_000, notional: 30_000, entry: 100, isShort: true)!
        #expect(abs(bookShort.liquidationPrice - 100 * (1 + 1.0 / 3)) < 1e-9)
    }

    @Test func theThreeRiskEnginesCarryHonestCaveats() {

        #expect(StockSageLeverage.caveat.lowercased().contains("more than"))
        #expect(StockSageGapRisk.caveat.lowercased().contains("not a guaranteed fill"))
        #expect(StockSageLossLimit.caveat.lowercased().contains("not a probability edge"))
    }
}
