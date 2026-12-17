import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Today's plan (pure compose)

struct StockSageTodayPlanTests {

    private func idea(_ symbol: String, action: TradeAdvice.Action = .strongBuy, conviction: Double,
                      stop: Double?, target: Double?) -> StockSageIdea {
        StockSageIdea(symbol: symbol, market: "M", price: 100,
                      advice: TradeAdvice(action: action, conviction: conviction, regime: .bullTrend, rationale: [],
                                          stopPrice: stop, targetPrice: target, suggestedWeight: 0.05, caveat: "x"),
                      spark: [])
    }

    @Test func composesBestGateSizeAndCaveat() {
        let i = idea("BTC-USD", conviction: 0.9, stop: 90, target: 130)
        let plan = StockSageTodayPlan.build(idea: i, ev: StockSageExpectedValue.ev(for: i),
                                            account: 10_000, riskFraction: 0.01)
        #expect(plan.contains("BTC-USD"))
        #expect(plan.contains("Gate"))
        #expect(plan.contains("Clear to trade"))
        #expect(plan.lowercased().contains("stop"))
        #expect(plan.lowercased().contains("estimate"))
        #expect(plan.contains("1.") && plan.contains("2.") && plan.contains("3."))
        #expect(plan.contains("shares"))
    }

    @Test func sizeSegmentDollarFigureCarriesADollarSign() {

        let i = idea("AAPL", conviction: 0.9, stop: 90, target: 130)
        let plan = StockSageTodayPlan.build(idea: i, ev: StockSageExpectedValue.ev(for: i),
                                            account: 10_000, riskFraction: 0.01)
        #expect(plan.contains("10 shares ≈$100 at risk (10% of acct)"))
    }

    @Test func sampleDataIsFlaggedInTheCopiedPlan() {
        let i = idea("AAPL", conviction: 0.9, stop: 90, target: 130)

        let sample = StockSageTodayPlan.build(idea: i, ev: StockSageExpectedValue.ev(for: i),
                                              account: 10_000, riskFraction: 0.01, isSample: true)
        #expect(sample.uppercased().contains("SAMPLE"))
        #expect(sample.lowercased().contains("re-price"))

        let live = StockSageTodayPlan.build(idea: i, ev: StockSageExpectedValue.ev(for: i),
                                            account: 10_000, riskFraction: 0.01)
        #expect(!live.uppercased().contains("SAMPLE"))
    }

    @Test func staleCachePriceIsFlaggedInTheCopiedPlanIndependentOfIsSample() {
        let i = idea("AAPL", conviction: 0.9, stop: 90, target: 130)
        let priorDay = Calendar(identifier: .gregorian).date(byAdding: .day, value: -3, to: Date())!
        let stale = StockSageTodayPlan.build(idea: i, ev: StockSageExpectedValue.ev(for: i),
                                             account: 10_000, riskFraction: 0.01,
                                             isSample: false, priceAsOf: priorDay)
        #expect(stale.uppercased().contains("PRICE NOT LIVE"))
        #expect(stale.lowercased().contains("re-price"))
        #expect(!stale.uppercased().contains("SAMPLE"))

        let sameDay = StockSageTodayPlan.build(idea: i, ev: StockSageExpectedValue.ev(for: i),
                                               account: 10_000, riskFraction: 0.01,
                                               isSample: false, priceAsOf: Date())
        #expect(!sameDay.uppercased().contains("PRICE NOT LIVE"))

        let nilAsOf = StockSageTodayPlan.build(idea: i, ev: StockSageExpectedValue.ev(for: i),
                                               account: 10_000, riskFraction: 0.01)
        #expect(!nilAsOf.uppercased().contains("PRICE NOT LIVE"))
    }

    @Test func staleAnalysisIsFlaggedInTheCopiedPlanIndependentOfPrice() {
        let i = idea("AAPL", conviction: 0.9, stop: 90, target: 130)
        let staleAnalysis = StockSageTodayPlan.build(idea: i, ev: StockSageExpectedValue.ev(for: i),
                                                     account: 10_000, riskFraction: 0.01,
                                                     isSample: false, priceAsOf: Date(),
                                                     analysisStale: true)
        #expect(staleAnalysis.uppercased().contains("ANALYSIS OVER 4H OLD"))
        #expect(!staleAnalysis.uppercased().contains("PRICE NOT LIVE"))

        let fresh = StockSageTodayPlan.build(idea: i, ev: StockSageExpectedValue.ev(for: i),
                                             account: 10_000, riskFraction: 0.01)
        #expect(!fresh.uppercased().contains("ANALYSIS OVER 4H OLD"))
    }

    @Test func noStopWarnsAndGateBlocks() {
        let i = idea("X", conviction: 0.9, stop: nil, target: nil)

        let plan = StockSageTodayPlan.build(idea: i, ev: nil, account: nil, riskFraction: 0.01)

        #expect(plan.contains("BLOCKED by the pre-trade gate"))
        #expect(plan.contains("No order plan exported"))
        #expect(plan.contains("FAIL"))
        #expect(!plan.contains("shares"))
    }

    @Test func rankedActionGateIsNilWhenRiskFractionNotSuppliedAndCopyTextSaysNotEvaluated() {
        let i = idea("AAPL", conviction: 0.9, stop: 90, target: 130)
        let plan = StockSageTodayPlan.build(idea: i, ev: nil, account: nil, riskFraction: nil)

        #expect(plan.contains("Pre-trade gate: not evaluated — enter risk % to see the verdict."))
        #expect(!plan.contains("Clear to trade"))
        #expect(!plan.contains("Proceed with caution"))
        #expect(!plan.contains("Don't take this trade"))
    }

    // MARK: - TODAY-PARITY: held-position context (defaulted absent, held → present)

    @Test func heldContextAbsentWithoutPositions() {
        let i = idea("AAPL", conviction: 0.9, stop: 90, target: 130)

        let plan = StockSageTodayPlan.build(idea: i, ev: StockSageExpectedValue.ev(for: i),
                                            account: 10_000, riskFraction: 0.01)
        #expect(!plan.contains("holds"))
        #expect(StockSagePortfolio.holding(for: "AAPL", in: []) == nil)
    }

    @Test func heldContextPresentWhenPositionsResolveViaStockSagePortfolioHolding() {
        let i = idea("AAPL", conviction: 0.9, stop: 90, target: 130)
        let positions = [PortfolioPosition(symbol: "AAPL", shares: 30, costBasis: 90)]
        let plan = StockSageTodayPlan.build(idea: i, ev: StockSageExpectedValue.ev(for: i),
                                            account: 10_000, riskFraction: 0.01, positions: positions)

        let expectedShares = StockSagePortfolio.holding(for: "AAPL", in: positions)?.shares
        #expect(expectedShares == 30)
        #expect(plan.contains("holds 30 sh"))
    }

    @Test func blockedIdeaExportsAStatusReportNeverATicket() {

        let idea = StockSageIdea(
            symbol: "BLK", market: "M", price: 100,
            advice: TradeAdvice(action: .buy, conviction: 0.8, regime: .bullTrend, rationale: [],
                                stopPrice: 90, targetPrice: 120, suggestedWeight: 0.05, caveat: "x"),
            spark: [])
        let text = StockSageTodayPlan.build(idea: idea, ev: nil, account: 10_000, riskFraction: 0.03)
        #expect(text.contains("BLOCKED by the pre-trade gate"))
        #expect(text.contains("No order plan exported"))
        #expect(!text.contains("Entry"))
        #expect(!text.contains("shares"))

        let ok = StockSageTodayPlan.build(idea: idea, ev: nil, account: 10_000, riskFraction: 0.01)
        #expect(ok.contains("Entry"))
        #expect(!ok.contains("No order plan exported"))
    }

    @Test func buildDisclosesUnfundableZeroShareSizing() {
        let i = idea("AAPL", conviction: 0.9, stop: 90, target: 130)
        let unfundable = StockSageTodayPlan.build(idea: i, ev: StockSageExpectedValue.ev(for: i),
                                                   account: 1, riskFraction: 0.01)
        #expect(unfundable.contains("0 shares"))
        #expect(unfundable.contains("below the 1-share minimum at your account size"))

        let fundable = StockSageTodayPlan.build(idea: i, ev: StockSageExpectedValue.ev(for: i),
                                                 account: 100_000, riskFraction: 0.01)
        #expect(fundable.contains("shares"))
        #expect(!fundable.contains("below the 1-share minimum"))
    }

    @Test func fxMapMakesTheSRShareCountMatchTheStatedRiskFraction() {
        let i = idea("2222.SR", conviction: 0.9, stop: 92, target: 132)
        let withFX = StockSageTodayPlan.build(idea: i, ev: StockSageExpectedValue.ev(for: i),
                                              account: 10_000, riskFraction: 0.01,
                                              fxRatesToUSD: ["SAR": 1.0 / 3.75])
        #expect(withFX.contains("46 shares"))
        #expect(withFX.contains("368 SAR"))
        let withoutFX = StockSageTodayPlan.build(idea: i, ev: StockSageExpectedValue.ev(for: i),
                                                 account: 10_000, riskFraction: 0.01)
        #expect(withoutFX.contains("12 shares"))
    }
}
