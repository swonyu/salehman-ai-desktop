import Testing
import Foundation
@testable import Salehman_AI

/// Pins the Markets Portfolio holdings store: the cost math, the input guards
/// (a fat-fingered form submit must not store garbage), and JSON persistence.
/// Each test uses its OWN UserDefaults suite (cleared first) so the parallel
/// runner never races on a shared key.
@MainActor
struct StockSagePortfolioTests {

    private func freshStore(_ tag: String) -> StockSagePortfolio {
        let name = "test.portfolio.\(tag)"
        UserDefaults().removePersistentDomain(forName: name)
        let ud = UserDefaults(suiteName: name)!
        ud.removePersistentDomain(forName: name)
        return StockSagePortfolio(userDefaults: ud)
    }

    @Test func totalCostMultipliesSharesByBasis() {
        #expect(PortfolioPosition(symbol: "X", shares: 10, costBasis: 5).totalCost == 50)
    }

    @Test func addUppercasesAndTrimsSymbol() {
        let p = freshStore("trim")
        p.add(symbol: "  aapl ", shares: 10, costBasis: 100)
        #expect(p.positions.map(\.symbol) == ["AAPL"])
    }

    @Test func addRejectsBlankSymbolAndNonPositiveShares() {
        let p = freshStore("reject")
        p.add(symbol: "", shares: 10, costBasis: 100)
        p.add(symbol: "   ", shares: 10, costBasis: 100)
        p.add(symbol: "X", shares: 0, costBasis: 100)
        p.add(symbol: "Y", shares: -3, costBasis: 100)
        #expect(p.positions.isEmpty)
    }

    @Test func addRejectsNonFiniteSharesAndCostBasis() {
        let p = freshStore("nonfinite")
        p.add(symbol: "X", shares: .infinity, costBasis: 100)
        p.add(symbol: "Y", shares: -.infinity, costBasis: 100)
        p.add(symbol: "Z", shares: .nan, costBasis: 100)
        p.add(symbol: "W", shares: 10, costBasis: .infinity)
        p.add(symbol: "V", shares: 10, costBasis: .nan)
        #expect(p.positions.isEmpty)
    }

    @Test func addAllowsZeroCostBasis() {
        let p = freshStore("zerocost")
        p.add(symbol: "GIFT", shares: 5, costBasis: 0)
        #expect(p.positions.count == 1)
        #expect(p.positions[0].totalCost == 0)
    }

    @Test func removeDeletesByIdAndClearEmpties() {
        let p = freshStore("remove")
        p.add(symbol: "A", shares: 1, costBasis: 1)
        p.add(symbol: "B", shares: 2, costBasis: 2)
        p.remove(p.positions[0].id)
        #expect(p.positions.map(\.symbol) == ["B"])
        p.clear()
        #expect(p.positions.isEmpty)
    }

    @Test func holdingsPersistAcrossInstances() {
        let name = "test.portfolio.persist"
        UserDefaults().removePersistentDomain(forName: name)
        let ud = UserDefaults(suiteName: name)!
        ud.removePersistentDomain(forName: name)
        StockSagePortfolio(userDefaults: ud).add(symbol: "AAPL", shares: 10, costBasis: 150)
        let reloaded = StockSagePortfolio(userDefaults: ud)
        #expect(reloaded.positions.map(\.symbol) == ["AAPL"])
        #expect(reloaded.positions.first?.shares == 10)
        #expect(reloaded.positions.first?.totalCost == 1500)
    }

    @Test func qaSeedAssignsInMemoryWithoutTouchingUserDefaults() {
        let name = "test.portfolio.qaseed"
        UserDefaults().removePersistentDomain(forName: name)
        let ud = UserDefaults(suiteName: name)!
        ud.removePersistentDomain(forName: name)
        let p = StockSagePortfolio(userDefaults: ud)
        p.qaSeed([PortfolioPosition(symbol: "AAPL", shares: 30, costBasis: 100)])
        #expect(p.positions.map(\.symbol) == ["AAPL"])

        let reloaded = StockSagePortfolio(userDefaults: ud)
        #expect(reloaded.positions.isEmpty)
    }
}

@MainActor
struct StockSagePortfolioAggregationTests {

    @Test func multiLotAggregatesSharesAndWeightedAverageCost() {
        let positions = [
            PortfolioPosition(symbol: "AAPL", shares: 10, costBasis: 90),
            PortfolioPosition(symbol: "AAPL", shares: 20, costBasis: 105),
        ]
        let held = StockSagePortfolio.holding(for: "AAPL", in: positions)
        #expect(held?.shares == 30)
        #expect(held?.costBasis == 100.0)
    }

    @Test func aggregationIgnoresOtherSymbolsAndIsCaseInsensitive() {
        let positions = [
            PortfolioPosition(symbol: "AAPL", shares: 10, costBasis: 90),
            PortfolioPosition(symbol: "MSFT", shares: 5, costBasis: 300),
        ]
        #expect(StockSagePortfolio.holding(for: "aapl", in: positions)?.shares == 10)
        #expect(StockSagePortfolio.holding(for: "MSFT", in: positions)?.costBasis == 300)
    }

    @Test func aggregationReturnsNilWhenSymbolNotHeld() {
        let positions = [PortfolioPosition(symbol: "AAPL", shares: 10, costBasis: 90)]
        #expect(StockSagePortfolio.holding(for: "TSLA", in: positions) == nil)
    }

    @Test func holdingBySymbolMatchesHoldingForEverySymbol() {
        let zeroShareLot = PortfolioPosition(symbol: "TSLA", shares: 0, costBasis: 200)
        let positions = [
            PortfolioPosition(symbol: "AAPL", shares: 10, costBasis: 90),
            PortfolioPosition(symbol: "AAPL", shares: 20, costBasis: 105),
            PortfolioPosition(symbol: "MSFT", shares: 5, costBasis: 300),
            zeroShareLot,
        ]
        let dict = StockSagePortfolio.holdingBySymbol(in: positions)
        for sym in ["AAPL", "MSFT", "TSLA"] {
            #expect(dict[sym] == StockSagePortfolio.holding(for: sym, in: positions))
        }
        #expect(dict["TSLA"] == nil)
        #expect(dict.count == 2)
    }

    @Test func unrealizedPctPositiveCase() {
        let held = AggregatedHolding(symbol: "X", shares: 1, costBasis: 100)
        #expect(held.unrealizedPct(vs: 110) == 10.0)
    }

    @Test func unrealizedPctNegativeCase() {
        let held = AggregatedHolding(symbol: "X", shares: 1, costBasis: 100)
        #expect(held.unrealizedPct(vs: 90) == -10.0)
    }

    @Test func unrealizedPctNilOnNonPositiveCostOrPrice() {
        let heldZeroCost = AggregatedHolding(symbol: "X", shares: 1, costBasis: 0)
        #expect(heldZeroCost.unrealizedPct(vs: 100) == nil)
        let heldPositiveCost = AggregatedHolding(symbol: "X", shares: 1, costBasis: 100)
        #expect(heldPositiveCost.unrealizedPct(vs: 0) == nil)
        #expect(heldPositiveCost.unrealizedPct(vs: -5) == nil)
    }

    @Test func unrealizedPctRoundsToOneDecimalPin() {
        let held = AggregatedHolding(symbol: "X", shares: 1, costBasis: 97.25)
        #expect(held.unrealizedPct(vs: 103.7) == 6.6)
    }

    @Test func unrealizedPctNormalizesNegativeZero() {
        let held = AggregatedHolding(symbol: "X", shares: 1, costBasis: 100)
        let pct = held.unrealizedPct(vs: 99.96)
        #expect(pct == 0.0)
        let up = pct! >= 0
        let rendered = "\(up ? "+" : "")\(String(format: "%.1f", pct!))% vs avg cost"
        #expect(rendered == "+0.0% vs avg cost")
        #expect(!rendered.contains("+-"))
    }

    // MARK: save() cross-process reconciliation (2026-07-09 C8 — the paper store's

    @Test func foreignLotSurvivesAStaleProcessSave() {
        let suite = "portfolio.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let a = StockSagePortfolio(userDefaults: defaults)
        let b = StockSagePortfolio(userDefaults: defaults)
        a.add(symbol: "AAA", shares: 10, costBasis: 100)
        b.add(symbol: "BBB", shares: 5, costBasis: 50)
        let final = StockSagePortfolio(userDefaults: defaults)
        #expect(Set(final.positions.map(\.symbol)) == ["AAA", "BBB"])
    }

    @Test func removeAndClearStillDeleteDespiteTheReconcilingSave() {
        let suite = "portfolio.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let a = StockSagePortfolio(userDefaults: defaults)
        a.add(symbol: "AAA", shares: 10, costBasis: 100)
        let id = a.positions[0].id
        a.remove(id)
        #expect(StockSagePortfolio(userDefaults: defaults).positions.isEmpty)
        a.add(symbol: "AAA", shares: 10, costBasis: 100)
        a.clear()
        #expect(StockSagePortfolio(userDefaults: defaults).positions.isEmpty)
    }
}
