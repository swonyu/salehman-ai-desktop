import Testing
import Foundation
@testable import Salehman_AI

// MARK: - cancelledScanCommit — the reduced, honest commit a cancelled scan runs when at least

struct StockSageCancelHonestyTests {

    @Test func nothingPublishedIsATrueNoOp() {

        let commit = StockSageStore.cancelledScanCommit(
            universe: ["AAPL", "MSFT"],
            publishedBoardSymbols: [],
            stillTracked: ["AAPL", "MSFT"])
        #expect(commit == nil)
    }

    @Test func onePublishedChunkNamesTheUnscannedRemainder() {

        let commit = StockSageStore.cancelledScanCommit(
            universe: ["AAPL", "MSFT", "^GSPC", "nvda"],
            publishedBoardSymbols: ["AAPL"],
            stillTracked: ["AAPL", "MSFT", "^GSPC", "NVDA"])
        #expect(commit != nil)
        #expect(commit?.ideasMissing == ["MSFT", "nvda"])

        #expect(commit?.scanDeltas.isEmpty == true)
    }

    @Test func symbolRemovedMidScanIsDroppedNotBannered() {

        let commit = StockSageStore.cancelledScanCommit(
            universe: ["AAPL", "GONE"],
            publishedBoardSymbols: [],
            stillTracked: ["AAPL"])

        #expect(commit == nil)

        let published = StockSageStore.cancelledScanCommit(
            universe: ["AAPL", "GONE"],
            publishedBoardSymbols: ["AAPL"],
            stillTracked: ["AAPL"])
        #expect(published?.ideasMissing == [])
        #expect(!(published?.ideasMissing.contains("GONE") ?? true))
    }

    @Test func everyAttemptedSymbolPublishedLeavesNothingMissing() {

        let commit = StockSageStore.cancelledScanCommit(
            universe: ["AAPL", "MSFT"],
            publishedBoardSymbols: ["AAPL", "MSFT"],
            stillTracked: ["AAPL", "MSFT"])
        #expect(commit?.ideasMissing == [])
        #expect(commit?.scanDeltas.isEmpty == true)
    }
}

// MARK: - cancelSaveDecision — the non-destructive CANCEL-01 fix (round-2, 2026-07-08). Pins the

struct StockSageCancelSaveDecisionTests {

    /// One-bar placeholder history — `cancelSaveDecision` never reads bar contents, only keys.
    private func h(_ symbol: String) -> StockSagePriceHistory {
        StockSagePriceHistory(symbol: symbol, dates: [Date(timeIntervalSince1970: 0)],
                              opens: [1], highs: [1], lows: [1], closes: [1], volumes: [1])
    }

    private let today = 20_000
    private let yesterday = 19_999

    @Test func sameDayCancelMergesOverThePriorCacheNeverShrinkingIt() {

        let prior = ["AAPL": h("stale-AAPL"), "MSFT": h("MSFT"), "GOOGL": h("GOOGL")]
        let accumulated = ["AAPL": h("fresh-AAPL")]
        let result = StockSageStore.cancelSaveDecision(
            priorCacheSymbols: Set(prior.keys), priorCacheSavedAtDayKey: today,
            accumulated: accumulated, priorCacheHistories: prior, nowDayKey: today)
        #expect(result != nil)
        #expect(Set((result ?? [:]).keys) == ["AAPL", "MSFT", "GOOGL"])
        #expect(result?["AAPL"]?.symbol == "fresh-AAPL")
    }

    @Test func crossDaySupersetSavesTheAccumulatedSetAlone() {

        let prior = ["AAPL": h("AAPL"), "MSFT": h("MSFT")]
        let accumulated = ["AAPL": h("AAPL"), "MSFT": h("MSFT"), "GOOGL": h("GOOGL")]
        let result = StockSageStore.cancelSaveDecision(
            priorCacheSymbols: Set(prior.keys), priorCacheSavedAtDayKey: yesterday,
            accumulated: accumulated, priorCacheHistories: prior, nowDayKey: today)
        #expect(result != nil)
        #expect(Set((result ?? [:]).keys) == ["AAPL", "MSFT", "GOOGL"])
    }

    @Test func crossDayNonSupersetSkipsTheSaveEntirely() {

        let prior = ["AAPL": h("AAPL"), "MSFT": h("MSFT"), "GOOGL": h("GOOGL")]
        let accumulated = ["AAPL": h("AAPL")]
        let result = StockSageStore.cancelSaveDecision(
            priorCacheSymbols: Set(prior.keys), priorCacheSavedAtDayKey: yesterday,
            accumulated: accumulated, priorCacheHistories: prior, nowDayKey: today)
        #expect(result == nil)
    }

    @Test func nilPriorCacheAlwaysSavesTheAccumulatedSet() {

        let accumulated = ["AAPL": h("AAPL")]
        let result = StockSageStore.cancelSaveDecision(
            priorCacheSymbols: [], priorCacheSavedAtDayKey: nil,
            accumulated: accumulated, priorCacheHistories: [:], nowDayKey: today)
        #expect(result != nil)
        #expect(Set((result ?? [:]).keys) == ["AAPL"])
    }

    @Test func emptyAccumulatedNeverTriggersASave() {

        let result = StockSageStore.cancelSaveDecision(
            priorCacheSymbols: ["AAPL"], priorCacheSavedAtDayKey: today,
            accumulated: [:], priorCacheHistories: ["AAPL": h("AAPL")], nowDayKey: today)
        #expect(result == nil)
    }
}
