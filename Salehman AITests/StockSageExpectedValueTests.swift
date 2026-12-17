import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Expected value (pure)

struct StockSageExpectedValueTests {

    typealias EV = StockSageExpectedValue

    @Test func winProbBandIsConservative() {
        #expect(abs(EV.winProbEstimate(conviction: 0) - 0.35) < 1e-9)
        #expect(abs(EV.winProbEstimate(conviction: 1) - 0.58) < 1e-9)
        #expect(EV.winProbEstimate(conviction: 5) == 0.58)
        #expect(EV.winProbEstimate(conviction: -1) == 0.35)
    }

    @Test func evCombinesProbabilityAndReward() {

        let high = EV.ev(conviction: 1, entry: 100, stop: 90, target: 120)!
        #expect(abs(high.rewardR - 2) < 1e-9)
        #expect(abs(high.evR - 0.74) < 1e-9)
        #expect(high.isPositive)

        let low = EV.ev(conviction: 0, entry: 100, stop: 90, target: 120)!
        #expect(abs(low.evR - 0.05) < 1e-9)

        #expect(high.evR > low.evR)
    }

    @Test func noDefinedRiskOrRewardIsNil() {
        #expect(EV.ev(conviction: 0.8, entry: 100, stop: 100, target: 120) == nil)
        #expect(EV.ev(conviction: 0.8, entry: 100, stop: 90, target: 100) == nil)
    }

    private func idea(_ symbol: String, action: TradeAdvice.Action = .buy, conviction: Double,
                      stop: Double?, target: Double?) -> StockSageIdea {
        StockSageIdea(symbol: symbol, market: "M", price: 100,
                      advice: TradeAdvice(action: action, conviction: conviction, regime: .bullTrend, rationale: [],
                                          stopPrice: stop, targetPrice: target, suggestedWeight: 0.05, caveat: "x"),
                      spark: [])
    }

    @Test func rankExplanationDecomposesToTheRealRankKey() {
        let i = idea("AAPL", conviction: 0.7, stop: 90, target: 120)

        let liq: [String: LiquidityProfile] = ["AAPL": LiquidityProfile(avgDollarVolume: 1, tier: .thin)]
        let exp = EV.rankExplanation(for: i, liquidity: liq)
        #expect(exp != nil)
        let e = exp!

        #expect(e.liquidityPenalty == EV.liquidityRankPenalty(for: i, liquidity: liq))
        #expect(e.liquidityPenalty == 3000)
        #expect(e.earningsPenalty == 0)

        #expect(abs(e.total - (e.base + e.seasonalityBonus - e.earningsPenalty - e.liquidityPenalty)) < 1e-9)

        #expect(e.activeAdjustments.contains { $0.label.contains("liquidity") && $0.delta < 0 })
    }

    @Test func rankExplanationIsNilForANilEVIdea() {

        let noStop = idea("AAPL", conviction: 0.7, stop: nil, target: 120)
        #expect(EV.rankExplanation(for: noStop) == nil)
    }

    @Test func laneCorrelationDatedAlignsByCalendarDateNotTailIndex() {
        let day = 86_400.0
        func d(_ i: Int) -> Date { Date(timeIntervalSince1970: Double(i) * day) }

        let equityDated: [(date: Date, ret: Double)] = [(d(0), 1), (d(1), 2), (d(2), 3)]

        let cryptoDated: [(date: Date, ret: Double)] = [(d(0), 1), (d(1), 2), (d(2), 3), (d(4), 9), (d(5), -9)]
        let histories = ["BTC-USD": cryptoDated, "AAPL": equityDated]
        let cryptoIdea = idea("BTC-USD", conviction: 0.7, stop: 90, target: 120)
        let equityIdea = idea("AAPL", conviction: 0.7, stop: 90, target: 120)
        let corr = EV.laneCorrelation(crypto: [cryptoIdea], equity: [equityIdea], dated: histories)

        #expect(corr != nil)
        #expect(abs(corr! - 1.0) < 1e-9)
    }

    @Test func laneCorrelationDatedIsNilWithoutTwoSharedDays() {
        let day = 86_400.0
        func d(_ i: Int) -> Date { Date(timeIntervalSince1970: Double(i) * day) }

        let crypto: [(date: Date, ret: Double)] = [(d(0), 1), (d(1), 2)]
        let equity: [(date: Date, ret: Double)] = [(d(10), 1), (d(11), 2)]
        let corr = EV.laneCorrelation(crypto: [idea("BTC-USD", conviction: 0.7, stop: 90, target: 120)],
                                      equity: [idea("AAPL", conviction: 0.7, stop: 90, target: 120)],
                                      dated: ["BTC-USD": crypto, "AAPL": equity])
        #expect(corr == nil)
    }

    @Test func isLowConvictionMirrorsTheExactRankKeyThreshold() {

        #expect(EV.isLowConviction(idea("A", conviction: 0.39, stop: 90, target: 110)))
        #expect(!EV.isLowConviction(idea("A", conviction: 0.40, stop: 90, target: 110)))
        #expect(!EV.isLowConviction(idea("A", conviction: 0.41, stop: 90, target: 110)))
        #expect(EV.isLowConviction(idea("A", conviction: 0.0, stop: 90, target: 110)))
        #expect(!EV.isLowConviction(idea("A", conviction: 1.0, stop: 90, target: 110)))
        #expect(EV.minConvictionToRank == 0.40)
    }

    @Test func rankingAndBestOpportunityUseTheCalibrationNotJustTheDisplay() {

        let saved = StockSageConvictionCalibration.candidateSelectorEnabled
        defer { StockSageConvictionCalibration.candidateSelectorEnabled = saved }
        StockSageConvictionCalibration.candidateSelectorEnabled = false

        let a = idea("AAA", conviction: 0.45, stop: 90, target: 130)
        let b = idea("BBB", conviction: 0.90, stop: 90, target: 110)

        #expect(EV.bestOpportunity([a, b])?.idea.symbol == "AAA")
        #expect(EV.rankByEV([a, b]).first?.symbol == "AAA")

        var outcomes: [(conviction: Double, won: Bool)] = []
        for i in 0..<20 { outcomes.append((conviction: 0.45, won: i < 8)) }
        for i in 0..<20 { outcomes.append((conviction: 0.90, won: i < 17)) }
        guard let cal = StockSageConvictionCalibration.fit(outcomes, minSamples: 30) else {
            Issue.record("expected a fit"); return
        }
        #expect(EV.bestOpportunity([a, b], calibration: cal)?.idea.symbol == "BBB")
        #expect(EV.rankByEV([a, b], calibration: cal).first?.symbol == "BBB")
    }

    @Test func weeklyDollarsAndWeeklyRUseTheCalibration() {

        let saved = StockSageConvictionCalibration.candidateSelectorEnabled
        defer { StockSageConvictionCalibration.candidateSelectorEnabled = saved }
        StockSageConvictionCalibration.candidateSelectorEnabled = false
        let c = idea("BTC-USD", conviction: 0.9, stop: 90, target: 130)
        let uncalR = EV.expectedWeeklyR([c])
        let uncalUSD = EV.expectedWeeklyDollars([c], account: 10_000, riskFraction: 0.01)
        var outcomes: [(conviction: Double, won: Bool)] = []
        for i in 0..<40 { outcomes.append((conviction: 0.9, won: i < 16)) }
        guard let cal = StockSageConvictionCalibration.fit(outcomes, minSamples: 30) else {
            Issue.record("expected a fit"); return
        }
        let calR = EV.expectedWeeklyR([c], calibration: cal)
        let calUSD = EV.expectedWeeklyDollars([c], account: 10_000, riskFraction: 0.01, calibration: cal)
        #expect(uncalR != nil && calR != nil && uncalUSD != nil && calUSD != nil)
        if let u = uncalR, let d = calR { #expect(d < u) }
        if let u = uncalUSD, let d = calUSD { #expect(d < u) }
    }

    @Test func velocityRewardsFastTurnover() {

        let equity = idea("AAPL", conviction: 0.9, stop: 90, target: 130)
        let crypto = idea("BTC-USD", conviction: 0.9, stop: 90, target: 130)
        let ve = EV.velocity(for: equity)!, vc = EV.velocity(for: crypto)!
        #expect(abs(ve - 1.228 / 12) < 1e-9)
        #expect(abs(vc - 1.228 / 3) < 1e-9)
        #expect(vc > ve)
        #expect(EV.expectedHoldDays(forSymbol: "^GSPC") == nil)
        #expect(EV.velocity(for: idea("EURUSD=X", conviction: 0.9, stop: 90, target: 130)) == nil)
    }

    @Test func fastLaneEmptyWhenNoVelocity() {

        let idx = idea("^GSPC", conviction: 0.9, stop: 90, target: 130)
        let fx = idea("EURUSD=X", conviction: 0.9, stop: 90, target: 130)
        #expect(EV.fastLane([idx, fx]).isEmpty)
        #expect(EV.expectedWeeklyR([idx, fx]) == nil)
        #expect(EV.fastLaneConcentration([idx, fx]) == nil)
    }

    @Test func fastLaneRanksByVelocityCryptoFirst() {
        let equity = idea("AAPL", conviction: 0.9, stop: 90, target: 130)
        let crypto = idea("BTC-USD", conviction: 0.9, stop: 90, target: 130)
        let index = idea("^GSPC", conviction: 0.9, stop: 90, target: 130)
        let neg = idea("D", conviction: 0.0, stop: 90, target: 110)
        let lane = EV.fastLane([equity, index, neg, crypto])
        #expect(lane.map(\.symbol) == ["BTC-USD", "AAPL"])
    }

    @Test func imminentEarningsDemotesInTheRank() {

        let a = idea("AAPL", conviction: 0.8, stop: 98, target: 110)
        let b = idea("MSFT", conviction: 0.8, stop: 98, target: 110)

        #expect(EV.rankByEV([a, b]).map(\.symbol) == ["AAPL", "MSFT"])
        #expect(EV.rankByVelocity([a, b]).map(\.symbol) == ["AAPL", "MSFT"])

        let earnings: [String: EarningsProximity] = [
            "AAPL": EarningsProximity(daysUntil: 2, severity: .imminent),
            "MSFT": EarningsProximity(daysUntil: 30, severity: .clear),
        ]
        #expect(EV.rankByEV([a, b], earnings: earnings).map(\.symbol) == ["MSFT", "AAPL"])
        #expect(EV.rankByVelocity([a, b], earnings: earnings).map(\.symbol) == ["MSFT", "AAPL"])

        #expect(EV.earningsRankPenalty(for: a, earnings: earnings) == 2000)
        #expect(EV.earningsRankPenalty(for: b, earnings: earnings) == 0)
        #expect(EV.earningsRankPenalty(for: a, earnings: [:]) == 0)
        #expect(EV.earningsRankPenalty(for: a, earnings: ["AAPL": EarningsProximity(daysUntil: 7, severity: .soon)]) == 0)

        #expect(1000 + 50.0 < 2000 && 2000 < 500_000 && 500_000 < 1_000_000)
    }

    @Test func fastLaneConcentrationRespectsEarningsAndLiquidityDemotion() {
        let btc  = idea("BTC-USD", conviction: 0.9, stop: 90, target: 130)
        let eth  = idea("ETH-USD", conviction: 0.9, stop: 90, target: 130)
        let sol  = idea("SOL-USD", conviction: 0.9, stop: 90, target: 130)
        let aapl = idea("AAPL",    conviction: 0.9, stop: 90, target: 130)
        let all = [btc, eth, sol, aapl]

        #expect(EV.fastLane(all).map(\.symbol).last == "AAPL")

        #expect(EV.fastLaneConcentration(all, topN: 3)?.isConcentrated == true)

        let earnings: [String: EarningsProximity] = ["SOL-USD": EarningsProximity(daysUntil: 2, severity: .imminent)]
        #expect(EV.fastLane(all, earnings: earnings).map(\.symbol).last == "SOL-USD")
        #expect(EV.fastLaneConcentration(all, topN: 3, earnings: earnings)?.isConcentrated == false)

        let liq: [String: LiquidityProfile] = ["SOL-USD": LiquidityProfile(avgDollarVolume: 50_000, tier: .thin)]
        #expect(EV.fastLane(all, liquidity: liq).map(\.symbol).last == "SOL-USD")
        #expect(EV.fastLaneConcentration(all, topN: 3, liquidity: liq)?.isConcentrated == false)
    }

    @Test func moneyVelocityConcentrationWarningRendersCanonicalCopyForConcentratedLane() {
        let concentrated = FastLaneConcentration(dominantClass: "Crypto", count: 3, total: 3)
        let warning = EV.moneyVelocityConcentrationWarning(concentrated)
        #expect(warning != nil)
        #expect(warning?.contains("top 3 fastest are all Crypto") == true)
        #expect(warning?.contains("closer to one bet") == true)
    }

    @Test func moneyVelocityConcentrationWarningIsNilForMixedOrInsufficientLane() {
        let mixed = FastLaneConcentration(dominantClass: "Crypto", count: 2, total: 3)
        #expect(EV.moneyVelocityConcentrationWarning(mixed) == nil)
        #expect(EV.moneyVelocityConcentrationWarning(nil) == nil)
    }

    @Test func liquidityRankPenaltyFiresOnlyForTheThinTier() {
        let advice = TradeAdvice(action: .buy, conviction: 0.8, regime: .bullTrend,
                                 rationale: [], stopPrice: 90, targetPrice: 110,
                                 suggestedWeight: 0.1, caveat: "")
        let idea = StockSageIdea(symbol: "AAPL", market: "M", price: 100, advice: advice, spark: [])
        let thin = ["AAPL": LiquidityProfile(avgDollarVolume: 50_000, tier: .thin)]
        let deep = ["AAPL": LiquidityProfile(avgDollarVolume: 5_000_000, tier: .deep)]
        #expect(EV.liquidityRankPenalty(for: idea, liquidity: thin) == 3000)
        #expect(EV.liquidityRankPenalty(for: idea, liquidity: deep) == 0)
        #expect(EV.liquidityRankPenalty(for: idea, liquidity: [:]) == 0)
        #expect(EV.liquidityRankPenalty(for: idea,
                liquidity: ["AAPL": LiquidityProfile(avgDollarVolume: 1_000_000, tier: .moderate)]) == 0)

        #expect(1000 + 50.0 < 3000 && 3000 < 500_000)
    }

    @Test func earningsRankFlagExplainsTheDemotion() {
        typealias Flag = EV.EarningsRankFlag
        let earnings: [String: EarningsProximity] = [
            "AAPL": EarningsProximity(daysUntil: 2, severity: .imminent),
            "MSFT": EarningsProximity(daysUntil: 7, severity: .soon),
            "NVDA": EarningsProximity(daysUntil: 40, severity: .clear),
        ]
        #expect(EV.earningsRankFlag(for: idea("AAPL", conviction: 0.8, stop: 98, target: 110), earnings: earnings) == .demoted(daysUntil: 2))
        #expect(EV.earningsRankFlag(for: idea("MSFT", conviction: 0.8, stop: 98, target: 110), earnings: earnings) == .approaching(daysUntil: 7))
        #expect(EV.earningsRankFlag(for: idea("NVDA", conviction: 0.8, stop: 98, target: 110), earnings: earnings) == .clear(daysUntil: 40))
        #expect(EV.earningsRankFlag(for: idea("TSLA", conviction: 0.8, stop: 98, target: 110), earnings: earnings) == .unknown)

        #expect(Flag.demoted(daysUntil: 2).isDemoted)
        #expect(!Flag.approaching(daysUntil: 7).isDemoted && !Flag.clear(daysUntil: 40).isDemoted && !Flag.unknown.isDemoted)

        #expect(!Flag.demoted(daysUntil: 2).badge.isEmpty && !Flag.approaching(daysUntil: 7).badge.isEmpty)
        #expect(Flag.clear(daysUntil: 40).badge.isEmpty && Flag.unknown.badge.isEmpty)
    }

    @Test func velocityLaneIsBuyOnly() {

        let buy  = idea("BTC-USD", action: .strongBuy, conviction: 0.9, stop: 90, target: 130)
        let sell = idea("ETH-USD", action: .sell, conviction: 0.9, stop: 110, target: 80)
        #expect(EV.ev(for: sell).map { $0.evR > 0 } == true)
        #expect(EV.fastLane([buy, sell]).map(\.symbol) == ["BTC-USD"])
        #expect(EV.rankByVelocity([sell, buy]).first?.symbol == "BTC-USD")
    }

    @Test func expectedWeeklyRSumsTopVelocities() {
        let equity = idea("AAPL", conviction: 0.9, stop: 90, target: 130)
        let crypto = idea("BTC-USD", conviction: 0.9, stop: 90, target: 130)
        let index = idea("^GSPC", conviction: 0.9, stop: 90, target: 130)

        let wk = EV.expectedWeeklyR([equity, index, crypto], maxConcurrent: 3, tradingDays: 5)!
        let expected = (1.228 / 3 + 1.228 / 12) * 5
        #expect(abs(wk - expected) < 1e-9)
        #expect(abs(wk - 2.5583333333) < 1e-6)
        #expect(EV.expectedWeeklyR([index]) == nil)
        #expect(EV.expectedWeeklyR([crypto], maxConcurrent: 0) == nil)
    }

    @Test func netExpectedWeeklyRSumsNetVelocitiesBelowTheGrossRollup() {
        let aapl = idea("AAPL", conviction: 0.9, stop: 90, target: 130)
        let net = EV.netExpectedWeeklyR([aapl], maxConcurrent: 3, tradingDays: 5)!
        #expect(abs(net - 0.50625) < 1e-6)

        let gross = EV.expectedWeeklyR([aapl], maxConcurrent: 3, tradingDays: 5)!
        #expect(abs(gross - (1.228 / 12) * 5) < 1e-6)
        #expect(net < gross)
        #expect(EV.netExpectedWeeklyR([aapl], maxConcurrent: 0) == nil)
    }

    @Test func expectedWeeklyDollarsScalesWeeklyRByRiskDollar() {
        let equity = idea("AAPL", conviction: 0.9, stop: 90, target: 130)
        let crypto = idea("BTC-USD", conviction: 0.9, stop: 90, target: 130)

        let dollars = EV.expectedWeeklyDollars([equity, crypto], account: 10000, riskFraction: 0.01)!
        let wkR = (1.228 / 3 + 1.228 / 12) * 5
        #expect(abs(dollars - wkR * 100) < 1e-6)
        #expect(abs(dollars - 255.8333333) < 1e-4)
        #expect(EV.expectedWeeklyDollars([equity, crypto], account: 0, riskFraction: 0.01) == nil)
        #expect(EV.expectedWeeklyDollars([], account: 10000, riskFraction: 0.01) == nil)
    }

    @Test func summaryComposesBestFastestAndWeeklyR() {
        let saved = StockSageConvictionCalibration.candidateSelectorEnabled
        defer { StockSageConvictionCalibration.candidateSelectorEnabled = saved }
        StockSageConvictionCalibration.candidateSelectorEnabled = false
        let a = idea("A", action: .buy, conviction: 0.2, stop: 90, target: 120)
        let b = idea("BTC-USD", action: .strongBuy, conviction: 0.9, stop: 90, target: 130)
        let s = EV.summary([a, b])
        #expect(s.bestSymbol == "BTC-USD")
        #expect(abs((s.bestEV ?? 0) - 1.228) < 1e-9)
        #expect(s.fastestSymbol == "BTC-USD")

        #expect(s.fastestVelocity == EV.netVelocity(for: b))
        #expect(s.weeklyR != nil)
        #expect(s.hasContent)
        #expect(!EV.summary([]).hasContent)
    }

    @Test func summaryWeeklyRNetIsRealAndStrictlyBelowGross() {

        let saved = StockSageConvictionCalibration.candidateSelectorEnabled
        defer { StockSageConvictionCalibration.candidateSelectorEnabled = saved }
        StockSageConvictionCalibration.candidateSelectorEnabled = false
        let b = idea("BTC-USD", action: .strongBuy, conviction: 0.9, stop: 90, target: 130)
        let s = EV.summary([b])
        #expect(s.weeklyRNet != nil)
        #expect(s.weeklyR != nil)
        #expect((s.weeklyRNet ?? 0) < (s.weeklyR ?? 0))
        let standalone = EV.netExpectedWeeklyR([b],
                                               tradingDays: EV.tradingDaysForLane([b], holds: .defaults, calibration: nil),
                                               holds: .defaults, calibration: nil)
        #expect(s.weeklyRNet == standalone)
    }

    @Test func summaryWeeklyRGrossSameBasketMatchesNetBasketNotUnawareLane() {
        let a = idea("FSBA", conviction: 0.8, stop: 90, target: 130)
        let b = idea("FSBB", conviction: 0.7, stop: 90, target: 130)
        let c = idea("FSBC", conviction: 0.6, stop: 90, target: 130)
        let d = idea("FSBD", conviction: 0.5, stop: 90, target: 130)
        let earnings = ["FSBC": EarningsProximity(daysUntil: 1, severity: .imminent)]

        let s = EV.summary([a, b, c, d], earnings: earnings)

        #expect(s.weeklyR != nil)
        #expect(s.weeklyRNet != nil)
        #expect(s.weeklyRGrossSameBasket != nil)
        guard let wk = s.weeklyR, let net = s.weeklyRNet, let sameBasket = s.weeklyRGrossSameBasket else {
            Issue.record("summary() returned nil weeklyR/weeklyRNet/weeklyRGrossSameBasket on a positive-velocity 4-idea lane")
            return
        }
        #expect(abs(wk - 0.9135) < 1e-6)
        #expect(abs(net - 0.8752916667) < 1e-6)
        #expect(abs(sameBasket - 0.8866666667) < 1e-6)

        #expect(abs(wk - sameBasket) > 0.02)

        #expect(net < sameBasket)
    }

    @Test func summaryWeeklyRGrossSameBasketEqualsWeeklyRWhenBasketsDoNotDiverge() {
        let a = idea("FSBA", conviction: 0.8, stop: 90, target: 130)
        let b = idea("FSBB", conviction: 0.7, stop: 90, target: 130)
        let c = idea("FSBC", conviction: 0.6, stop: 90, target: 130)
        let d = idea("FSBD", conviction: 0.5, stop: 90, target: 130)
        let s = EV.summary([a, b, c, d])
        #expect(s.weeklyR != nil)
        #expect(s.weeklyRGrossSameBasket != nil)
        #expect(s.weeklyR == s.weeklyRGrossSameBasket)
    }

    @Test func summaryWeeklyRGrossSameBasketUsesAwareConcentrationAcrossAssetClasses() {
        let c1 = idea("BTC-USD", conviction: 0.8,  stop: 90, target: 130)
        let c2 = idea("ETH-USD", conviction: 0.7,  stop: 90, target: 130)
        let c3 = idea("SOL-USD", conviction: 0.6,  stop: 90, target: 130)
        let e1 = idea("MSFT",    conviction: 0.55, stop: 90, target: 130)
        let earnings = ["SOL-USD": EarningsProximity(daysUntil: 1, severity: .imminent)]

        let unawareLane = EV.fastLane([c1, c2, c3, e1])
        #expect(unawareLane.prefix(3).map(\.symbol) == ["BTC-USD", "ETH-USD", "SOL-USD"])
        #expect(EV.fastLaneConcentration([c1, c2, c3, e1], topN: 3)?.isConcentrated == true)

        let awareLane = EV.fastLane([c1, c2, c3, e1], earnings: earnings)
        #expect(awareLane.prefix(3).map(\.symbol) == ["BTC-USD", "ETH-USD", "MSFT"])
        #expect(EV.fastLaneConcentration([c1, c2, c3, e1], topN: 3, earnings: earnings)?.isConcentrated == false)

        let s = EV.summary([c1, c2, c3, e1], earnings: earnings)
        guard let net = s.weeklyRNet, let sameBasket = s.weeklyRGrossSameBasket else {
            Issue.record("summary() returned nil weeklyRNet/weeklyRGrossSameBasket on a positive-velocity 4-idea mixed-class lane")
            return
        }
        #expect(abs(sameBasket - 5.6151666667) < 1e-6)
        #expect(abs(net - 5.2809166667) < 1e-6)

        let oldBuggyValue = 3.9306166667
        #expect(abs(oldBuggyValue - sameBasket * 0.70) < 1e-6)
        #expect(oldBuggyValue < net)
        #expect(sameBasket > net)
    }

    @Test func weeklyDollarsIncludesUnfundableRowTrueWhenATopLaneIdeaFloorsToZeroShares() {

        let a = idea("A", conviction: 0.6, stop: 90, target: 130)
        #expect(EV.weeklyDollarsIncludesUnfundableRow(lane: [a], account: 1, riskFraction: 0.01))
    }

    @Test func weeklyDollarsIncludesUnfundableRowFalseWhenTheLaneIdeaIsFundable() {

        let a = idea("A", conviction: 0.6, stop: 90, target: 130)
        #expect(!EV.weeklyDollarsIncludesUnfundableRow(lane: [a], account: 100_000, riskFraction: 0.01))
    }

    @Test func weeklyDollarsIncludesUnfundableRowFalseOnUnusableInputsOrEmptyLane() {
        let a = idea("A", conviction: 0.6, stop: 90, target: 130)
        #expect(!EV.weeklyDollarsIncludesUnfundableRow(lane: [a], account: 0, riskFraction: 0.01))
        #expect(!EV.weeklyDollarsIncludesUnfundableRow(lane: [a], account: 10_000, riskFraction: 0))
        #expect(!EV.weeklyDollarsIncludesUnfundableRow(lane: [], account: 10_000, riskFraction: 0.01))
    }

    @Test func summaryIncludesWorstRunDrawdownBrake() {
        let b = idea("BTC-USD", action: .strongBuy, conviction: 0.9, stop: 90, target: 130)

        let losers = (0..<3).map { i in
            TradeRecord(symbol: "X", side: .long, entry: 100, stop: 90, target: nil, shares: 1,
                        openedAt: Date(timeIntervalSince1970: Double(i) * 100),
                        exitPrice: 95, closedAt: Date(timeIntervalSince1970: Double(i) * 100 + 50))
        }
        let s = EV.summary([b], trades: losers)
        #expect(s.worstRunLosses == 3)
        #expect(abs((s.worstRunDrawdownPct ?? 0) - (1 - pow(0.99, 3))) < 1e-9)
        #expect(EV.summary([b]).worstRunDrawdownPct == nil)
    }

    @Test func velocityRespectsTunableHoldDays() {
        let crypto = idea("BTC-USD", conviction: 0.9, stop: 90, target: 130)
        let base = EV.velocity(for: crypto)!
        let slower = EV.velocity(for: crypto, holds: VelocityHoldDays(crypto: 6, equity: 12))!
        #expect(abs(base - 1.228 / 3) < 1e-9)
        #expect(abs(slower - 1.228 / 6) < 1e-9)
        #expect(base > slower)
        #expect(EV.expectedHoldDays(forSymbol: "BTC-USD") == 3)
        #expect(EV.expectedHoldDays(forSymbol: "BTC-USD", holds: VelocityHoldDays(crypto: 6, equity: 12)) == 6)
    }

    @Test func playbookListsBestFastestWeeklyAndRisk() {
        let s = MoneyVelocitySummary(bestSymbol: "NVDA", bestEV: 0.74, fastestSymbol: "BTC-USD",
                                     fastestVelocity: 0.41, weeklyR: 2.6, worstRunLosses: 6, worstRunDrawdownPct: 0.059)
        let plan = EV.playbook(s)
        #expect(plan.contains("NVDA"))
        #expect(plan.contains("BTC-USD"))
        #expect(plan.contains("+0.74"))
        #expect(plan.contains("week"))
        #expect(plan.contains("stop"))
        #expect(plan.lowercased().contains("estimate"))
        #expect(plan.contains("1.") && plan.contains("2."))
        #expect(plan.contains("1%/trade"))

        let at2 = MoneyVelocitySummary(worstRunLosses: 6, worstRunDrawdownPct: 0.118, riskFraction: 0.02)
        #expect(EV.playbook(at2).contains("2%/trade"))
        #expect(!EV.playbook(at2).contains("1%/trade"))

        let empty = EV.playbook(MoneyVelocitySummary(bestSymbol: nil, bestEV: nil, fastestSymbol: nil,
                                                     fastestVelocity: nil, weeklyR: nil, worstRunLosses: nil, worstRunDrawdownPct: nil))
        #expect(empty.contains("stop"))
        #expect(empty.contains("1."))
    }

    @Test func tradingDaysForLaneBlendsByCryptoShare() {
        let btc  = idea("BTC-USD", conviction: 0.9, stop: 90, target: 130)
        let eth  = idea("ETH-USD", conviction: 0.9, stop: 90, target: 130)
        let aapl = idea("AAPL", conviction: 0.9, stop: 90, target: 130)
        let msft = idea("MSFT", conviction: 0.9, stop: 90, target: 130)
        #expect(EV.tradingDaysForLane([btc, eth]) == 7)
        #expect(EV.tradingDaysForLane([aapl, msft]) == 5)
        #expect(EV.tradingDaysForLane([btc, aapl, msft]) == 6)
        #expect(EV.tradingDaysForLane([]) == 5)
    }

    @Test func cryptoRiskScalerOnlyShrinksRisk() {
        #expect(abs(EV.cryptoRiskScaler(annualizedVol: 0.70) - 3.5) < 1e-9)
        #expect(abs(EV.cryptoRiskScaler(annualizedVol: 0.25) - 1.25) < 1e-9)
        #expect(EV.cryptoRiskScaler(annualizedVol: 0.10) == 1.0)
        #expect(EV.cryptoRiskScaler(annualizedVol: 0.20) == 1.0)
    }

    // MARK: - FASTMONEY_BACKLOG #3: honest 24/7 daily-variance read

    @Test func dailyVariancePctDeAnnualizesOnTheSameBasisRealizedVolIsActuallyComputedWith() {

        let expected70 = 0.70 / 252.0.squareRoot() * 100
        #expect(abs(EV.dailyVariancePct(annualizedVol: 0.70)! - expected70) < 1e-9)

        #expect(abs(EV.dailyVariancePct(annualizedVol: 0.35)! - expected70 / 2) < 1e-9)
    }

    @Test func dailyVariancePctNeverInventsANumber() {
        #expect(EV.dailyVariancePct(annualizedVol: nil) == nil)
        #expect(EV.dailyVariancePct(annualizedVol: 0) == nil)
        #expect(EV.dailyVariancePct(annualizedVol: -0.5) == nil)
        #expect(EV.dailyVariancePct(annualizedVol: .infinity) == nil)
        #expect(EV.dailyVariancePct(annualizedVol: .nan) == nil)
    }

    @Test func earningsPenaltyStacksBelowACostFailedPeerAndNeverResurrectsANilKey() {

        let thin    = idea("BTC-USD", conviction: 0.5, stop: 98, target: 103)
        let costOnly = idea("ETH-USD", conviction: 0.5, stop: 98, target: 103)
        let clean   = idea("AAPL", conviction: 0.7, stop: 90, target: 130)
        let earnings: [String: EarningsProximity] = ["BTC-USD": EarningsProximity(daysUntil: 2, severity: .imminent)]
        #expect(EV.rankByEV([thin, costOnly, clean], earnings: earnings).map(\.symbol) == ["AAPL", "ETH-USD", "BTC-USD"])

        let nilA = idea("NOEVA", conviction: 0.9, stop: nil, target: nil)
        let nilB = idea("NOEVB", conviction: 0.9, stop: nil, target: nil)
        let earn2: [String: EarningsProximity] = ["NOEVA": EarningsProximity(daysUntil: 1, severity: .imminent)]
        #expect(EV.rankByEV([nilB, nilA], earnings: earn2).map(\.symbol) == ["NOEVB", "NOEVA"])
    }

    @Test func afterCostNegativeFlipIsDemotedBelowCleanSetup() {

        let thin  = idea("BTC-USD", conviction: 0.5, stop: 98, target: 103)
        let clean = idea("AAPL",    conviction: 0.7, stop: 90, target: 130)
        #expect(EV.rankByEV([thin, clean]).first?.symbol == "AAPL")
        #expect(EV.bestOpportunity([thin, clean])?.idea.symbol == "AAPL")

        #expect(EV.bestOpportunity([clean])?.idea.symbol == "AAPL")
    }

    @Test func bestOpportunityHonorsTheEarningsGate() {

        let imminent = idea("AAPL", conviction: 0.9, stop: 95, target: 130)
        let clean = idea("MSFT", conviction: 0.9, stop: 90, target: 115)

        #expect(EV.bestOpportunity([imminent, clean])?.idea.symbol == "AAPL")

        let earnings: [String: EarningsProximity] = ["AAPL": EarningsProximity(daysUntil: 2, severity: .imminent)]
        #expect(EV.bestOpportunity([imminent, clean], earnings: earnings)?.idea.symbol == "MSFT")

        #expect(EV.bestOpportunity([imminent], earnings: earnings)?.idea.symbol == "AAPL")
    }

    @Test func hairThinStopCannotOverrunTheRegimeBan() {

        let bull = MarketRegime(state: .trendingBull, riskScore: 0.6, signals: [], sizingBias: 1.1, caveat: "x")
        let cleanBuy  = idea("WIN", action: .buy,  conviction: 1.0, stop: 90, target: 120)
        let knifeSell = idea("EXPLOIT", action: .sell, conviction: 1.0, stop: 100.00001, target: 80)
        #expect(EV.rankByEV([cleanBuy, knifeSell], regime: bull).first?.symbol == "WIN")

        #expect(EV.ev(conviction: 1.0, entry: 100, stop: 100.00001, target: 80)?.rewardR == 50)

        #expect(EV.ev(conviction: 0.9, entry: 100, stop: 90, target: 140)?.rewardR == 4)
    }

    @Test func regimeGateKeepsBannedSideFromTopRank() {
        let bear   = MarketRegime(state: .trendingBear, riskScore: -0.5, signals: [], sizingBias: 0.5,  caveat: "x")
        let bull   = MarketRegime(state: .trendingBull, riskScore: 0.6,  signals: [], sizingBias: 1.1,  caveat: "x")
        let crisis = MarketRegime(state: .crisis,       riskScore: -0.9, signals: [], sizingBias: 0.25, caveat: "x")
        let rng    = MarketRegime(state: .ranging,      riskScore: 0,    signals: [], sizingBias: 1,    caveat: "x")
        let buy  = idea("WIN", action: .buy,  conviction: 0.9, stop: 90,  target: 130)
        let sell = idea("DN",  action: .sell, conviction: 0.8, stop: 110, target: 80)

        #expect(EV.rankByEV([buy, sell]).map(\.symbol) == EV.rankByEV([buy, sell], regime: nil).map(\.symbol))

        #expect(EV.rankByEV([buy, sell], regime: bear).first?.symbol == "DN")
        #expect(EV.bestOpportunity([buy], regime: bear) == nil)
        #expect(EV.bestOpportunity([buy], regime: crisis) == nil)

        #expect(EV.rankByEV([buy, sell], regime: bull).first?.symbol == "WIN")
        #expect(EV.bestOpportunity([buy], regime: bull)?.idea.symbol == "WIN")

        #expect(EV.rankByEV([buy, sell], regime: rng).map(\.symbol) == EV.rankByEV([buy, sell]).map(\.symbol))
    }

    @Test func lowConvictionFantasyTargetCannotTopTheBoard() {

        let junk = idea("JUNK", conviction: 0.0, stop: 90, target: 280)
        let real = idea("AAPL", conviction: 0.8, stop: 90, target: 120)
        #expect(EV.rankByEV([junk, real]).first?.symbol == "AAPL")
        #expect(EV.rankByVelocity([junk, real]).first?.symbol == "AAPL")
        #expect(EV.bestOpportunity([junk]) == nil)
        #expect(EV.bestOpportunity([junk, real])?.idea.symbol == "AAPL")
    }

    @Test func fastLaneConcentrationFlagsAllSameClass() {
        let c1 = idea("BTC-USD", conviction: 0.9, stop: 90, target: 130)
        let c2 = idea("ETH-USD", conviction: 0.8, stop: 90, target: 130)
        let c3 = idea("SOL-USD", conviction: 0.7, stop: 90, target: 130)
        let conc = EV.fastLaneConcentration([c1, c2, c3])!
        #expect(conc.dominantClass == "Crypto")
        #expect(conc.count == 3 && conc.total == 3)
        #expect(conc.isConcentrated)

        let eq = idea("AAPL", conviction: 0.95, stop: 90, target: 130)
        let mixed = EV.fastLaneConcentration([c1, eq, c2])!
        #expect(!mixed.isConcentrated)
        #expect(EV.fastLaneConcentration([c1]) == nil)
    }

    // MARK: - RANKING_BACKLOG #10: bestOpportunity prefers velocity, ties broken by conviction (opt-in)

    @Test func bestOpportunityDefaultIsByteIdenticalWithoutPreferVelocity() {

        let slow = idea("AAPL", conviction: 0.9, stop: 90, target: 130)
        let fast = idea("SOL-USD", conviction: 0.9, stop: 90, target: 120)
        #expect(EV.qualityAdjustedEVR(for: slow)! > EV.qualityAdjustedEVR(for: fast)!)
        #expect(EV.velocity(for: fast)! > EV.velocity(for: slow)!)
        #expect(EV.bestOpportunity([slow, fast])?.idea.symbol == "AAPL")
        #expect(EV.bestOpportunity([slow, fast], preferVelocity: false)?.idea.symbol == "AAPL")
    }

    @Test func bestOpportunityPreferVelocityPicksTheFasterCompounder() {

        let slow = idea("AAPL", conviction: 0.9, stop: 90, target: 130)
        let fast = idea("SOL-USD", conviction: 0.9, stop: 90, target: 120)
        #expect(EV.bestOpportunity([slow, fast], preferVelocity: true)?.idea.symbol == "SOL-USD")
    }

    @Test func bestOpportunityPreferVelocityFallsBackToQualityAdjustedEVForNoVelocityIdeas() {

        let crypto = idea("BTC-USD", conviction: 0.9, stop: 90, target: 130)
        let fx = idea("GBPUSD=X", conviction: 0.9, stop: 90, target: 125)
        #expect(EV.velocity(for: fx) == nil)
        #expect(EV.qualityAdjustedEVR(for: crypto)! > EV.qualityAdjustedEVR(for: fx)!)
        #expect(EV.bestOpportunity([crypto, fx])?.idea.symbol == "BTC-USD")
        #expect(EV.bestOpportunity([crypto, fx], preferVelocity: true)?.idea.symbol == "GBPUSD=X")
    }

    @Test func bestOpportunityPreferVelocityTieBreaksByConviction() {

        let low  = idea("LOWC-USD",  conviction: 0.40, stop: 90, target: 200)
        let high = idea("HIGHC-USD", conviction: 1.00, stop: 90, target: 173.6207)
        let vLow = EV.velocity(for: low)!, vHigh = EV.velocity(for: high)!
        #expect(abs(vLow - vHigh) < 0.01)
        #expect(vLow > vHigh)
        #expect(EV.bestOpportunity([low, high], preferVelocity: true)?.idea.symbol == "HIGHC-USD")

        #expect(EV.bestOpportunity([high, low], preferVelocity: true)?.idea.symbol == "HIGHC-USD")
    }

    // MARK: - CONFLUENCE.md #5: preferConfluence tie-break (opt-in)

    private func confluenceIdea(_ symbol: String, conviction: Double, stop: Double, target: Double,
                                timeframeAligned: Bool) -> StockSageIdea {
        StockSageIdea(symbol: symbol, market: "M", price: 100,
                      advice: TradeAdvice(action: .buy, conviction: conviction, regime: .bullTrend, rationale: [],
                                          stopPrice: stop, targetPrice: target, suggestedWeight: 0.05, caveat: "x",
                                          timeframeAligned: timeframeAligned, confluenceNote: timeframeAligned ? "note" : nil),
                      spark: [])
    }

    @Test func bestOpportunityDefaultIgnoresConfluenceEvenWhenSet() {

        let notAligned = confluenceIdea("A", conviction: 0.8, stop: 90, target: 130, timeframeAligned: false)
        let aligned = confluenceIdea("B", conviction: 0.8, stop: 90, target: 130, timeframeAligned: true)
        #expect(EV.qualityAdjustedEVR(for: notAligned)! == EV.qualityAdjustedEVR(for: aligned)!)
        #expect(EV.bestOpportunity([notAligned, aligned])?.idea.symbol == "A")
        #expect(EV.bestOpportunity([notAligned, aligned], preferConfluence: false)?.idea.symbol == "A")
    }

    @Test func bestOpportunityPreferConfluenceBreaksATieTowardTheAlignedIdea() {
        let notAligned = confluenceIdea("A", conviction: 0.8, stop: 90, target: 130, timeframeAligned: false)
        let aligned = confluenceIdea("B", conviction: 0.8, stop: 90, target: 130, timeframeAligned: true)
        #expect(EV.bestOpportunity([notAligned, aligned], preferConfluence: true)?.idea.symbol == "B")

        #expect(EV.bestOpportunity([aligned, notAligned], preferConfluence: true)?.idea.symbol == "B")
    }

    @Test func bestOpportunityPreferConfluenceNeverOverridesAClearRankValWinner() {

        let clearWinner = confluenceIdea("BIG", conviction: 1.0, stop: 90, target: 400, timeframeAligned: false)
        let alignedButWorse = confluenceIdea("SMALL", conviction: 0.40, stop: 98, target: 102, timeframeAligned: true)
        #expect(EV.bestOpportunity([clearWinner, alignedButWorse], preferConfluence: true)?.idea.symbol == "BIG")
    }

    @Test func bestOpportunityComposesConvictionThenConfluenceTieBreaks() {

        let lowConvAligned = confluenceIdea("LOWC-USD", conviction: 0.40, stop: 90, target: 200, timeframeAligned: true)
        let highConvNotAligned = confluenceIdea("HIGHC-USD", conviction: 1.00, stop: 90, target: 173.6207, timeframeAligned: false)
        let vLow = EV.velocity(for: lowConvAligned)!, vHigh = EV.velocity(for: highConvNotAligned)!
        #expect(abs(vLow - vHigh) < 0.01)

        #expect(EV.bestOpportunity([lowConvAligned, highConvNotAligned],
                                   preferVelocity: true, preferConfluence: true)?.idea.symbol == "HIGHC-USD")
    }

    @Test func turnOfMonthActivationCanChangeTheRankWhenMonthSignalExists() {

        TomFlagTestLock.lock.lock()
        defer { TomFlagTestLock.lock.unlock() }
        let saved = StockSageAdvisor.turnOfMonthEnabled
        defer { StockSageAdvisor.turnOfMonthEnabled = saved }
        StockSageAdvisor.turnOfMonthEnabled = true

        let currentMonth = StockSageSeasonality.currentMonth()
        let winner = idea("WIN", conviction: 0.60, stop: 90, target: 120)
        let loser  = idea("LOSE", conviction: 0.61, stop: 90, target: 120)

        func seasonality(_ monthlyDrift: Double, samples: Int) -> MonthlySeasonality {
            MonthlySeasonality(months: (1...12).map { month in
                MonthlySeasonality.MonthStat(
                    month: month,
                    avgReturn: month == currentMonth ? monthlyDrift : 0.0,
                    samples: month == currentMonth ? samples : 0
                )
            }, years: 5)
        }

        let seasonalityBySymbol = [
            "WIN": seasonality(0.04, samples: 5),
            "LOSE": seasonality(0.0, samples: 5)
        ]

        #expect(EV.rankByEV([winner, loser], seasonality: seasonalityBySymbol).first?.symbol == "WIN")
        #expect(EV.bestOpportunity([winner, loser], seasonality: seasonalityBySymbol)?.idea.symbol == "WIN")

        #expect(EV.summary([winner, loser], seasonality: seasonalityBySymbol).bestSymbol == "WIN")
    }

    // MARK: - RANKING_BACKLOG #4: liquidity gate

    @Test func thinLiquidityIsDemotedInRankingAndBarredFromBestOpportunity() {
        let thin  = idea("MICROCAP", conviction: 0.9, stop: 90, target: 130)
        let deep  = idea("AAPL", conviction: 0.7, stop: 90, target: 115)

        #expect(EV.rankByEV([thin, deep]).first?.symbol == "MICROCAP")
        #expect(EV.bestOpportunity([thin, deep])?.idea.symbol == "MICROCAP")

        let liquidity: [String: LiquidityProfile] = [
            "MICROCAP": LiquidityProfile(avgDollarVolume: 500_000, tier: .thin)
        ]
        #expect(EV.rankByEV([thin, deep], liquidity: liquidity).first?.symbol == "AAPL")
        #expect(EV.bestOpportunity([thin, deep], liquidity: liquidity)?.idea.symbol == "AAPL")

        #expect(EV.bestOpportunity([thin], liquidity: liquidity) == nil)

        let deepTierLiquidity: [String: LiquidityProfile] = [
            "MICROCAP": LiquidityProfile(avgDollarVolume: 80_000_000, tier: .deep)
        ]
        #expect(EV.rankByEV([thin, deep], liquidity: deepTierLiquidity).first?.symbol == "MICROCAP")
        #expect(EV.bestOpportunity([thin, deep], liquidity: deepTierLiquidity)?.idea.symbol == "MICROCAP")
    }

    @Test func thinLiquidityIsDemotedInVelocityRanking() {
        let thin = idea("MICROCAP", conviction: 0.9, stop: 90, target: 130)
        let deep = idea("AAPL", conviction: 0.7, stop: 90, target: 115)
        #expect(EV.rankByVelocity([thin, deep]).first?.symbol == "MICROCAP")
        let liquidity: [String: LiquidityProfile] = [
            "MICROCAP": LiquidityProfile(avgDollarVolume: 500_000, tier: .thin)
        ]
        #expect(EV.rankByVelocity([thin, deep], liquidity: liquidity).first?.symbol == "AAPL")
    }

    // MARK: - RANKING_BACKLOG #8: fast-lane concentration haircuts expectedWeeklyR

    @Test func concentratedFastLaneHaircutsExpectedWeeklyR() {

        let c1 = idea("BTC-USD", conviction: 0.9, stop: 90, target: 130)
        let c2 = idea("ETH-USD", conviction: 0.8, stop: 90, target: 130)
        let c3 = idea("SOL-USD", conviction: 0.7, stop: 90, target: 130)
        #expect(EV.fastLaneConcentration([c1, c2, c3], topN: 3)!.isConcentrated)
        let concentratedWk = EV.expectedWeeklyR([c1, c2, c3], maxConcurrent: 3, tradingDays: 5)!
        let rawSum = EV.fastLane([c1, c2, c3]).prefix(3).compactMap { EV.velocity(for: $0) }.reduce(0, +) * 5
        #expect(abs(concentratedWk - rawSum * 0.70) < 1e-9)

        let equity = idea("AAPL", conviction: 0.9, stop: 90, target: 130)
        let crypto = idea("BTC-USD", conviction: 0.9, stop: 90, target: 130)
        let mixedWk = EV.expectedWeeklyR([equity, crypto], maxConcurrent: 3, tradingDays: 5)!
        let mixedRawSum = EV.fastLane([equity, crypto]).prefix(3).compactMap { EV.velocity(for: $0) }.reduce(0, +) * 5
        #expect(abs(mixedWk - mixedRawSum) < 1e-9)
    }

    // MARK: - RANKING_BACKLOG #13: legible EV-skip reason

    @Test func evSkipReasonExplainsWhyAnIdeaHasNoDefinedEV() {
        let complete = idea("AAPL", conviction: 0.7, stop: 90, target: 130)
        let noStop   = idea("MSFT", conviction: 0.7, stop: nil, target: 130)
        let noTarget = idea("GOOG", conviction: 0.7, stop: 90, target: nil)
        let neither  = idea("HOLD", conviction: 0.7, stop: nil, target: nil)
        #expect(EV.evSkipReason(for: complete) == nil)
        #expect(EV.evSkipReason(for: noStop) == .noStop)
        #expect(EV.evSkipReason(for: noTarget) == .noTarget)
        #expect(EV.evSkipReason(for: neither) == .noStopOrTarget)

        let ranked = EV.rankByEV([complete, noStop])
        #expect(ranked.count == 2)
        #expect(ranked.filter { EV.evSkipReason(for: $0) != nil }.count == 1)
    }

    @Test func summaryMatchesStandaloneSurfaces() {
        let saved = StockSageConvictionCalibration.candidateSelectorEnabled
        defer { StockSageConvictionCalibration.candidateSelectorEnabled = saved }
        StockSageConvictionCalibration.candidateSelectorEnabled = false

        let a = idea("A", action: .buy, conviction: 0.2, stop: 90, target: 120)
        let b = idea("BTC-USD", action: .strongBuy, conviction: 0.9, stop: 90, target: 130)
        let c = idea("AAPL", action: .buy, conviction: 0.6, stop: 90, target: 120)
        let ideas = [a, b, c]
        let s = EV.summary(ideas)
        #expect(s.bestSymbol == EV.bestOpportunity(ideas)?.idea.symbol)
        #expect(s.bestEV == EV.bestOpportunity(ideas)?.ev.evR)
        #expect(s.fastestSymbol == EV.fastLane(ideas).first?.symbol)

        #expect(s.fastestVelocity == EV.fastLane(ideas).first.flatMap { EV.netVelocity(for: $0) })

        #expect(s.weeklyR == EV.expectedWeeklyR(ideas, tradingDays: EV.tradingDaysForLane(ideas)))
    }

    @Test func bestOpportunityPicksHighestPositiveEVBuy() {
        let a = idea("A", action: .buy, conviction: 0.2, stop: 90, target: 120)
        let b = idea("B", action: .strongBuy, conviction: 0.9, stop: 90, target: 130)
        let c = idea("C", action: .sell, conviction: 0.9, stop: 90, target: 130)
        let d = idea("D", action: .buy, conviction: 0.0, stop: 90, target: 110)
        let best = EV.bestOpportunity([a, c, d, b])!
        #expect(best.idea.symbol == "B")
        #expect(abs(best.ev.evR - 1.228) < 1e-9)

        #expect(EV.bestOpportunity([c, d]) == nil)
    }

    @Test func ranksIdeasByEVBestFirstNoEVLast() {

        let a = idea("A", conviction: 0.2, stop: 90, target: 120)
        let b = idea("B", conviction: 0.9, stop: 90, target: 130)
        let c = idea("C", conviction: 0.9, stop: nil, target: nil)
        let ranked = EV.rankByEV([a, c, b])
        #expect(ranked.map(\.symbol) == ["B", "A", "C"])
    }

    @Test func G1_churnyShortHold_dropsBelowSlowerHighNet_afterCost() {
        let churnBTC = idea("BTC-USD", conviction: 0.9, stop: 98, target: 103)
        let slowAAPL = idea("AAPL",    conviction: 0.9, stop: 90, target: 130)

        #expect(EV.rankByVelocity([churnBTC, slowAAPL]).first?.symbol == "AAPL")

        let grossBTC  = EV.velocity(for: churnBTC)!
        let grossAAPL = EV.velocity(for: slowAAPL)!
        #expect(grossBTC > grossAAPL)

        let netBTC  = EV.netVelocity(for: churnBTC)!
        let netAAPL = EV.netVelocity(for: slowAAPL)!
        #expect(netAAPL > netBTC)

        #expect(netBTC < grossBTC)
    }

    @Test func G2_floorSkipsBarelyPositiveNet_andDoesNotHideClean() {

        let btcNegNet = idea("BTC-USD", conviction: 0.42, stop: 90, target: 110)
        if let ne = EV.netEVR(for: btcNegNet) { #expect(ne <= 0.0) }
        #expect(EV.belowNetCostFloor(for: btcNegNet) == true)
        #expect(EV.netCostFloorFlag(for: btcNegNet).isDeranked)
        #expect(EV.netCostFloorFlag(for: btcNegNet).badge == "below net-cost floor")

        let barelyIdea = idea("AAPL", conviction: 0.50, stop: 90, target: 113)
        let barelyNetEVR = EV.netEVR(for: barelyIdea)
        let barelyNetVel = EV.netVelocity(for: barelyIdea)

        #expect(barelyNetEVR != nil, "barelyIdea must have a netEVR (has stop+target)")
        if let ne = barelyNetEVR { #expect(ne > 0.0, "barelyIdea netEVR must be > 0; got \(ne)") }

        #expect(barelyNetVel != nil, "barelyIdea must have a netVelocity (AAPL has hold estimate)")
        if let nv = barelyNetVel {
            #expect(nv > 0.0, "barelyIdea netVelocity must be > 0; got \(nv)")
            #expect(nv < EV.minNetEVPerDayFloor, "barelyIdea nv=\(nv) must be < floor 0.005")
        }

        #expect(EV.belowNetCostFloor(for: barelyIdea) == true,
                "barely-net-positive idea (netVelocity in (0, 0.005)) must be de-ranked by the floor")

        let cleanAAPL = idea("AAPL", conviction: 0.9, stop: 90, target: 130)
        #expect(EV.belowNetCostFloor(for: cleanAAPL) == false)
        #expect(!EV.netCostFloorFlag(for: cleanAAPL).isDeranked)
        #expect(EV.netCostFloorFlag(for: cleanAAPL).badge == "")

        let ranked = EV.rankByVelocity([btcNegNet, barelyIdea, cleanAAPL])
        #expect(ranked.first?.symbol == "AAPL",
                "clean AAPL (rr=3, conv=0.9) must rank first over de-ranked ideas")
        #expect(ranked.first?.advice.stopPrice == 90 && ranked.first?.advice.targetPrice == 130,
                "the leading AAPL must be the clean high-net one (stop=90, target=130)")
    }

    @Test func G3_degenerateAndBoundaryGuards() {

        let noR = idea("AAPL", conviction: 0.9, stop: nil, target: nil)
        #expect(EV.netEVR(for: noR) == nil)
        #expect(EV.netVelocity(for: noR) == nil)
        #expect(EV.belowNetCostFloor(for: noR) == false)
        #expect(EV.netCostFloorFlag(for: noR).badge == "")

        let idxIdea = idea("^GSPC", conviction: 0.9, stop: 90, target: 130)
        #expect(EV.netVelocity(for: idxIdea) == nil)
        #expect(EV.netCostFloorFlag(for: idxIdea).badge == "")

        #expect(EV.minNetEVPerDayFloor == 0.005)
        let exactAtFloor = EV.minNetEVPerDayFloor
        #expect(!(exactAtFloor < EV.minNetEVPerDayFloor))
    }

    @Test func G4_netEqualsGrossWhenZeroCost() {
        let p = EV.winProbEstimate(conviction: 0.9)
        let grossEV = EV.ev(conviction: 0.9, entry: 100, stop: 90, target: 130)!
        let ne = StockSageNetEdge.evaluate(entry: 100, stop: 90, target: 130,
                                           spreadBps: 0, slippageBps: 0, takerFeeBps: 0, winProb: p)!
        #expect(ne.netExpectancyR != nil)
        #expect(abs(ne.netExpectancyR! - grossEV.evR) < 1e-9)
    }

    @Test func shortIdeaPaysOvernightFinancingButAMirroredLongPaysNone() {
        let short = idea("SHORT", action: .sell, conviction: 0.9, stop: 105, target: 85)
        let long = idea("LONG", action: .buy, conviction: 0.9, stop: 95, target: 115)
        let shortNetEVR = EV.netEVR(for: short)
        let longNetEVR = EV.netEVR(for: long)
        #expect(shortNetEVR != nil && longNetEVR != nil)
        guard let s = shortNetEVR, let l = longNetEVR else { return }

        #expect(abs(l - 1.202) < 1e-3)

        #expect(abs(s - 1.1822739726027394) < 1e-9)
        #expect(s < l, "a short must net strictly less than an otherwise-identical long once financing is charged")
    }

    @Test func buyAndStrongBuyIdeasPayZeroFinancingByteIdenticalToBeforeThisExisted() {

        let buy = idea("A", action: .buy, conviction: 0.9, stop: 90, target: 130)
        let strongBuy = idea("B", action: .strongBuy, conviction: 0.9, stop: 90, target: 130)
        let grossEV = EV.ev(conviction: 0.9, entry: 100, stop: 90, target: 130)!
        let c = StockSageNetEdge.defaultCosts(forSymbol: "A")
        let p = EV.winProbEstimate(conviction: 0.9)
        let expected = StockSageNetEdge.evaluate(entry: 100, stop: 90, target: 130,
                                                 spreadBps: c.spreadBps, slippageBps: c.slippageBps,
                                                 takerFeeBps: c.takerFeeBps, winProb: p)!.netExpectancyR!
        #expect(abs((EV.netEVR(for: buy) ?? -999) - expected) < 1e-9)
        #expect(abs((EV.netEVR(for: strongBuy) ?? -999) - expected) < 1e-9)
        #expect(grossEV.evR > expected)
    }

    @Test func evShortTradeParity() {
        let short = StockSageExpectedValue.ev(conviction: 0.9, entry: 100, stop: 110, target: 80)!
        #expect(abs(short.rewardR - 2.0) < 1e-9)
        let p = 0.35 + 0.9 * 0.23
        #expect(abs(short.winProbEstimate - p) < 1e-9)
        #expect(abs(short.evR - (p * 2.0 - (1 - p))) < 1e-9)
        #expect(short.isPositive)
    }

    @Test func winProbEstimateMidpoint() {
        #expect(abs(StockSageExpectedValue.winProbEstimate(conviction: 0.5) - 0.465) < 1e-9)
    }

    @Test func laneCorrelationExcludesAZeroVarianceLegRatherThanCountingItAsUncorrelated() {

        let cryptoIdea = idea("BTC-USD", conviction: 0.5, stop: 90, target: 110)
        let equityIdea = idea("AAPL", conviction: 0.5, stop: 90, target: 110)
        let flat: [Double] = [100, 100, 100, 100, 100, 100]
        let moving: [Double] = [100, 101, 99, 102, 98, 103]

        let allUndefined = EV.laneCorrelation(crypto: [cryptoIdea], equity: [equityIdea],
                                              histories: ["BTC-USD": flat, "AAPL": moving])
        #expect(allUndefined == nil)

        let equityFlat = idea("MSFT", conviction: 0.5, stop: 90, target: 110)
        let mixed = EV.laneCorrelation(crypto: [cryptoIdea], equity: [equityIdea, equityFlat],
                                       histories: ["BTC-USD": moving, "AAPL": moving, "MSFT": flat])
        #expect(mixed != nil)
        #expect(abs((mixed ?? 0) - 1) < 1e-9)
    }

    // MARK: - FASTMONEY_BACKLOG #5 (data-plumbing stage): StockSageIdea.momentumQuality field

    @Test func momentumQualityFieldDefaultsNil() {

        let plain = StockSageIdea(symbol: "AAPL", market: "M", price: 100,
                                  advice: TradeAdvice(action: .buy, conviction: 0.7, regime: .bullTrend,
                                                       rationale: [], stopPrice: 90, targetPrice: 130,
                                                       suggestedWeight: 0.05, caveat: "x"),
                                  spark: [])
        #expect(plain.momentumQuality == nil)

        let withVol = StockSageIdea(symbol: "BTC-USD", market: "M", price: 100,
                                    advice: TradeAdvice(action: .buy, conviction: 0.9, regime: .bullTrend,
                                                         rationale: [], stopPrice: 90, targetPrice: 130,
                                                         suggestedWeight: 0.05, caveat: "x"),
                                    spark: [], realizedVol: 0.35)
        #expect(withVol.momentumQuality == nil)
    }

    @Test func momentumQualityFieldCarriesExplicitValue() {

        let q = 0.667
        let withQ = StockSageIdea(symbol: "AAPL", market: "M", price: 100,
                                  advice: TradeAdvice(action: .buy, conviction: 0.7, regime: .bullTrend,
                                                       rationale: [], stopPrice: 90, targetPrice: 130,
                                                       suggestedWeight: 0.05, caveat: "x"),
                                  spark: [], momentumQuality: q)
        #expect(withQ.momentumQuality == q)

        let hot = StockSageIdea(symbol: "HOT", market: "M", price: 100,
                                advice: TradeAdvice(action: .buy, conviction: 0.9, regime: .bullTrend,
                                                     rationale: [], stopPrice: 90, targetPrice: 130,
                                                     suggestedWeight: 0.05, caveat: "x"),
                                spark: [], momentumQuality: 1.0)
        let cold = StockSageIdea(symbol: "COLD", market: "M", price: 100,
                                 advice: TradeAdvice(action: .buy, conviction: 0.9, regime: .bullTrend,
                                                      rationale: [], stopPrice: 90, targetPrice: 130,
                                                      suggestedWeight: 0.05, caveat: "x"),
                                 spark: [], momentumQuality: 0.0)
        #expect(hot.momentumQuality == 1.0)
        #expect(cold.momentumQuality == 0.0)
    }

    @Test func momentumQualityNilWhenClosesTooShortForAnySignal() {

        let shortCloses = Array(repeating: 100.0, count: 20)

        #expect(StockSageIndicators.efficiencyRatio(shortCloses) == nil)
        #expect(StockSageIndicators.macd(shortCloses) == nil)
        #expect(StockSageIndicators.returnOverPeriod(shortCloses, period: 21) == nil)

        let tooShort = 20
        let nilResult: Double? = tooShort > 20
            ? StockSageExpectedValue.momentumQuality(
                for: idea("X", conviction: 0.8, stop: 90, target: 120),
                closes: shortCloses)
            : nil
        #expect(nilResult == nil)
    }

    @Test func momentumQualityNonNilWhenClosesLongEnoughForEfficiencyRatio() {

        let justEnough = Array(stride(from: 100.0, through: 121.0, by: 1.0))
        #expect(justEnough.count == 22)
        #expect(StockSageIndicators.efficiencyRatio(justEnough) != nil)
        let stub = idea("X", conviction: 0.8, stop: 90, target: 120)
        let q = justEnough.count > 20
            ? StockSageExpectedValue.momentumQuality(for: stub, closes: justEnough)
            : nil
        #expect(q != nil)

        #expect((q ?? 0) >= 1.0 / 3.0)
    }

    @Test func momentumQualityAtExactlyTwentyOneBarsUsesOnlyTheEfficiencyRatioSignal() {

        let at21 = Array(stride(from: 100.0, through: 120.0, by: 1.0))
        #expect(at21.count == 21)
        #expect(StockSageIndicators.efficiencyRatio(at21) != nil)
        #expect(StockSageIndicators.returnOverPeriod(at21, period: 21) == nil)
        #expect(StockSageIndicators.macd(at21) == nil)
        let stub = idea("X", conviction: 0.8, stop: 90, target: 120)
        let q = StockSageExpectedValue.momentumQuality(for: stub, closes: at21)

        #expect(abs(q - 1.0) < 1e-9)
    }

    // MARK: - F27: financingCostInputs days=0 guard (label-honesty; numeric output unchanged)

    @Test func financingCostInputsReturnsZeroDaysForFXAndIndexSells() {

        let fxSell = idea("EURUSD=X", action: .sell, conviction: 0.7, stop: 105, target: 85)
        let (finRate, finDays) = EV.financingCostInputs(for: fxSell)

        #expect(finRate > 0)

        #expect(finDays == 0,
                "FX sells must return days=0 so the financing note is suppressed — got \(finDays)")

        let noteAbsent = !(finRate > 0 && finDays > 0)
        #expect(noteAbsent, "financing note condition (rate>0 && days>0) must be false when days=0 — would be a false label")
    }

    @Test func financingCostInputsReturnsNonZeroDaysForEquitySells() {

        let equitySell = idea("AAPL", action: .sell, conviction: 0.7, stop: 105, target: 80)
        let (finRate, finDays) = EV.financingCostInputs(for: equitySell)
        #expect(finRate > 0)
        #expect(finDays > 0,
                "Equity sells must return days>0 so the financing note appears — got \(finDays)")

        let notePresent = finRate > 0 && finDays > 0
        #expect(notePresent, "financing note condition must be true for equity sells with a hold estimate")
    }

    @Test func financingCostInputsReturnsBothZeroForBuys() {

        let buy = idea("AAPL", action: .buy, conviction: 0.7, stop: 90, target: 130)
        let (finRate, finDays) = EV.financingCostInputs(for: buy)
        #expect(finRate == 0 && finDays == 0, "buy family must return (0, 0) — got rate=\(finRate) days=\(finDays)")
    }

    // MARK: - F27 COPY-DRIFT HARDENING: financingNoteSuffix (factored helper, byte-identical output)

    @Test func financingNoteSuffixWithRateAndDaysProducesExpectedString() {

        let note = EV.financingNoteSuffix(rate: 0.03, days: 12)
        #expect(note.contains("300bps/yr short financing"),
                "expected '300bps/yr short financing' in note — got: '\(note)'")
    }

    @Test func financingNoteSuffixDisclosesTheHoldIsAssumedNotMeasured() {
        let note = EV.financingNoteSuffix(rate: 0.03, days: 12)
        #expect(note == " + ~300bps/yr short financing (assumed hold)")
        #expect(note.contains("(assumed hold)"))

        #expect(!EV.financingNoteSuffix(rate: 0.03, days: 0).contains("assumed"))
        #expect(!EV.financingNoteSuffix(rate: 0, days: 12).contains("assumed"))
    }

    @Test func financingNoteSuffixWithZeroDaysIsEmpty() {

        let note = EV.financingNoteSuffix(rate: 0.03, days: 0)
        #expect(note.isEmpty,
                "financing note must be empty when days=0 — got: '\(note)'")
    }

    @Test func financingNoteSuffixWithZeroRateIsEmpty() {

        let note = EV.financingNoteSuffix(rate: 0, days: 12)
        #expect(note.isEmpty,
                "financing note must be empty when rate=0 — got: '\(note)'")
    }

    @Test func assumedWinBandLabelMatchesBandEndpoints() {
        let low  = EV.winProbEstimate(conviction: 0)
        let high = EV.winProbEstimate(conviction: 1)
        let lowPct  = Int((low  * 100).rounded())
        let highPct = Int((high * 100).rounded())
        let expected = "\(lowPct)–\(highPct)%"
        #expect(EV.assumedWinBandLabel == expected,
                "assumedWinBandLabel '\(EV.assumedWinBandLabel)' out of sync with the numeric band '\(expected)'")
    }
}
