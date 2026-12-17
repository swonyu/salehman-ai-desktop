import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Fast-lane momentum-quality re-rank (FASTMONEY_BACKLOG #5)

struct StockSageMomentumQualityTests {

    typealias EV = StockSageExpectedValue

    private func idea(_ symbol: String, conviction: Double, stop: Double, target: Double) -> StockSageIdea {
        StockSageIdea(symbol: symbol, market: "M", price: 100,
                      advice: TradeAdvice(action: .buy, conviction: conviction, regime: .bullTrend, rationale: [],
                                          stopPrice: stop, targetPrice: target, suggestedWeight: 0.05, caveat: "x"),
                      spark: [])
    }

    // MARK: Fixtures (verified against the CURRENT sma/ema/rsi/macd/efficiencyRatio/

    private var strongUptrendCloses: [Double] {
        var out: [Double] = [100.0]
        var inc = 0.3
        for _ in 0..<44 {
            inc += 0.05
            out.append(out[out.count - 1] + inc)
        }
        return out
    }

    private var choppyCloses: [Double] {
        (0..<40).map { i in 100 + 3 * sin(Double(i + 1) * 2 * Double.pi / 8) }
    }

    private var tooShortCloses: [Double] {
        (0..<15).map { 100 + Double($0) * 0.5 }
    }

    // MARK: - momentumQuality

    @Test func strongUptrendScoresHot() {
        let closes = strongUptrendCloses

        #expect(StockSageIndicators.efficiencyRatio(closes)! >= 0.99)
        #expect(StockSageIndicators.macd(closes)!.histogram > 0)
        #expect(StockSageIndicators.returnOverPeriod(closes, period: 21)! > 0)
        let i = idea("HOT", conviction: 0.8, stop: 90, target: 120)
        #expect(EV.momentumQuality(for: i, closes: closes) == 1.0)
    }

    @Test func choppyFlatScoresCold() {
        let closes = choppyCloses
        #expect(StockSageIndicators.efficiencyRatio(closes)! < 0.35)
        #expect(StockSageIndicators.macd(closes)!.histogram <= 0)
        #expect(StockSageIndicators.returnOverPeriod(closes, period: 21)! <= 0)
        let i = idea("COLD", conviction: 0.8, stop: 90, target: 120)
        #expect(EV.momentumQuality(for: i, closes: closes) == 0.0)
    }

    @Test func tooShortHistoryIsNeutralNotPenalized() {
        let closes = tooShortCloses
        #expect(StockSageIndicators.efficiencyRatio(closes) == nil)
        #expect(StockSageIndicators.macd(closes) == nil)
        #expect(StockSageIndicators.returnOverPeriod(closes, period: 21) == nil)
        let i = idea("THIN", conviction: 0.8, stop: 90, target: 120)

        #expect(EV.momentumQuality(for: i, closes: closes) == 1.0)
    }

    @Test func emptyClosesIsAlsoNeutral() {
        let i = idea("EMPTY", conviction: 0.8, stop: 90, target: 120)
        #expect(EV.momentumQuality(for: i, closes: []) == 1.0)
    }

    // MARK: - rankByVelocityWeighted

    @Test func missingClosesReproducesPlainVelocityOrder() {

        let aaa = idea("AAA", conviction: 0.8, stop: 90, target: 140)
        let bbb = idea("BBB", conviction: 0.8, stop: 90, target: 120)
        let ccc = idea("CCC", conviction: 0.8, stop: 90, target: 112)
        let ideas = [ccc, bbb, aaa]
        let lane = EV.fastLane(ideas)
        #expect(Set(lane.map(\.symbol)) == ["AAA", "BBB", "CCC"])
        let vA = EV.velocity(for: aaa)!, vB = EV.velocity(for: bbb)!, vC = EV.velocity(for: ccc)!
        #expect(vA > vB && vB > vC)

        let weighted = EV.rankByVelocityWeighted(ideas)
        #expect(weighted.map(\.symbol) == ["AAA", "BBB", "CCC"])
    }

    @Test func hotMomentumOutranksColdAtEqualVelocity() {

        let cold = idea("COLD", conviction: 0.8, stop: 90, target: 120)
        let hot  = idea("HOT",  conviction: 0.8, stop: 90, target: 120)
        let ideas = [cold, hot]
        #expect(EV.velocity(for: cold)! == EV.velocity(for: hot)!)

        #expect(EV.rankByVelocityWeighted(ideas).map(\.symbol) == ["COLD", "HOT"])

        let closes: [String: [Double]] = ["HOT": strongUptrendCloses, "COLD": choppyCloses]
        #expect(EV.rankByVelocityWeighted(ideas, closes: closes).map(\.symbol) == ["HOT", "COLD"])
    }

    @Test func partialHistoryOnlyWeightsTheSymbolThatHasIt() {

        let aaa = idea("AAA", conviction: 0.8, stop: 90, target: 120)
        let bbb = idea("BBB", conviction: 0.8, stop: 90, target: 120)
        #expect(EV.velocity(for: aaa)! == EV.velocity(for: bbb)!)

        let weighted = EV.rankByVelocityWeighted([aaa, bbb], closes: ["AAA": choppyCloses])
        #expect(weighted.map(\.symbol) == ["BBB", "AAA"])
    }

    @Test func neverResurrectsAnIdeaFastLaneExcluded() {

        let sell = StockSageIdea(symbol: "SHORT-ME", market: "M", price: 100,
                                  advice: TradeAdvice(action: .sell, conviction: 0.9, regime: .bearTrend, rationale: [],
                                                       stopPrice: 110, targetPrice: 80, suggestedWeight: 0.05, caveat: "x"),
                                  spark: [])
        let goodBuy = idea("KEEP", conviction: 0.8, stop: 90, target: 120)
        let weighted = EV.rankByVelocityWeighted([sell, goodBuy], closes: ["SHORT-ME": strongUptrendCloses])
        #expect(weighted.map(\.symbol) == ["KEEP"])
    }

    // MARK: - 2026-07-01 adversarial-review fix: a demoted idea must never be resurrected

    @Test func aSubMinConvictionJunkIdeaIsNeverResurrectedByAHotHistory() {

        let junk = idea("JUNK", conviction: 0.35, stop: 99, target: 112)
        let clean = idea("CLEAN", conviction: 0.80, stop: 90, target: 115)
        #expect(EV.velocity(for: junk)! > EV.velocity(for: clean)!)
        let baseline = EV.fastLane([junk, clean])
        #expect(baseline.map(\.symbol) == ["CLEAN", "JUNK"])

        let weighted = EV.rankByVelocityWeighted([junk, clean],
                                                  closes: ["JUNK": strongUptrendCloses, "CLEAN": choppyCloses])
        #expect(weighted.map(\.symbol) == ["CLEAN", "JUNK"])
    }

    @Test func aBelowNetCostFloorIdeaIsNeverResurrectedByAHotHistory() {

        let thin = idea("THIN", conviction: 0.80, stop: 99.8, target: 100.4)
        let clean = idea("CLEAN", conviction: 0.80, stop: 90, target: 115)
        #expect(EV.belowNetCostFloor(for: thin))
        #expect(!EV.belowNetCostFloor(for: clean))
        let baseline = EV.fastLane([thin, clean])
        #expect(baseline.map(\.symbol) == ["CLEAN", "THIN"])
        let weighted = EV.rankByVelocityWeighted([thin, clean],
                                                  closes: ["THIN": strongUptrendCloses, "CLEAN": choppyCloses])
        #expect(weighted.map(\.symbol) == ["CLEAN", "THIN"])
    }

    @Test func closesEmptyDefaultIsByteIdenticalToFastLanesOwnOrder() {

        let junk = idea("JUNK", conviction: 0.35, stop: 99, target: 112)
        let clean1 = idea("CLEAN1", conviction: 0.80, stop: 90, target: 140)
        let clean2 = idea("CLEAN2", conviction: 0.80, stop: 90, target: 120)
        let ideas = [junk, clean2, clean1]
        #expect(EV.rankByVelocityWeighted(ideas).map(\.symbol) == EV.fastLane(ideas).map(\.symbol))
    }
}
