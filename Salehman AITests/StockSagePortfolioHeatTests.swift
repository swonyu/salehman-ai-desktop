import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Portfolio heat (pure)

struct StockSagePortfolioHeatTests {
    typealias H = StockSagePortfolioHeat

    @Test func sumsOpenRiskAndLevels() {

        let h = H.compute(openTrades: [(10, 100, 95), (5, 200, 180)], accountSize: 10_000)!
        #expect(abs(h.dollarsAtRisk - 150) < 1e-9)
        #expect(abs(h.heatPct - 0.015) < 1e-9)
        #expect(h.level == .cool && h.openCount == 2)
        #expect(h.verdict.contains("room to add"))
    }

    @Test func warmAndHotBands() {

        #expect(H.compute(openTrades: [(70, 100, 90)], accountSize: 10_000)!.level == .warm)

        let hot = H.compute(openTrades: [(120, 100, 90)], accountSize: 10_000)!
        #expect(hot.level == .hot)
        #expect(hot.verdict.lowercased().contains("heavy"))
        #expect(hot.caveat.lowercased().contains("gap"))
    }

    @Test func guardsAndEmpties() {
        #expect(H.compute(openTrades: [], accountSize: 10_000)?.dollarsAtRisk == 0)
        #expect(H.compute(openTrades: [], accountSize: 10_000)?.level == .cool)
        #expect(H.compute(openTrades: [(10, 100, 95)], accountSize: 0) == nil)
    }

    @Test func heatAtExact10PercentBoundaryIsHot() {
        let h = StockSagePortfolioHeat.compute(openTrades: [(shares: 100, entry: 100, stop: 90)], accountSize: 10_000)!
        #expect(abs(h.heatPct - 0.10) < 1e-9)
        #expect(h.level == .hot)
        #expect(h.verdict.lowercased().contains("heavy"))
    }

    @Test func heatAtExact5PercentBoundaryIsWarm() {
        let h = StockSagePortfolioHeat.compute(openTrades: [(shares: 100, entry: 100, stop: 95)], accountSize: 10_000)!
        #expect(abs(h.heatPct - 0.05) < 1e-9)
        #expect(h.level == .warm)
        #expect(h.verdict.contains("getting full"))
    }

    @Test func nonFiniteTradeLegIsExcludedRatherThanCrashingVerdictsIntConversion() {

        let withInfEntry = H.compute(openTrades: [(10, .infinity, 95), (5, 200, 180)], accountSize: 10_000)!
        #expect(withInfEntry.heatPct.isFinite)
        #expect(abs(withInfEntry.dollarsAtRisk - 100) < 1e-9)
        _ = withInfEntry.verdict

        let withNaNShares = H.compute(openTrades: [(.nan, 100, 95)], accountSize: 10_000)!
        #expect(withNaNShares.dollarsAtRisk == 0)
        _ = withNaNShares.verdict

        let allBad = H.compute(openTrades: [(.infinity, 100, 95), (.nan, 200, 180)], accountSize: 10_000)!
        #expect(allBad.dollarsAtRisk == 0)
        #expect(allBad.level == .cool)
    }
}
