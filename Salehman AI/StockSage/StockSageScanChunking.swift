import Foundation

// MARK: - Chunked progressive scan — pure infrastructure (PLAN_2026-07-08_equity2000.md Stage 1)

nonisolated enum StockSageScanChunking {

    static let chunkSize = 250

    nonisolated static func chunks<T>(_ defs: [T], size: Int = chunkSize) -> [[T]] {
        guard !defs.isEmpty else { return [] }
        let step = Swift.max(1, size)
        return stride(from: 0, to: defs.count, by: step).map {
            Array(defs[$0 ..< Swift.min($0 + step, defs.count)])
        }
    }

    nonisolated static func chunkCoverage(priced: Int, attempted: Int) -> Double {
        guard attempted > 0 else { return 1 }
        return Double(priced) / Double(attempted)
    }

    nonisolated static func shouldThrottle(chunkIndex: Int, priced: Int, attempted: Int,
                                           threshold: Double = 0.30) -> Bool {
        guard chunkIndex > 0 else { return false }
        return chunkCoverage(priced: priced, attempted: attempted) < threshold
    }

    // MARK: Cache-aware skip (plan step 3)

    nonisolated static func utcDayKey(_ d: Date) -> Int { Int((d.timeIntervalSince1970 / 86_400).rounded(.down)) }

    nonisolated static func isCacheFreshForToday(symbol: String, cache: StockSageHistoryCache, now: Date) -> Bool {
        guard utcDayKey(cache.savedAt) == utcDayKey(now) else { return false }
        return !cache.isStale(symbol: symbol, asOf: now)
    }

    nonisolated static func partitionByCacheFreshness(symbols: [String], cache: StockSageHistoryCache?,
                                                       now: Date = Date()) -> (fromCache: [String], toFetch: [String]) {
        guard let cache else { return ([], symbols) }
        var fromCache: [String] = [], toFetch: [String] = []
        for s in symbols {
            if isCacheFreshForToday(symbol: s, cache: cache, now: now) { fromCache.append(s) } else { toFetch.append(s) }
        }
        return (fromCache, toFetch)
    }

    // MARK: Chunk merge (shared by BOTH the chunked scan's per-chunk loop AND

    /// Merge one chunk's freshly-built ideas into the running board: REPLACE any existing entry
    /// for the same symbol (case-insensitive), then re-sort by `rankScore`. Pure — `rankScore`
    /// is injected so this stays independent of `StockSageStore`. Callers that need additional
    /// filtering (e.g. `retryFailedIdeas`'s `stillTracked` reconcile) apply it AFTER this
    /// returns — this function only ever does the replace-and-resort, nothing tracked-set-aware.
    nonisolated static func mergeChunk(current: [StockSageIdea], newlyBuilt: [StockSageIdea],
                                       rankScore: (TradeAdvice) -> Double) -> [StockSageIdea] {
        guard !newlyBuilt.isEmpty else { return current }
        let newSyms = Set(newlyBuilt.map { $0.symbol.uppercased() })
        return (current.filter { !newSyms.contains($0.symbol.uppercased()) } + newlyBuilt)
            .sorted { rankScore($0.advice) > rankScore($1.advice) }
    }
}
