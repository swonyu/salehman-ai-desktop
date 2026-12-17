import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Trade-plan export (pure)

struct StockSageTradePlanTests {

    private func advice() -> TradeAdvice {
        TradeAdvice(action: .buy, conviction: 0.72, regime: .bullTrend,
                    rationale: ["50DMA rising", "RSI not overbought"],
                    stopPrice: 95, targetPrice: 124, suggestedWeight: 0.08,
                    caveat: "Not a guarantee — manage your risk.")
    }

    @Test func planContainsTheKeyLinesAndCaveat() {
        let rr = StockSageRewardRisk.assess(entry: 100, stop: 95, target: 124)
        let size = StockSagePositionSizer.size(account: 10_000, riskFraction: 0.01, entry: 100, stop: 95)
        let flags = [RiskFlag(label: "Earnings ≤3d", level: .high)]
        let plan = StockSageTradePlan.text(symbol: "AAPL", market: "NASDAQ", price: 100,
                                           advice: advice(), rewardRisk: rr, size: size, flags: flags)
        #expect(plan.contains("TRADE PLAN — AAPL (NASDAQ)"))
        #expect(plan.contains("Action: Buy"))
        #expect(plan.contains("Entry: 100.00"))
        #expect(plan.contains("Stop: 95.00"))
        #expect(plan.contains("Target: 124.00"))
        #expect(plan.contains("R:R:"))
        #expect(plan.contains("Size: 20 shares"))
        #expect(plan.contains("Risk flags: Earnings ≤3d"))
        #expect(plan.contains("Why: 50DMA rising; RSI not overbought"))
        #expect(plan.contains("Not a guarantee"))
    }

    @Test func sizeLineLabelsAtRiskInTheSymbolsOwnCurrencyNotDollars() {
        let size = StockSagePositionSizer.size(account: 10_000, riskFraction: 0.01, entry: 100, stop: 95)

        let sr = StockSageTradePlan.text(symbol: "1120.SR", market: "Tadawul", price: 100,
                                         advice: advice(), rewardRisk: nil, size: size, flags: [])
        #expect(sr.contains("20 shares · ≈100 SAR at risk"))
        #expect(!sr.contains("$100 at risk"))

        let us = StockSageTradePlan.text(symbol: "AAPL", market: "NASDAQ", price: 100,
                                         advice: advice(), rewardRisk: nil, size: size, flags: [])
        #expect(us.contains("≈$100 at risk"))
    }

    @Test func planMirrorsTheLeverageWarning() {

        let lev = StockSagePositionSizer.size(account: 10_000, riskFraction: 0.01, entry: 400, stop: 399)
        let plan = StockSageTradePlan.text(symbol: "X", market: "M", price: 400,
                                           advice: advice(), rewardRisk: nil, size: lev, flags: [])
        #expect(plan.contains("margin/leverage"))

        let normal = StockSagePositionSizer.size(account: 10_000, riskFraction: 0.01, entry: 100, stop: 95)
        let plan2 = StockSageTradePlan.text(symbol: "X", market: "M", price: 100,
                                            advice: advice(), rewardRisk: nil, size: normal, flags: [])
        #expect(!plan2.contains("margin/leverage"))
    }

    @Test func planOmitsAbsentOptionalsButKeepsCaveat() {
        var a = advice()
        a = TradeAdvice(action: .hold, conviction: 0.3, regime: .range, rationale: [],
                        stopPrice: nil, targetPrice: nil, suggestedWeight: 0, caveat: "Stand aside.")
        let plan = StockSageTradePlan.text(symbol: "X", market: "M", price: 50,
                                           advice: a, rewardRisk: nil, size: nil, flags: [])
        #expect(!plan.contains("Stop:"))
        #expect(!plan.contains("R:R:"))
        #expect(!plan.contains("Risk flags:"))
        #expect(!plan.contains("Why:"))
        #expect(plan.contains("Stand aside."))
    }

    // MARK: - Wave-9: adaptive price formatting + relabeled action line

    @Test func actionLineUsesSignalStrengthLabel() {
        let plan = StockSageTradePlan.text(symbol: "AAPL", market: "NASDAQ", price: 100,
                                           advice: advice(), rewardRisk: nil, size: nil, flags: [])

        #expect(plan.contains("signal strength 72/100"))
        #expect(plan.contains("rules-based score, not a win probability"))

        #expect(!plan.contains("conviction 72%"))
        #expect(!plan.contains("conviction"))
    }

    @Test func ladderPlanTextAdaptivePriceAndOrdering() {
        let ladder = StockSagePartialLadder.levels(entry: 100, stop: 95, target: 115, rungs: 3)!
        let rr = StockSageRewardRisk.assess(entry: 100, stop: 95, target: 115)
        let plan = StockSageTradePlan.text(symbol: "XYZ", market: "TSX", price: 100,
                                           advice: advice(), rewardRisk: rr, size: nil, flags: [],
                                           ladder: ladder)

        #expect(plan.contains("105.00 (+1.0R)"))
        #expect(plan.contains("110.00 (+2.0R)"))
        #expect(plan.contains("115.00 (+3.0R)"))

        #expect(plan.contains("blended exit +2.0R"))

        #expect(plan.contains("Assumes each level fills"))

        let lines = plan.components(separatedBy: "\n")
        let rrIdx   = lines.firstIndex(where: { $0.hasPrefix("R:R:") })!
        let scaleIdx = lines.firstIndex(where: { $0.hasPrefix("Scale-out") })!

        #expect(scaleIdx > rrIdx)
        if let sizeIdx = lines.firstIndex(where: { $0.hasPrefix("Size:") }) {
            #expect(scaleIdx < sizeIdx)
        }
    }

    @Test func chandelierPlanTextAdaptiveSubDollar() {
        let subDollarLevel = 0.0062
        let plan = StockSageTradePlan.text(symbol: "SHIB-USD", market: "Crypto", price: 0.0062,
                                           advice: advice(), rewardRisk: nil, size: nil, flags: [],
                                           chandelierLevel: subDollarLevel)

        #expect(plan.contains("~0.006200"))

        #expect(plan.contains("STARTING trailing level"))
        #expect(plan.contains("never down"))
        #expect(plan.contains("An exit rule, not a target"))

        #expect(plan.contains("Chandelier exit:"))

        #expect(!plan.contains("~0.01"))
    }
}
