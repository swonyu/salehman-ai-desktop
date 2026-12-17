import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Capital allocator (pure) — half-Kelly, edge-weighted, heat-capped.

struct StockSageCapitalAllocatorTests {
    typealias Alloc = StockSageCapitalAllocator

    private func idea(_ symbol: String, price: Double, stop: Double, target: Double,
                      conviction: Double, action: TradeAdvice.Action = .buy, spark: [Double] = []) -> StockSageIdea {
        StockSageIdea(symbol: symbol, market: "TEST", price: price,
                      advice: TradeAdvice(action: action, conviction: conviction, regime: .bullTrend,
                                          rationale: [], stopPrice: stop, targetPrice: target,
                                          suggestedWeight: 0, caveat: "x"),
                      spark: spark)
    }

    @Test func halfKellyIsAFractionNotDividedByAccount() {

        let a = Alloc.allocate(ideas: [idea("AAPL", price: 100, stop: 90, target: 130, conviction: 0.5)],
                               account: 10_000, maxHeat: 0.50)
        #expect(a.positions.count == 1)
        #expect(abs(a.positions[0].halfKelly - 0.1433333333) < 1e-6)
        #expect(abs(a.positions[0].riskFraction - 0.1433333333) < 1e-6)
        #expect(abs(a.scaleApplied - 1.0) < 1e-9)
        #expect(a.positions[0].shares == 143)
        #expect(abs(a.positions[0].dollarsAtRisk - 1430) < 1e-9)

        #expect(a.positions[0].dollarsAtRisk <= a.positions[0].riskFraction * 10_000 + 1e-9)
    }

    @Test func fundableCandidateCountNamesWhyThePlanIsEmptyWhenEveryPositionFloorsToZeroShares() {

        let a = Alloc.allocate(ideas: [idea("AAPL", price: 100, stop: 90, target: 130, conviction: 0.5)],
                               account: 1, maxHeat: 0.08)
        #expect(a.positions.isEmpty)
        #expect(a.fundableCandidateCount == 1)
    }

    @Test func fundableCandidateCountIsZeroWhenNothingQualifiesAtAll() {

        let a = Alloc.allocate(ideas: [], account: 10_000, maxHeat: 0.08)
        #expect(a.positions.isEmpty)
        #expect(a.fundableCandidateCount == 0)
    }

    @Test func capBindsAndTotalHeatNeverExceedsMax() {

        let ideas = [idea("AAA", price: 100, stop: 90,  target: 160, conviction: 0.9),
                     idea("BBB", price: 50,  stop: 45,  target: 80,  conviction: 0.9),
                     idea("CCC", price: 200, stop: 180, target: 320, conviction: 0.9)]
        let a = Alloc.allocate(ideas: ideas, account: 100_000, maxHeat: 0.08)
        #expect(a.positions.count == 3)
        #expect(a.scaleApplied < 1.0)
        #expect(a.totalHeat <= 0.08 + 1e-9)
        #expect(abs(a.totalHeat - 0.07985) < 1e-4)
        #expect(a.positions.allSatisfy { $0.shares > 0 })
        #expect(abs(a.maxHeat - 0.08) < 1e-9)

        #expect(zip(a.positions, a.positions.dropFirst()).allSatisfy { $0.riskFraction >= $1.riskFraction })
    }

    @Test func noSinglePositionExceedsTheKellyCap() {

        let a = Alloc.allocate(ideas: [idea("AAA", price: 100, stop: 90, target: 400, conviction: 0.99)],
                               account: 100_000, maxHeat: 0.50)
        #expect(a.positions.count == 1)
        #expect(a.positions[0].riskFraction <= 0.20 + 1e-9)
        #expect(a.positions[0].halfKelly > 0.20)
    }

    @Test func unscaledWhenRequestedHeatBelowCap() {

        let a = Alloc.allocate(ideas: [idea("LOW", price: 100, stop: 95, target: 110, conviction: 0.3)],
                               account: 10_000, maxHeat: 0.08)
        #expect(a.positions.count == 1)
        #expect(abs(a.scaleApplied - 1.0) < 1e-9)
        #expect(abs(a.positions[0].riskFraction - a.positions[0].halfKelly) < 1e-12)
    }

    @Test func allocatorVolTargetsHighVolNames() {
        func ideaVol(_ vol: Double?) -> StockSageIdea {
            StockSageIdea(symbol: "X", market: "M", price: 100,
                          advice: TradeAdvice(action: .buy, conviction: 0.6, regime: .bullTrend, rationale: [],
                                              stopPrice: 90, targetPrice: 130, suggestedWeight: 0, caveat: "x"),
                          spark: [], dailyMove: nil, realizedVol: vol)
        }
        func rf(_ vol: Double?) -> Double {
            Alloc.allocate(ideas: [ideaVol(vol)], account: 100_000, maxHeat: 0.5).positions.first?.riskFraction ?? 0
        }
        let calm = rf(0.15)
        #expect(calm > 0)
        #expect(rf(nil) == calm)
        #expect(rf(0.80) < calm * 0.5)
    }

    @Test func regimeSizingBiasScalesTheBook() {
        let i = idea("LOW", price: 100, stop: 95, target: 110, conviction: 0.3)
        func regime(_ bias: Double, _ state: MarketRegime.State) -> MarketRegime {
            MarketRegime(state: state, riskScore: 0, signals: [], sizingBias: bias, caveat: "x")
        }
        func rf(_ r: MarketRegime?) -> Double {
            Alloc.allocate(ideas: [i], account: 100_000, maxHeat: 0.5, regime: r).positions.first?.riskFraction ?? 0
        }
        let baseline = rf(nil)
        #expect(baseline > 0)
        #expect(rf(regime(1.25, .trendingBull)) > baseline)
        #expect(rf(regime(0.25, .crisis)) < baseline)
        let crisis = Alloc.allocate(ideas: [i], account: 100_000, maxHeat: 0.5, regime: regime(0.25, .crisis))
        #expect(crisis.caveat.contains("Sized ×0.25"))
    }

    @Test func excludesNetNegativeAfterCostSetups() {

        let crypto = idea("X-USD", price: 100, stop: 99, target: 101.5, conviction: 0.6)
        #expect(Alloc.allocate(ideas: [crypto], account: 100_000, maxHeat: 0.5).positions.isEmpty)

        let equity = idea("AAPL", price: 100, stop: 99, target: 101.5, conviction: 0.6)
        #expect(!Alloc.allocate(ideas: [equity], account: 100_000, maxHeat: 0.5).positions.isEmpty)
    }

    @Test func excludesNonBuyAndNonPositiveEVAndInvalidInputs() {
        let sell = idea("SELL", price: 100, stop: 110, target: 80, conviction: 0.9, action: .sell)
        let noEV = idea("FLAT", price: 100, stop: 99, target: 100.5, conviction: 0.0)
        #expect(Alloc.allocate(ideas: [sell, noEV], account: 10_000).positions.isEmpty)

        #expect(Alloc.allocate(ideas: [idea("X", price: 100, stop: 90, target: 130, conviction: 0.8)],
                               account: 0).positions.isEmpty)
        #expect(Alloc.allocate(ideas: [], account: 10_000).positions.isEmpty)
    }

    // MARK: - ALLOC_BACKLOG #2: suggestAdd (marginal allocation against the live book)

    @Test func suggestAddSizesAgainstAnEmptyBookAtHalfKellyCappedByHeadroom() {

        let candidate = idea("AAPL", price: 100, stop: 90, target: 130, conviction: 0.9)
        let s = Alloc.suggestAdd(idea: candidate, openTrades: [], holdings: [], candidateReturns: [],
                                 account: 10_000)!
        #expect(s.approved)
        #expect(abs(s.heatBefore) < 1e-9)
        #expect(abs(s.heatHeadroom - 0.10) < 1e-9)
        #expect(abs(s.riskFraction - 0.10) < 1e-9)
        #expect(s.shares == 100)
        #expect(abs(s.dollarsAtRisk - 1000) < 1e-9)
        #expect(s.nearestCorrelation == nil)
    }

    @Test func suggestAddIsCappedByRemainingHeatHeadroomOnANearlyFullBook() {

        let candidate = idea("AAPL", price: 100, stop: 90, target: 130, conviction: 0.9)
        let openTrades: [(shares: Double, entry: Double, stop: Double)] = [(shares: 950, entry: 100, stop: 0)]
        let s = Alloc.suggestAdd(idea: candidate, openTrades: openTrades, holdings: [], candidateReturns: [],
                                 account: 1_000_000)!
        #expect(s.approved)
        #expect(abs(s.heatBefore - 0.095) < 1e-9)
        #expect(abs(s.heatHeadroom - 0.005) < 1e-9)
        #expect(abs(s.riskFraction - 0.005) < 1e-9)
        #expect(s.shares == 500)
        #expect(abs(s.dollarsAtRisk - 5000) < 1e-9)
        #expect(s.reason.localizedCaseInsensitiveContains("headroom"))
    }

    @Test func suggestAddBlocksAHighlyCorrelatedCandidateRegardlessOfEdge() {

        let candidate = idea("ETH-USD", price: 100, stop: 90, target: 130, conviction: 0.9)
        let series = [0.01, 0.02, -0.01, 0.03, -0.02]
        let s = Alloc.suggestAdd(idea: candidate, openTrades: [], holdings: [(symbol: "BTC-USD", returns: series)],
                                 candidateReturns: series, account: 10_000)!
        #expect(!s.approved)
        #expect(s.riskFraction == 0)
        #expect(s.shares == 0)
        #expect(s.nearestCorrelation != nil && abs(s.nearestCorrelation! - 1.0) < 1e-9)
        #expect(s.reason.contains("BTC-USD"))
    }

    @Test func suggestAddReturnsNilForUndefinedRiskOrInvalidAccount() {

        let noStop = StockSageIdea(symbol: "MSFT", market: "TEST", price: 100,
                                   advice: TradeAdvice(action: .buy, conviction: 0.7, regime: .bullTrend,
                                                       rationale: [], stopPrice: nil, targetPrice: 130,
                                                       suggestedWeight: 0, caveat: "x"), spark: [])
        #expect(Alloc.suggestAdd(idea: noStop, openTrades: [], holdings: [], candidateReturns: [],
                                 account: 10_000) == nil)
        let clean = idea("AAPL", price: 100, stop: 90, target: 130, conviction: 0.9)
        #expect(Alloc.suggestAdd(idea: clean, openTrades: [], holdings: [], candidateReturns: [], account: 0) == nil)
        #expect(Alloc.suggestAdd(idea: clean, openTrades: [], holdings: [], candidateReturns: [], account: -100) == nil)
    }

    // MARK: - ALLOC_BACKLOG #5: rebalanceToEdge (EV-weighted whole-book reweight)

    private func trade(_ p: RebalancePlan, _ sym: String) -> RebalanceTrade? { p.trades.first { $0.symbol == sym } }

    @Test func rebalanceToEdgeTrimsNegativeGrowsPositiveAndCapsChurnIntoNewIdeas() {

        let aapl = idea("AAPL", price: 100, stop: 90, target: 101, conviction: 0.0)
        let msft = idea("MSFT", price: 200, stop: 180, target: 260, conviction: 1.0)
        let nvda = idea("NVDA", price: 50, stop: 45, target: 65, conviction: 0.5)
        let r = Alloc.rebalanceToEdge(holdings: [("AAPL", 4000), ("MSFT", 4000)], ideas: [aapl, msft, nvda])
        #expect(r != nil)
        guard let r else { return }
        #expect(abs(trade(r.plan, "AAPL")!.targetWeight - 0.0) < 1e-9)
        #expect(abs(trade(r.plan, "MSFT")!.targetWeight - 0.9) < 1e-9)
        #expect(abs(trade(r.plan, "NVDA")!.targetWeight - 0.1) < 1e-9)
        #expect(abs(trade(r.plan, "AAPL")!.deltaValue - (-4000)) < 1e-6)
        #expect(abs(trade(r.plan, "MSFT")!.deltaValue - 3200) < 1e-6)
        #expect(abs(trade(r.plan, "NVDA")!.deltaValue - 800) < 1e-6)
        #expect(r.excludedSymbols.isEmpty)
        #expect(r.note.contains("capped"))
    }

    @Test func rebalanceToEdgeDoesNotCapWhenNewSharesAlreadyUnderMaxHeat() {

        let aapl = idea("AAPL", price: 100, stop: 90, target: 101, conviction: 0.0)
        let msft = idea("MSFT", price: 200, stop: 180, target: 260, conviction: 1.0)
        let nvda = idea("NVDA", price: 50, stop: 45, target: 65, conviction: 0.5)
        let r = Alloc.rebalanceToEdge(holdings: [("AAPL", 4000), ("MSFT", 4000)], ideas: [aapl, msft, nvda], maxHeat: 0.50)
        #expect(r != nil)
        guard let r else { return }
        #expect(abs(trade(r.plan, "MSFT")!.targetWeight - 0.6055045871559633) < 1e-9)
        #expect(abs(trade(r.plan, "NVDA")!.targetWeight - 0.39449541284403666) < 1e-9)
        #expect(!r.note.contains("capped"))
    }

    @Test func rebalanceToEdgeIsBalancedWhenTheSoleHeldNameIsAlreadyAtTarget() {

        let only = idea("AAPL", price: 100, stop: 90, target: 140, conviction: 0.7)
        let r = Alloc.rebalanceToEdge(holdings: [("AAPL", 5000)], ideas: [only])!
        #expect(r.plan.isBalanced)
        #expect(r.plan.trades.isEmpty)
    }

    @Test func rebalanceToEdgeExcludesACorrelationBlockedNewIdeaWithANote() {

        let aaplSpark = [100.0, 102, 101, 103, 102, 104, 103, 105]
        let nvdaSpark = aaplSpark.map { $0 * 0.5 }
        let aapl = idea("AAPL", price: 100, stop: 90, target: 101, conviction: 0.0, action: .hold, spark: aaplSpark)
        let msft = idea("MSFT", price: 200, stop: 180, target: 260, conviction: 1.0)
        let nvda = idea("NVDA", price: 50, stop: 45, target: 65, conviction: 0.5, spark: nvdaSpark)
        let r = Alloc.rebalanceToEdge(holdings: [("AAPL", 4000), ("MSFT", 4000)], ideas: [aapl, msft, nvda])
        #expect(r != nil)
        guard let r else { return }
        #expect(r.excludedSymbols == ["NVDA"])
        #expect(trade(r.plan, "NVDA") == nil)
        #expect(abs(trade(r.plan, "MSFT")!.targetWeight - 1.0) < 1e-9)
        #expect(abs(trade(r.plan, "AAPL")!.targetWeight - 0.0) < 1e-9)
        #expect(r.note.contains("NVDA"))
        #expect(r.note.localizedCaseInsensitiveContains("correlation"))
    }

    @Test func rebalanceToEdgeSizesOnlyWhenNoReturnSeriesIsSupplied() {

        let aapl = idea("AAPL", price: 100, stop: 90, target: 101, conviction: 0.0, action: .hold)
        let msft = idea("MSFT", price: 200, stop: 180, target: 260, conviction: 1.0)
        let nvda = idea("NVDA", price: 50, stop: 45, target: 65, conviction: 0.5)
        let r = Alloc.rebalanceToEdge(holdings: [("AAPL", 4000), ("MSFT", 4000)], ideas: [aapl, msft, nvda])!
        #expect(r.excludedSymbols.isEmpty)
        #expect(trade(r.plan, "NVDA") != nil)
    }

    @Test func rebalanceToEdgeTrimsAHeldSymbolThatHasNoIdeaAtAll() {

        let xyz = idea("XYZ", price: 100, stop: 90, target: 160, conviction: 1.0)
        let r = Alloc.rebalanceToEdge(holdings: [("XYZ", 4000), ("GOOG", 4000)], ideas: [xyz])!
        #expect(abs(trade(r.plan, "XYZ")!.targetWeight - 1.0) < 1e-9)
        #expect(abs(trade(r.plan, "GOOG")!.targetWeight - 0.0) < 1e-9)
        #expect(trade(r.plan, "GOOG")!.deltaValue < 0)
    }

    @Test func rebalanceToEdgeReturnsNilWhenNoPositiveEdgeAnywhere() {
        let aapl = idea("AAPL", price: 100, stop: 90, target: 101, conviction: 0.0)
        let msft = idea("MSFT", price: 200, stop: 180, target: 260, conviction: 1.0, action: .sell)
        #expect(Alloc.rebalanceToEdge(holdings: [("AAPL", 4000), ("MSFT", 4000)], ideas: [aapl, msft]) == nil)
    }

    @Test func rebalanceToEdgeReturnsNilWhenNothingIsInvested() {
        let aapl = idea("AAPL", price: 100, stop: 90, target: 140, conviction: 0.7)
        #expect(Alloc.rebalanceToEdge(holdings: [], ideas: [aapl]) == nil)
        #expect(Alloc.rebalanceToEdge(holdings: [("AAPL", 0)], ideas: [aapl]) == nil)
    }

    // MARK: - 2026-07-01 adversarial-review fixes

    @Test func rebalanceToEdgeCapsConcentrationWhenEnoughFundedNamesExistToAbsorbIt() {

        let dom = idea("DOM", price: 100, stop: 90, target: 400, conviction: 1.0)
        let smalls = (1...5).map { idea("S\($0)", price: 100, stop: 95, target: 110, conviction: 0.5) }
        let r = Alloc.rebalanceToEdge(holdings: [("DOM", 1000)], ideas: [dom] + smalls, maxHeat: 1.0)!
        #expect(abs(trade(r.plan, "DOM")!.targetWeight - 0.20) < 1e-6)
        for i in 1...5 { #expect(abs(trade(r.plan, "S\(i)")!.targetWeight - 0.16) < 1e-6) }
        let sumWeights = (["DOM"] + (1...5).map { "S\($0)" }).reduce(0.0) { $0 + trade(r.plan, $1)!.targetWeight }
        #expect(abs(sumWeights - 1.0) < 1e-6)
        #expect(r.note.contains("capped at"))
        #expect(!r.note.contains("CONCENTRATION WARNING"))
    }

    @Test func rebalanceToEdgeWarnsRatherThanSilentlyFailingWhenConcentrationIsUnavoidable() {

        let only = idea("AAPL", price: 100, stop: 90, target: 140, conviction: 0.7)
        let r = Alloc.rebalanceToEdge(holdings: [("AAPL", 5000)], ideas: [only])!

        #expect(r.plan.isBalanced)
        #expect(r.plan.trades.isEmpty)
        #expect(r.note.contains("CONCENTRATION WARNING"))
        #expect(r.note.localizedCaseInsensitiveContains("too few fundable names"))
        #expect(!r.note.contains("were capped at"))
    }

    @Test func rebalanceToEdgeDeweightsAMutuallyCorrelatedCliqueOfBrandNewIdeas() {

        let baseSpark = [100.0, 102, 101, 103, 102, 104, 103, 105]
        let a = idea("AAA", price: 100, stop: 90, target: 130, conviction: 0.8, spark: baseSpark)
        let b = idea("BBB", price: 100, stop: 90, target: 130, conviction: 0.8, spark: baseSpark.map { $0 * 0.5 })
        let c = idea("CCC", price: 100, stop: 90, target: 130, conviction: 0.8, spark: baseSpark.map { $0 * 2.0 })

        let held = idea("HELD", price: 100, stop: 90, target: 101, conviction: 0.0)
        let r = Alloc.rebalanceToEdge(holdings: [("HELD", 1000)], ideas: [held, a, b, c], maxHeat: 1.0)!

        #expect(trade(r.plan, "AAA") != nil)
        #expect(trade(r.plan, "BBB") != nil)
        #expect(trade(r.plan, "CCC") != nil)
        #expect(r.excludedSymbols.isEmpty)
    }

    @Test func positionOrderIsATotalOrderOverTheDocumentedChain() {
        func pos(_ symbol: String, risk: Double, dollars: Double, notional: Double) -> AllocatedPosition {
            AllocatedPosition(symbol: symbol, riskFraction: risk, shares: 1,
                              dollarsAtRisk: dollars, notional: notional, halfKelly: 0.1, evR: 1.0)
        }
        typealias CA = StockSageCapitalAllocator

        #expect(CA.positionOrder(pos("ZZZ", risk: 0.03, dollars: 1, notional: 1), pos("AAA", risk: 0.02, dollars: 999, notional: 999)))

        #expect(CA.positionOrder(pos("AAA", risk: 0.02, dollars: 1, notional: 1), pos("BBB", risk: 0.02, dollars: 999, notional: 999)))
        #expect(CA.positionOrder(pos("BTC", risk: 0.02, dollars: 1, notional: 1), pos("btc", risk: 0.02, dollars: 999, notional: 999)))

        #expect(CA.positionOrder(pos("AAA", risk: 0.02, dollars: 995, notional: 9900), pos("AAA", risk: 0.02, dollars: 990, notional: 9950)))
        #expect(!CA.positionOrder(pos("AAA", risk: 0.02, dollars: 990, notional: 9950), pos("AAA", risk: 0.02, dollars: 995, notional: 9900)))

        #expect(CA.positionOrder(pos("AAA", risk: 0.02, dollars: 995, notional: 9950), pos("AAA", risk: 0.02, dollars: 995, notional: 9900)))

        let x = pos("AAA", risk: 0.02, dollars: 995, notional: 9950)
        #expect(!CA.positionOrder(x, x))
    }

    @Test func fxMapSizesSRAtTheStatedFractionAndNormalizesHeatToUSD() {

        let a = Alloc.allocate(ideas: [idea("AAPL", price: 100, stop: 90, target: 130, conviction: 0.5),
                                       idea("2222.SR", price: 100, stop: 90, target: 130, conviction: 0.5)],
                               account: 10_000, maxHeat: 0.50, fxRatesToUSD: ["SAR": 1.0 / 3.75])
        #expect(a.positions.count == 2)
        let sr = a.positions.first { $0.symbol == "2222.SR" }
        let us = a.positions.first { $0.symbol == "AAPL" }
        #expect(sr?.shares == 537)
        #expect(abs((sr?.dollarsAtRisk ?? 0) - 5_370) < 1e-9)
        #expect(us?.shares == 143)
        #expect(abs((us?.dollarsAtRisk ?? 0) - 1_430) < 1e-9)
        #expect(abs(a.totalHeat - 0.28620) < 1e-9)
        #expect(a.totalHeat <= a.maxHeat + 1e-9)

        let rederived = a.positions.reduce(0.0) { acc, p in
            acc + p.dollarsAtRisk * (StockSagePositionSizer.rawQuoteUnitToUSD(symbol: p.symbol,
                                                                              fxRatesToUSD: ["SAR": 1.0 / 3.75]) ?? 1)
        } / 10_000
        #expect(abs(a.totalHeat - rederived) < 1e-12)
    }

    @Test func emptyMapKeepsAllocateByteIdenticalIncludingTheOldMixedSRBehavior() {
        let ideas = [idea("AAPL", price: 100, stop: 90, target: 130, conviction: 0.5),
                     idea("2222.SR", price: 100, stop: 90, target: 130, conviction: 0.5)]
        let bare = Alloc.allocate(ideas: ideas, account: 10_000, maxHeat: 0.50)
        let empt = Alloc.allocate(ideas: ideas, account: 10_000, maxHeat: 0.50, fxRatesToUSD: [:])
        #expect(bare == empt)

        #expect(bare.positions.first { $0.symbol == "2222.SR" }?.shares == 143)
    }
}
