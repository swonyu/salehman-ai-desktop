import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Signal alerts (pure crossing detector)

struct StockSageAlertsTests {

    private func idea(_ symbol: String, _ price: Double, _ action: TradeAdvice.Action,
                      stop: Double? = nil, target: Double? = nil) -> StockSageIdea {
        StockSageIdea(
            symbol: symbol, market: symbol, price: price,
            advice: TradeAdvice(action: action, conviction: 0.5, regime: .range, rationale: [],
                                stopPrice: stop, targetPrice: target, suggestedWeight: 0.05, caveat: "x"),
            spark: [])
    }

    @Test func bullishFlipFiresOnceOnEntry() {
        let prev = [idea("AAPL", 100, .hold)]
        let cur  = [idea("AAPL", 101, .strongBuy)]
        let a = StockSageAlerts.detect(previous: prev, current: cur)
        #expect(a.count == 1)
        #expect(a.first?.kind == .flipBullish)

        #expect(StockSageAlerts.detect(previous: cur, current: [idea("AAPL", 102, .strongBuy)]).isEmpty)
    }

    @Test func bearishFlipFires() {
        let a = StockSageAlerts.detect(previous: [idea("X", 50, .buy)], current: [idea("X", 49, .sell)])
        #expect(a.first?.kind == .flipBearish)
        #expect(a.first?.isWarning == true)

        #expect(StockSageAlerts.detect(previous: [idea("X", 50, .buy)], current: [idea("X", 51, .strongBuy)]).isEmpty)
    }

    @Test func shortStopBreachFiresOnCrossUp() {

        let a = StockSageAlerts.detect(previous: [idea("X", 107, .sell, stop: 108, target: 84)],
                                       current:  [idea("X", 109, .sell, stop: 108, target: 84)])
        #expect(a.contains { $0.kind == .stopBreach })

        #expect(!StockSageAlerts.detect(previous: [idea("X", 109, .sell, stop: 108, target: 84)],
                                        current:  [idea("X", 107, .sell, stop: 108, target: 84)])
            .contains { $0.kind == .stopBreach })
    }

    @Test func shortTargetHitFiresOnCrossDown() {

        let a = StockSageAlerts.detect(previous: [idea("X", 86, .sell, stop: 108, target: 84)],
                                       current:  [idea("X", 83, .sell, stop: 108, target: 84)])
        #expect(a.contains { $0.kind == .targetHit })

        #expect(!StockSageAlerts.detect(previous: [idea("X", 90, .sell, stop: 108, target: 84)],
                                        current:  [idea("X", 86, .sell, stop: 108, target: 84)])
            .contains { $0.kind == .targetHit })
    }

    @Test func stopBreachFiresOnlyOnCrossDown() {
        let prev = [idea("X", 105, .buy, stop: 100)]
        let cur  = [idea("X", 99, .buy, stop: 100)]
        let a = StockSageAlerts.detect(previous: prev, current: cur)
        #expect(a.contains { $0.kind == .stopBreach })

        #expect(!StockSageAlerts.detect(previous: cur, current: [idea("X", 98, .buy, stop: 100)])
            .contains { $0.kind == .stopBreach })
    }

    @Test func targetHitFiresOnCrossUp() {
        let a = StockSageAlerts.detect(previous: [idea("X", 110, .buy, target: 120)],
                                       current:  [idea("X", 121, .buy, target: 120)])
        #expect(a.contains { $0.kind == .targetHit })
    }

    @Test func newSymbolDoesNotAlert() {

        #expect(StockSageAlerts.detect(previous: [], current: [idea("NEW", 10, .strongBuy, stop: 5)]).isEmpty)
    }
}
