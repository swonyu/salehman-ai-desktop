import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Scan deltas ("New" / "was <Action>") — pure static deltas(), hand-derived

struct StockSageScanDeltaTests {

    private func idea(_ symbol: String, _ action: TradeAdvice.Action) -> StockSageIdea {
        StockSageIdea(
            symbol: symbol, market: symbol, price: 100,
            advice: TradeAdvice(action: action, conviction: 0.5, regime: .range, rationale: [],
                                stopPrice: nil, targetPrice: nil, suggestedWeight: 0.05, caveat: "x"),
            spark: [])
    }

    @Test func newSymbolAbsentFromPreviousIsNew() {
        let current = [idea("AAA", .buy), idea("BBB", .hold)]
        let previous = ["BBB": "Hold"]
        let result = StockSageScanDelta.deltas(current: current, previous: previous)
        #expect(result.count == 1)
        #expect(result["AAA"] == .new)
        #expect(result["BBB"] == nil)
    }

    @Test func changedActionIsActionChangedWithRightPrevious() {
        let current = [idea("AAPL", .buy)]
        let previous = ["AAPL": "Hold"]
        let result = StockSageScanDelta.deltas(current: current, previous: previous)
        #expect(result["AAPL"] == .actionChanged(previous: "Hold"))
    }

    @Test func unchangedActionIsAbsentFromResult() {
        let current = [idea("NVDA", .strongBuy)]
        let previous = ["NVDA": "Strong Buy"]
        let result = StockSageScanDelta.deltas(current: current, previous: previous)
        #expect(result.isEmpty)
    }

    @Test func symbolMatchIsCaseInsensitive() {

        let unchanged = StockSageScanDelta.deltas(current: [idea("btc-usd", .strongBuy)],
                                                   previous: ["BTC-USD": "Strong Buy"])
        #expect(unchanged.isEmpty)

        let changed = StockSageScanDelta.deltas(current: [idea("btc-usd", .buy)],
                                                 previous: ["BTC-USD": "Strong Buy"])
        #expect(changed["btc-usd"] == .actionChanged(previous: "Strong Buy"))
    }

    @Test func emptyPreviousIsEmptyResultFirstRunRule() {
        let current = [idea("AAA", .buy), idea("BBB", .hold)]
        let result = StockSageScanDelta.deltas(current: current, previous: [:])
        #expect(result.isEmpty)
    }

    // MARK: - DEG-01: carry-forward baseline for missing-but-tracked symbols

    @Test func missingButTrackedSymbolCarriesForwardPriorBaseline() {
        let previous = ["A": "Buy", "B": "Hold"]
        let ranked = [idea("A", .buy)]
        let missing = ["B"]
        let next = StockSageScanDelta.nextBaseline(ranked: ranked, missingButTracked: missing, previous: previous)
        #expect(next == ["A": "Buy", "B": "Hold"])

        let followUpCurrent = [idea("A", .buy), idea("B", .hold)]
        let followUpDeltas = StockSageScanDelta.deltas(current: followUpCurrent, previous: next)
        #expect(followUpDeltas["B"] == nil)
    }

    @Test func missingButTrackedSymbolWithNoPriorEntryStaysAbsent() {

        let previous = ["A": "Buy"]
        let ranked = [idea("A", .buy)]
        let missing = ["C"]
        let next = StockSageScanDelta.nextBaseline(ranked: ranked, missingButTracked: missing, previous: previous)
        #expect(next == ["A": "Buy"])
    }

    // MARK: - Chunked-scan shape: delta-baseline computed ONCE over the ACCUMULATED full-scan

    @Test func chunkedScanDeltaBaselineComputedOnceOverAccumulatedResult() {
        let previous = ["A": "Hold", "B": "Buy", "C": "Sell"]

        let ranked = [idea("A", .buy), idea("B", .buy)]
        let missing = ["C"]

        let deltas = StockSageScanDelta.deltas(current: ranked, previous: previous)
        #expect(deltas.count == 1)
        #expect(deltas["A"] == .actionChanged(previous: "Hold"))
        #expect(deltas["B"] == nil)
        #expect(deltas["C"] == nil)

        let next = StockSageScanDelta.nextBaseline(ranked: ranked, missingButTracked: missing, previous: previous)
        #expect(next == ["A": "Buy", "B": "Buy", "C": "Sell"])

        let followUpRanked = [idea("A", .buy), idea("B", .buy), idea("C", .sell)]
        let followUpDeltas = StockSageScanDelta.deltas(current: followUpRanked, previous: next)
        #expect(followUpDeltas.isEmpty)
    }
}
