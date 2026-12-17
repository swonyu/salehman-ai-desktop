import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Chunked progressive scan — pure infra (PLAN_2026-07-08_equity2000.md Stage 1)

struct StockSageScanChunkingTests {

    // MARK: 1. Pure chunking — boundaries + order preservation

    @Test func chunksSingleChunkWhenUnderSize() {

        let defs = Array(0..<210)
        let chunks = StockSageScanChunking.chunks(defs, size: 250)
        #expect(chunks.count == 1)
        #expect(chunks[0].count == 210)
        #expect(chunks[0] == defs)
    }

    @Test func chunksSplitsAtBoundariesPreservingOrder() {

        let defs = Array(0..<210)
        let chunks = StockSageScanChunking.chunks(defs, size: 100)
        #expect(chunks.count == 3)
        #expect(chunks[0] == Array(0..<100))
        #expect(chunks[1] == Array(100..<200))
        #expect(chunks[2] == Array(200..<210))

        #expect(chunks.flatMap { $0 } == defs)
    }

    @Test func chunksEmptyInputIsEmptyOutput() {
        #expect(StockSageScanChunking.chunks([Int](), size: 250).isEmpty)
    }

    @Test func chunksExactMultipleOfSizeHasNoTrailingEmptyChunk() {

        let defs = Array(0..<501)
        let chunks = StockSageScanChunking.chunks(defs, size: 250)
        #expect(chunks.count == 3)
        #expect(chunks[0].count == 250)
        #expect(chunks[1].count == 250)
        #expect(chunks[2].count == 1)
    }

    @Test func chunksExactMultipleHasNoEmptyTrailingChunk() {

        let defs = Array(0..<5)
        let chunks = StockSageScanChunking.chunks(defs, size: 5)
        #expect(chunks.count == 1)
        #expect(chunks[0].count == 5)
    }

    @Test func chunksNonPositiveSizeTreatedAsOne() {

        let defs = [10, 20, 30]
        let chunks = StockSageScanChunking.chunks(defs, size: 0)
        #expect(chunks.count == 3)
        #expect(chunks.allSatisfy { $0.count == 1 })
        #expect(chunks.flatMap { $0 } == defs)
    }

    @Test func chunksHeadIsAlwaysFirstChunkSaudiFirstOrderingPreserved() {

        let universe = ["2222.SR", "1120.SR", "AAPL", "MSFT", "GOOGL"]
        let chunks = StockSageScanChunking.chunks(universe, size: 2)
        #expect(chunks[0] == ["2222.SR", "1120.SR"])
        #expect(chunks[1] == ["AAPL", "MSFT"])
        #expect(chunks[2] == ["GOOGL"])
    }

    // MARK: 2. Merge-equivalence — chunked merge == single-shot buildIdeas

    /// Minimal non-index StockSageSymbol.
    private func equitySym(_ s: String) -> StockSageSymbol { StockSageSymbol(symbol: s, market: "TEST") }

    private func trendingHistory(_ sym: String, slope: Double, bars: Int = 260) -> StockSagePriceHistory {
        let closes = (0..<bars).map { 100.0 + Double($0) * slope }
        let dates = (0..<bars).map { Date(timeIntervalSince1970: Double($0) * 86_400) }
        return StockSagePriceHistory(symbol: sym, dates: dates, opens: closes,
                                     highs: closes.map { $0 * 1.005 }, lows: closes.map { $0 * 0.995 },
                                     closes: closes, volumes: closes.map { _ in 100_000 })
    }

    @Test func chunkedMergeEqualsSingleShotBuildIdeasAtNUnder250() async {

        let symbols = ["UP1", "UP2", "UP3", "DOWN1", "DOWN2", "DOWN3"]
        var histories: [String: StockSagePriceHistory] = [:]
        for s in ["UP1", "UP2", "UP3"] { histories[s] = trendingHistory(s, slope: 0.6) }
        for s in ["DOWN1", "DOWN2", "DOWN3"] { histories[s] = trendingHistory(s, slope: -0.6) }
        let defs = symbols.map { equitySym($0) }

        let singleShotBuilt = await StockSageStore.buildIdeas(defs: defs, histories: histories)
        let singleShot = singleShotBuilt.sorted { StockSageStore.rankScore($0.advice) > StockSageStore.rankScore($1.advice) }
        #expect(singleShot.count == 6)

        let chunks = StockSageScanChunking.chunks(defs, size: 3)
        #expect(chunks.count == 2)
        var merged: [StockSageIdea] = []
        for chunk in chunks {
            let built = await StockSageStore.buildIdeas(defs: chunk, histories: histories)
            merged = StockSageScanChunking.mergeChunk(current: merged, newlyBuilt: built, rankScore: StockSageStore.rankScore)
        }
        #expect(merged.count == 6)

        #expect(merged.map(\.symbol) == singleShot.map(\.symbol))
        for (a, b) in zip(merged, singleShot) {
            #expect(a.symbol == b.symbol)
            #expect(a.advice.action == b.advice.action)
            #expect(abs(a.advice.conviction - b.advice.conviction) < 1e-9)
        }
    }

    // MARK: 2a. Retry-chunking equivalence (review round-2 finding 3): retryFailedIdeas now

    @Test func chunkedRetryEqualsOldSingleShotRetryMergeAtNUnder250() async {

        func existingIdea(_ symbol: String) -> StockSageIdea {
            StockSageIdea(symbol: symbol, market: symbol, price: 100,
                         advice: TradeAdvice(action: .hold, conviction: 0.1, regime: .range,
                                            rationale: [], stopPrice: nil, targetPrice: nil,
                                            suggestedWeight: 0, caveat: "x"),
                         spark: [])
        }
        let existingBoard = [existingIdea("SPY"), existingIdea("QQQ")]

        let missingSymbols = ["UP1", "UP2", "UP3", "DOWN1", "DOWN2", "DOWN3"]
        var histories: [String: StockSagePriceHistory] = [:]
        for s in ["UP1", "UP2", "UP3"] { histories[s] = trendingHistory(s, slope: 0.6) }
        for s in ["DOWN1", "DOWN2", "DOWN3"] { histories[s] = trendingHistory(s, slope: -0.6) }
        let defs = missingSymbols.map { equitySym($0) }

        let oldBuilt = await StockSageStore.buildIdeas(defs: defs, histories: histories)
        let oldReplaced = StockSageScanChunking.mergeChunk(current: existingBoard, newlyBuilt: oldBuilt,
                                                            rankScore: StockSageStore.rankScore)
        let oldMerged = oldReplaced.sorted { StockSageStore.rankScore($0.advice) > StockSageStore.rankScore($1.advice) }
        #expect(oldMerged.count == 8)

        let chunks = StockSageScanChunking.chunks(defs, size: 3)
        #expect(chunks.count == 2)
        var chunkedMerged = existingBoard
        for chunk in chunks {
            let built = await StockSageStore.buildIdeas(defs: chunk, histories: histories)
            chunkedMerged = StockSageScanChunking.mergeChunk(current: chunkedMerged, newlyBuilt: built,
                                                             rankScore: StockSageStore.rankScore)
        }
        chunkedMerged = chunkedMerged.sorted { StockSageStore.rankScore($0.advice) > StockSageStore.rankScore($1.advice) }
        #expect(chunkedMerged.count == 8)

        #expect(chunkedMerged.map(\.symbol) == oldMerged.map(\.symbol))
        for (a, b) in zip(chunkedMerged, oldMerged) {
            #expect(a.symbol == b.symbol)
            #expect(a.advice.action == b.advice.action)
            #expect(abs(a.advice.conviction - b.advice.conviction) < 1e-9)
        }

        #expect(chunkedMerged.contains { $0.symbol == "SPY" })
        #expect(chunkedMerged.contains { $0.symbol == "QQQ" })
    }

    @Test func mergeChunkReplacesBySymbolCaseInsensitive() {
        func idea(_ symbol: String, _ action: TradeAdvice.Action, conviction: Double = 0.5) -> StockSageIdea {
            StockSageIdea(symbol: symbol, market: symbol, price: 100,
                         advice: TradeAdvice(action: action, conviction: conviction, regime: .range,
                                            rationale: [], stopPrice: nil, targetPrice: nil,
                                            suggestedWeight: 0.05, caveat: "x"),
                         spark: [])
        }

        let current = [idea("AAPL", .hold), idea("MSFT", .sell, conviction: 0.2)]
        let newlyBuilt = [idea("aapl", .buy, conviction: 0.5)]
        let merged = StockSageScanChunking.mergeChunk(current: current, newlyBuilt: newlyBuilt, rankScore: StockSageStore.rankScore)
        #expect(merged.count == 2)
        #expect(merged[0].symbol == "aapl")
        #expect(merged[0].advice.action == .buy)
        #expect(merged.filter { $0.symbol.uppercased() == "AAPL" }.count == 1)
    }

    @Test func mergeChunkNoOpWhenNewlyBuiltEmpty() {
        func idea(_ symbol: String) -> StockSageIdea {
            StockSageIdea(symbol: symbol, market: symbol, price: 100,
                         advice: TradeAdvice(action: .hold, conviction: 0.1, regime: .range,
                                            rationale: [], stopPrice: nil, targetPrice: nil,
                                            suggestedWeight: 0, caveat: "x"),
                         spark: [])
        }
        let current = [idea("AAPL"), idea("MSFT")]
        let merged = StockSageScanChunking.mergeChunk(current: current, newlyBuilt: [], rankScore: StockSageStore.rankScore)
        #expect(merged == current)
    }

    // MARK: 2b. preScanBoard semantic — alerts must key off the state BEFORE the chunk loop's

    @Test func alertsFireAcrossAChunkedScanOnlyWhenComparedToThePreScanSnapshot() {
        func idea(_ symbol: String, _ action: TradeAdvice.Action, price: Double = 100) -> StockSageIdea {
            StockSageIdea(symbol: symbol, market: symbol, price: price,
                         advice: TradeAdvice(action: action, conviction: 0.6, regime: .range,
                                            rationale: [], stopPrice: nil, targetPrice: nil,
                                            suggestedWeight: 0.05, caveat: "x"),
                         spark: [])
        }

        let preScanBoard = [idea("AAPL", .hold)]

        var midLoopBoard = preScanBoard
        midLoopBoard = StockSageScanChunking.mergeChunk(current: midLoopBoard, newlyBuilt: [idea("AAPL", .strongBuy)],
                                                        rankScore: StockSageStore.rankScore)

        let finalRanked = StockSageScanChunking.mergeChunk(current: midLoopBoard, newlyBuilt: [idea("MSFT", .hold)],
                                                           rankScore: StockSageStore.rankScore)

        let buggyAlerts = StockSageAlerts.detect(previous: midLoopBoard, current: finalRanked)
        #expect(buggyAlerts.isEmpty)

        let fixedAlerts = StockSageAlerts.detect(previous: preScanBoard, current: finalRanked)
        #expect(fixedAlerts.count == 1)
        #expect(fixedAlerts.first?.kind == .flipBullish)
        #expect(fixedAlerts.first?.symbol == "AAPL")
    }

    @Test func alertsSkippedOnFirstEverScanWhenPreScanBoardIsEmpty() {

        func idea(_ symbol: String, _ action: TradeAdvice.Action) -> StockSageIdea {
            StockSageIdea(symbol: symbol, market: symbol, price: 100,
                         advice: TradeAdvice(action: action, conviction: 0.6, regime: .range,
                                            rationale: [], stopPrice: nil, targetPrice: nil,
                                            suggestedWeight: 0.05, caveat: "x"),
                         spark: [])
        }
        let finalRanked = StockSageScanChunking.mergeChunk(current: [], newlyBuilt: [idea("AAPL", .strongBuy)],
                                                           rankScore: StockSageStore.rankScore)
        #expect(StockSageAlerts.detect(previous: [], current: finalRanked).isEmpty)
    }

    // MARK: 3. Staleness-partition — same-day cached vs stale

    /// Build a minimal HistoryCache with one entry whose newest bar date is `newestBar`.
    private func cache(savedAt: Date, symbol: String = "AAPL", newestBar: Date) -> StockSageHistoryCache {
        let entry = StockSageHistoryCache.Entry(symbol: symbol, dates: [newestBar],
                                                 opens: [100], highs: [101], lows: [99], closes: [100], volumes: [1000])
        return StockSageHistoryCache(schemaVersion: StockSageHistoryCache.currentSchemaVersion, entries: [entry], savedAt: savedAt)
    }

    private let iso = ISO8601DateFormatter()

    @Test func partitionServesFromCacheWhenSameUTCDayAndFresh() {

        let now = iso.date(from: "2026-07-08T12:00:00Z")!
        let savedAt = iso.date(from: "2026-07-08T09:00:00Z")!
        let c = cache(savedAt: savedAt, newestBar: savedAt)
        let (fromCache, toFetch) = StockSageScanChunking.partitionByCacheFreshness(symbols: ["AAPL"], cache: c, now: now)
        #expect(fromCache == ["AAPL"])
        #expect(toFetch.isEmpty)
    }

    @Test func partitionFetchesWhenCacheSavedPreviousUTCDay() {

        let now = iso.date(from: "2026-07-08T12:00:00Z")!
        let savedAt = iso.date(from: "2026-07-07T23:00:00Z")!
        let c = cache(savedAt: savedAt, newestBar: savedAt)
        let (fromCache, toFetch) = StockSageScanChunking.partitionByCacheFreshness(symbols: ["AAPL"], cache: c, now: now)
        #expect(fromCache.isEmpty)
        #expect(toFetch == ["AAPL"])
    }

    @Test func partitionFetchesWhenSameDayCacheButSymbolEntryStale() {

        let now = iso.date(from: "2026-07-08T12:00:00Z")!
        let savedAt = iso.date(from: "2026-07-08T09:00:00Z")!
        let staleNewestBar = iso.date(from: "2026-06-28T09:00:00Z")!
        let c = cache(savedAt: savedAt, newestBar: staleNewestBar)
        let (fromCache, toFetch) = StockSageScanChunking.partitionByCacheFreshness(symbols: ["AAPL"], cache: c, now: now)
        #expect(fromCache.isEmpty)
        #expect(toFetch == ["AAPL"])
    }

    @Test func partitionFetchesEverythingWhenCacheIsNil() {

        let (fromCache, toFetch) = StockSageScanChunking.partitionByCacheFreshness(
            symbols: ["AAPL", "MSFT"], cache: nil, now: Date())
        #expect(fromCache.isEmpty)
        #expect(toFetch == ["AAPL", "MSFT"])
    }

    @Test func partitionPreservesInputOrderAcrossBothBuckets() {
        let now = iso.date(from: "2026-07-08T12:00:00Z")!
        let savedAt = iso.date(from: "2026-07-08T09:00:00Z")!

        let c = cache(savedAt: savedAt, symbol: "AAPL", newestBar: savedAt)
        let (fromCache, toFetch) = StockSageScanChunking.partitionByCacheFreshness(
            symbols: ["AAPL", "MSFT"], cache: c, now: now)
        #expect(fromCache == ["AAPL"])
        #expect(toFetch == ["MSFT"])
    }

    // MARK: 4. Fallback trigger math — <30% on chunk-beyond-first stops, chunk 0 exempt

    @Test func shouldThrottleTrueJustBelow30PercentOnLaterChunk() {

        #expect(StockSageScanChunking.shouldThrottle(chunkIndex: 1, priced: 74, attempted: 250))
    }

    @Test func shouldThrottleFalseAtExactly30PercentOnLaterChunk() {

        #expect(!StockSageScanChunking.shouldThrottle(chunkIndex: 1, priced: 75, attempted: 250))
    }

    @Test func shouldThrottleFalseOnFirstChunkRegardlessOfCoverage() {

        #expect(!StockSageScanChunking.shouldThrottle(chunkIndex: 0, priced: 0, attempted: 250))
    }

    @Test func shouldThrottleFalseWhenNothingAttemptedThisChunk() {

        #expect(StockSageScanChunking.chunkCoverage(priced: 0, attempted: 0) == 1.0)
        #expect(!StockSageScanChunking.shouldThrottle(chunkIndex: 2, priced: 0, attempted: 0))
    }

    @Test func shouldThrottleTrueOnThirdChunkTooLowCoverage() {

        #expect(StockSageScanChunking.shouldThrottle(chunkIndex: 2, priced: 10, attempted: 250))
    }
}
