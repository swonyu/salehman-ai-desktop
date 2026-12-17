import Testing
import Foundation
@testable import Salehman_AI

// MARK: - StockSageMonitor (pure decision helpers)

struct StockSageMonitorTests {
    typealias Monitor = StockSageMonitor

    // MARK: Finding 1 — strong-signal push must never fire on a STALE quote

    @Test func staleQuoteNeverPushesEvenOnABrandNewStrongSignal() {

        #expect(Monitor.shouldPushStrongSignal(recommendation: .strongBuy, lastAlerted: nil, isFresh: false) == false)

        #expect(Monitor.shouldPushStrongSignal(recommendation: .strongBuy, lastAlerted: .strongSell, isFresh: false) == false)
    }

    @Test func freshNewOrFlippedSignalStillPushes() {

        #expect(Monitor.shouldPushStrongSignal(recommendation: .strongBuy, lastAlerted: nil, isFresh: true) == true)
        #expect(Monitor.shouldPushStrongSignal(recommendation: .strongSell, lastAlerted: .strongBuy, isFresh: true) == true)
    }

    @Test func freshButAlreadyAlertedStaysSilent() {
        #expect(Monitor.shouldPushStrongSignal(recommendation: .strongBuy, lastAlerted: .strongBuy, isFresh: true) == false)
    }

    @Test func staleGateDoesNotPoisonFutureFreshAlerts() {

        let lastAlertedAfterStaleCycle: StockSageRecommendation? = nil
        #expect(Monitor.shouldPushStrongSignal(recommendation: .strongBuy,
                                                lastAlerted: lastAlertedAfterStaleCycle, isFresh: true) == true)
    }

    // MARK: Finding 1 — the watchlist synthetic quote must carry a real market time

    @Test func watchlistSyntheticSymbolNowCarriesMarketTimeForStalenessCheck() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let staleMarketTime = now.addingTimeInterval(-60 * 3600)

        let fixed = StockSageSymbol(symbol: "AAPL", market: "★ My watchlist", quotes: [
            StockSageQuote(price: 226, previousPrice: 226, time: now.addingTimeInterval(-86_400)),
            StockSageQuote(price: 227, previousPrice: 226, marketTime: staleMarketTime),
        ])
        #expect(fixed.isStale(asOf: now) == true)

        let preFix = StockSageSymbol(symbol: "AAPL", market: "★ My watchlist", quotes: [
            StockSageQuote(price: 226, previousPrice: 226, time: now.addingTimeInterval(-86_400)),
            StockSageQuote(price: 227, previousPrice: 226),
        ])
        #expect(preFix.isStale(asOf: now) == false)
    }

    // MARK: Finding 2 — tracked-idea stop/target pushes via StockSageAlertDecision.evaluate

    @Test func ideaAlertRecommendationMapsShortActionsToStrongSellAndTheRestToStrongBuy() {

        #expect(Monitor.ideaAlertRecommendation(for: .sell) == .strongSell)
        #expect(Monitor.ideaAlertRecommendation(for: .reduce) == .strongSell)
        #expect(Monitor.ideaAlertRecommendation(for: .buy) == .strongBuy)
        #expect(Monitor.ideaAlertRecommendation(for: .strongBuy) == .strongBuy)
        #expect(Monitor.ideaAlertRecommendation(for: .hold) == .strongBuy)
        #expect(Monitor.ideaAlertRecommendation(for: .avoid) == .strongBuy)
    }

    @Test func isPushableIdeaAlertOnlyAllowsStopBreachAndTargetHit() {
        #expect(Monitor.isPushableIdeaAlert(nil) == false)
        #expect(Monitor.isPushableIdeaAlert(StockSageAlert(symbol: "X", kind: .stopBreach, reason: "")) == true)
        #expect(Monitor.isPushableIdeaAlert(StockSageAlert(symbol: "X", kind: .targetHit, reason: "")) == true)

        #expect(Monitor.isPushableIdeaAlert(StockSageAlert(symbol: "X", kind: .newStrongBuy, reason: "")) == false)
        #expect(Monitor.isPushableIdeaAlert(StockSageAlert(symbol: "X", kind: .newStrongSell, reason: "")) == false)
        #expect(Monitor.isPushableIdeaAlert(StockSageAlert(symbol: "X", kind: .flip, reason: "")) == false)
    }

    /// End-to-end regression pin for finding 2: chains the exact production functions
    /// `checkIdeaAlerts` uses internally (`ideaAlertRecommendation` → `evaluate` →
    /// `isPushableIdeaAlert`) to prove a tracked LONG idea's target-hit and a tracked SHORT
    /// idea's stop-breach both produce a pushable notification — the documented feature
    /// (StockSageAlertDecision's header) that, before this fix, had zero production callers.
    @Test func trackedIdeaStopAndTargetCrossingsProduceAPushableAlert() {
        func pushableAlert(action: TradeAdvice.Action, price: Double, priorPrice: Double,
                           stop: Double?, target: Double?) -> StockSageAlert? {
            let alert = StockSageAlertDecision.evaluate(
                symbol: "TST", recommendation: Monitor.ideaAlertRecommendation(for: action),
                price: price, priorPrice: priorPrice, stop: stop, target: target,
                lastAlertedRecommendation: nil)
            return Monitor.isPushableIdeaAlert(alert) ? alert : nil
        }

        let target = pushableAlert(action: .buy, price: 121, priorPrice: 115, stop: 90, target: 120)
        #expect(target?.kind == .targetHit)

        let stop = pushableAlert(action: .sell, price: 111, priorPrice: 105, stop: 110, target: 80)
        #expect(stop?.kind == .stopBreach)

        let noCross = pushableAlert(action: .strongBuy, price: 105, priorPrice: 100, stop: 90, target: 120)
        #expect(noCross == nil)
    }
}
