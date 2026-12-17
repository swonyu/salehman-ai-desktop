import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Alert decision (pure)

struct StockSageAlertDecisionTests {
    typealias AD = StockSageAlertDecision

    @Test func newStrongSignalAlertsOnceThenDedupes() {

        let a = AD.evaluate(symbol: "AAPL", recommendation: .strongBuy, price: 100, priorPrice: 100,
                            stop: 90, target: 120, lastAlertedRecommendation: nil)
        #expect(a?.kind == .newStrongBuy)

        #expect(AD.evaluate(symbol: "AAPL", recommendation: .strongBuy, price: 101, priorPrice: 100,
                            stop: 90, target: 120, lastAlertedRecommendation: .strongBuy) == nil)
    }

    @Test func flipFiresWhenStrongReverses() {
        let a = AD.evaluate(symbol: "T", recommendation: .strongBuy, price: 100, priorPrice: 100,
                            stop: 90, target: 120, lastAlertedRecommendation: .strongSell)
        #expect(a?.kind == .flip)
    }

    @Test func nonStrongSignalsStaySilent() {
        for rec in [StockSageRecommendation.buy, .hold, .sell] {
            #expect(AD.evaluate(symbol: "X", recommendation: rec, price: 100, priorPrice: 100,
                                stop: 90, target: 120, lastAlertedRecommendation: nil) == nil)
        }
    }

    @Test func stopCrossFiresOnceOnTheCrossing() {

        #expect(AD.evaluate(symbol: "X", recommendation: .buy, price: 89, priorPrice: 95,
                            stop: 90, target: 120, lastAlertedRecommendation: nil)?.kind == .stopBreach)

        #expect(AD.evaluate(symbol: "X", recommendation: .buy, price: 88, priorPrice: 89,
                            stop: 90, target: 120, lastAlertedRecommendation: nil) == nil)
    }

    @Test func shortStopAndTargetCrossesAreSideAware() {

        #expect(AD.evaluate(symbol: "X", recommendation: .sell, price: 111, priorPrice: 105,
                            stop: 110, target: 80, lastAlertedRecommendation: nil)?.kind == .stopBreach)

        #expect(AD.evaluate(symbol: "X", recommendation: .sell, price: 99, priorPrice: 105,
                            stop: 110, target: 80, lastAlertedRecommendation: nil) == nil)

        #expect(AD.evaluate(symbol: "X", recommendation: .strongSell, price: 79, priorPrice: 82,
                            stop: 110, target: 80, lastAlertedRecommendation: nil)?.kind == .targetHit)
    }

    @Test func targetCrossFiresOnceOnTheCrossing() {
        #expect(AD.evaluate(symbol: "X", recommendation: .buy, price: 121, priorPrice: 115,
                            stop: 90, target: 120, lastAlertedRecommendation: nil)?.kind == .targetHit)

        #expect(AD.evaluate(symbol: "X", recommendation: .buy, price: 122, priorPrice: 121,
                            stop: 90, target: 120, lastAlertedRecommendation: nil) == nil)
    }

    @Test func stopBreachOutranksASignalChange() {

        let a = AD.evaluate(symbol: "X", recommendation: .strongSell, price: 111, priorPrice: 105,
                            stop: 110, target: 80, lastAlertedRecommendation: nil)
        #expect(a?.kind == .stopBreach)
    }

    // MARK: - TEST_BACKLOG: exact-boundary crossings (>= / <= guards)

    @Test func targetCrossedExactlyOnTheLevel() {
        let a = AD.evaluate(symbol: "X", recommendation: .buy, price: 120, priorPrice: 115,
                            stop: 90, target: 120, lastAlertedRecommendation: nil)
        #expect(a?.kind == .targetHit)
    }

    @Test func stopCrossedExactlyOnTheLevel() {
        let a = AD.evaluate(symbol: "X", recommendation: .buy, price: 90, priorPrice: 95,
                            stop: 90, target: 120, lastAlertedRecommendation: nil)
        #expect(a?.kind == .stopBreach)
    }

    // MARK: - ALERT-FMT-1: alert reason text uses the shared 3-tier adaptive formatter, not bare %.2f

    @Test func stopBreachReasonUsesAdaptiveTierNotBareTwoDecimals() {

        let a = AD.evaluate(symbol: "DOGE-USD", recommendation: .buy, price: 0.098, priorPrice: 0.101,
                            stop: 0.099, target: 0.104, lastAlertedRecommendation: nil)
        #expect(a?.kind == .stopBreach)
        #expect(a?.reason == "DOGE-USD hit its stop (0.0980 ≤ 0.0990) — the setup is invalidated; risk is realized.")

        #expect(a?.reason.contains("0.10 ≤ 0.10") == false)
    }

    @Test func targetHitReasonUsesAdaptiveTierNotBareTwoDecimals() {

        let a = AD.evaluate(symbol: "DOGE-USD", recommendation: .buy, price: 0.105, priorPrice: 0.102,
                            stop: 0.099, target: 0.104, lastAlertedRecommendation: nil)
        #expect(a?.kind == .targetHit)
        #expect(a?.reason == "DOGE-USD reached its target (0.1050 ≥ 0.1040) — consider taking profit or trailing the stop.")
    }
}
