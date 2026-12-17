import Testing
import Foundation
@testable import Salehman_AI

// MARK: - F06 — multi-brake sizing composition

struct StockSageMultiBrakeTests {

    typealias Alloc = StockSageCapitalAllocator

    // MARK: - Helpers

    private func crisisRegime() -> MarketRegime {

        MarketRegime(state: .crisis, riskScore: -0.80, signals: ["VIX 50 — crisis"],
                     sizingBias: 0.25, caveat: "test")
    }

    private func brakedIdea(symbol: String) -> StockSageIdea {
        let advice = TradeAdvice(
            action: .buy, conviction: 0.7, regime: .bullTrend, rationale: [],
            stopPrice: 90, targetPrice: 130, suggestedWeight: 0.10, caveat: "x")

        let volRegime = VolRegime(
            current: 0.80, median: 0.20, percentile: 1.0,
            sizingMultiplier: 0.25,
            note: "Vol at 100th pct — braked to ×0.25",
            caveat: "test")
        return StockSageIdea(
            symbol: symbol, market: "TEST", price: 100,
            advice: advice, spark: [],
            dailyMove: nil, realizedVol: 0.80,
            volRegime: volRegime)
    }

    // MARK: - F06 core: all brakes compose — result < any single brake alone

    @Test func composedBrakesProduceWeightStrictlyBelowAnySingleBrake() {
        let idea = brakedIdea(symbol: "AAPL")
        let account = 100_000.0
        let maxHeat = 0.002

        let result = Alloc.allocate(
            ideas: [idea], account: account, maxHeat: maxHeat,
            regime: crisisRegime())

        guard let pos = result.positions.first else {

            Issue.record("Expected at least one funded position; got empty plan")
            return
        }

        #expect(pos.riskFraction > 0,
                "riskFraction must be positive — no zero-share lines survive")
        #expect(pos.shares > 0, "shares must be positive")

        #expect(result.totalHeat <= maxHeat + 1e-9,
                "totalHeat \(result.totalHeat) exceeds cap \(maxHeat)")

        let regimeOnly    = min(0.174 * 0.25, 0.20)
        let volOnly       = 0.174 / 4.0
        let volRegimeOnly = 0.174 * 0.25
        #expect(pos.riskFraction < regimeOnly,
                "Composed weight \(pos.riskFraction) must be below regime-only \(regimeOnly)")
        #expect(pos.riskFraction < volOnly,
                "Composed weight \(pos.riskFraction) must be below vol-only \(volOnly)")
        #expect(pos.riskFraction < volRegimeOnly,
                "Composed weight \(pos.riskFraction) must be below volRegime-only \(volRegimeOnly)")

        #expect(abs(result.requestedHeat - 0.00271875) < 1e-6,
                "requestedHeat (pre-cap) must equal the fully-composed weight 0.00271875; got \(result.requestedHeat)")
    }

    // MARK: - F06: total heat ≤ cap even with three braked ideas

    @Test func heatCapHoldsWithThreeBrakedIdeas() {

        let ideas = ["AAPL", "MSFT", "NVDA"].map { brakedIdea(symbol: $0) }
        let result = Alloc.allocate(
            ideas: ideas, account: 100_000, maxHeat: 0.005,
            regime: crisisRegime())

        #expect(result.totalHeat <= 0.005 + 1e-9,
                "totalHeat \(result.totalHeat) must not exceed cap 0.005")

        for pos in result.positions {
            #expect(pos.riskFraction > 0, "Every position must have positive risk fraction")
            #expect(pos.shares > 0, "Every position must have at least 1 share")
        }
    }

    // MARK: - F06: edge order preserved

    @Test func edgeOrderPreservedAfterComposition() {

        let highConv = TradeAdvice(action: .buy, conviction: 0.9, regime: .bullTrend,
                                   rationale: [], stopPrice: 90, targetPrice: 160,
                                   suggestedWeight: 0.10, caveat: "x")
        let lowConv = TradeAdvice(action: .buy, conviction: 0.5, regime: .bullTrend,
                                  rationale: [], stopPrice: 90, targetPrice: 130,
                                  suggestedWeight: 0.05, caveat: "x")
        let volReg = VolRegime(current: 0.80, median: 0.20, percentile: 1.0,
                               sizingMultiplier: 0.25, note: "test", caveat: "test")

        let ideaHigh = StockSageIdea(symbol: "HIGH", market: "T", price: 100,
                                     advice: highConv, spark: [],
                                     dailyMove: nil, realizedVol: 0.80, volRegime: volReg)
        let ideaLow = StockSageIdea(symbol: "LOW", market: "T", price: 100,
                                    advice: lowConv, spark: [],
                                    dailyMove: nil, realizedVol: 0.80, volRegime: volReg)

        let result = Alloc.allocate(
            ideas: [ideaHigh, ideaLow], account: 100_000, maxHeat: 0.10,
            regime: crisisRegime())

        guard result.positions.count == 2 else { return }

        #expect(result.positions[0].symbol == "HIGH",
                "Higher-conviction idea must rank first after composition; got \(result.positions.map(\.symbol))")
        #expect(result.positions[0].riskFraction >= result.positions[1].riskFraction,
                "Positions must be sorted desc by riskFraction")
    }

    // MARK: - F06: vol-regime brake composes with vol-targeting (not one or the other)

    @Test func volRegimeBrakeComposesWithVolTargeting() {

        func ideaWithMult(_ mult: Double, symbol: String) -> StockSageIdea {
            let adv = TradeAdvice(action: .buy, conviction: 0.7, regime: .bullTrend,
                                  rationale: [], stopPrice: 90, targetPrice: 130,
                                  suggestedWeight: 0.10, caveat: "x")
            let vr = VolRegime(current: 0.80, median: mult == 1.0 ? 0.80 : 0.20,
                               percentile: mult == 1.0 ? 0.5 : 1.0,
                               sizingMultiplier: mult, note: "test", caveat: "test")
            return StockSageIdea(symbol: symbol, market: "T", price: 100,
                                 advice: adv, spark: [],
                                 dailyMove: nil, realizedVol: 0.80, volRegime: vr)
        }

        let braked   = Alloc.allocate(ideas: [ideaWithMult(0.25, symbol: "BRAKED")],
                                      account: 100_000, maxHeat: 0.5)
        let unbraked = Alloc.allocate(ideas: [ideaWithMult(1.00, symbol: "UNBRAKED")],
                                      account: 100_000, maxHeat: 0.5)

        guard let bPos = braked.positions.first, let uPos = unbraked.positions.first else {
            Issue.record("Both ideas should be funded"); return
        }
        #expect(bPos.riskFraction < uPos.riskFraction,
                "volRegime brake 0.25 must produce strictly smaller weight than mult=1.0; got braked=\(bPos.riskFraction) unbraked=\(uPos.riskFraction)")

        #expect(abs(uPos.riskFraction - 0.0435) < 1e-6,
                "unbraked riskFraction must be 0.0435 (halfKelly 0.174 ÷ cryptoScaler 4); got \(uPos.riskFraction)")
        #expect(abs(bPos.riskFraction - 0.010875) < 1e-6,
                "braked riskFraction must be 0.010875 (0.0435 × volRegimeMult 0.25); got \(bPos.riskFraction)")
    }

    // MARK: - F06: no negative-share lines survive

    @Test func noZeroOrNegativeSharesAfterAllBrakes() {

        let idea = brakedIdea(symbol: "AAPL")
        let result = Alloc.allocate(
            ideas: [idea], account: 1_000, maxHeat: 0.0001,
            regime: crisisRegime())

        for pos in result.positions {
            #expect(pos.shares > 0, "No zero-share position should survive allocation")
            #expect(pos.riskFraction > 0, "No zero-risk-fraction position should survive")
        }
    }
}
