import Foundation
import Combine

struct StockSageIdea: Sendable, Equatable, Identifiable {
    let symbol: String
    let market: String
    let price: Double
    let advice: TradeAdvice
    /// Downsampled recent closes for the inline sparkline (newest last).
    let spark: [Double]

    let dailyMove: Double?
    /// Annualized realized volatility from the RAW daily closes (not the down-sampled spark, which
    /// would overstate it). Lets the allocator vol-target like the advisor does. nil ⇒ no shrink.
    let realizedVol: Double?
    var id: String { symbol }

    let volRegime: VolRegime?

    let generatedAt: Date?

    let momentumQuality: Double?

    let recentExtreme: SparkSeries.Extreme?

    let recentExtremeSpan: Int?

    let priceAsOf: Date?

    nonisolated init(symbol: String, market: String, price: Double, advice: TradeAdvice,
                     spark: [Double], dailyMove: Double? = nil, realizedVol: Double? = nil,
                     volRegime: VolRegime? = nil, generatedAt: Date? = nil,
                     momentumQuality: Double? = nil, recentExtreme: SparkSeries.Extreme? = nil,
                     recentExtremeSpan: Int? = nil, priceAsOf: Date? = nil) {
        self.symbol = symbol; self.market = market; self.price = price
        self.advice = advice; self.spark = spark; self.dailyMove = dailyMove
        self.realizedVol = realizedVol; self.volRegime = volRegime; self.generatedAt = generatedAt
        self.momentumQuality = momentumQuality; self.recentExtreme = recentExtreme
        self.recentExtremeSpan = recentExtremeSpan; self.priceAsOf = priceAsOf
    }
}

// MARK: - StockSageStore

@MainActor
final class StockSageStore: ObservableObject {
    static let shared = StockSageStore()

    @Published private(set) var symbols: [StockSageSymbol] = []

    @Published private(set) var infraFX: [String: Double] = [:]

    @Published private(set) var isSampleData = true

    @Published private(set) var loadedFromCache = false
    /// When the cached snapshot was saved (for an honest "last good as of …" label).
    @Published private(set) var cacheSavedAt: Date?

    /// When the last successful live refresh completed (nil = still on the sample
    /// seed). Drives the "updated HH:mm" status in the Markets header.
    @Published private(set) var lastUpdated: Date?

    @Published private(set) var quoteAsOf: Date?

    static func closeableQuoteAsOf(_ symbols: [StockSageSymbol]) -> Date? {
        symbols.filter { StockSageAllocation.assetClass($0.symbol) != "Crypto" }
            .compactMap { $0.latest?.marketTime }.max()
    }
    var closeableQuoteAsOf: Date? { Self.closeableQuoteAsOf(symbols) }
    /// True while a live fetch is in flight — spins the refresh control.
    @Published private(set) var isRefreshing = false
    /// Human-readable reason the last refresh produced no live data (offline,
    /// web access off, feed unreachable). nil when the feed is healthy.
    @Published private(set) var feedError: String?

    @Published private(set) var ideas: [StockSageIdea] = []
    @Published private(set) var isLoadingIdeas = false
    /// Live fetch progress during refreshIdeas: (current, total) symbol count. nil when idle.
    /// UNIT: `current` counts symbols ATTEMPTED so far (cache-served + fetch-attempted,
    /// hit or miss) — NOT symbols successfully priced. Monotonically non-decreasing within a
    /// scan by construction (see `performRefreshIdeas`'s `attemptedSoFar`/`priorAttempted`);
    /// do not feed a priced-only count into this without re-checking that invariant.
    @Published private(set) var ideasProgress: (current: Int, total: Int)?

    private var ideasRefreshTask: Task<Void, Never>?
    @Published private(set) var ideasUpdated: Date?
    @Published private(set) var ideasError: String?

    @Published private(set) var scanDeltas: [String: ScanDelta] = [:]
    /// Symbols the last analysis couldn't fetch history for (feed miss / rate-limit) —
    /// surfaced so the board never silently ranks on a partial universe.
    @Published private(set) var ideasMissing: [String] = []

    @Published private(set) var scanThrottled = false

    @Published private(set) var lastScanCancelled = false

    @Published var alertsEnabled = false
    @Published private(set) var alerts: [IdeaAlert] = []
    private static let maxAlerts = 50

    func clearAlerts() { alerts = [] }

    @Published private(set) var userSymbols: [String] = []
    @Published private(set) var isAddingSymbol = false
    @Published private(set) var addSymbolError: String?
    private static let userSymbolsKey = "stocksage_user_symbols"
    private static let userMarketLabel = "★ My watchlist"

    @Published private(set) var priceAlerts: [PriceAlert] = []
    private static let priceAlertsKey = "stocksage_price_alerts"

    private init() {
        userSymbols = (UserDefaults.standard.array(forKey: Self.userSymbolsKey) as? [String]) ?? []
        priceAlerts = Self.loadPriceAlerts()
        seedSampleData()
        loadCachedQuotes()

        if let snap = StockSageConvictionCalibration.Snapshot.load() {
            backtestConvictionCalibration = snap.calibration
            persistedCalibrationSnapshot = snap
        }

        if !Self.isRunningTests, Self.shouldAutoFit(snapshot: persistedCalibrationSnapshot, now: Date()) {
            Task {
                let cache = await Task.detached { StockSageHistoryCache.load() }.value
                guard let cache else { return }
                let hist = cache.priceHistories()
                await self.autoFitCalibration(histories: hist, benchmark: hist["^GSPC"],
                                              source: "cache-offline-1y", dataAsOf: cache.savedAt)
            }
        }
    }

    // MARK: - Test-environment gate (F2, calibration runtime activation adversarial review)

    private nonisolated static var isRunningTests: Bool { NSClassFromString("XCTestCase") != nil }

    // MARK: Price alerts (user-set target levels)

    private static func loadPriceAlerts() -> [PriceAlert] {
        guard let data = UserDefaults.standard.data(forKey: priceAlertsKey),
              let decoded = try? JSONDecoder().decode([PriceAlert].self, from: data) else { return [] }
        return decoded
    }

    private func savePriceAlerts() {
        if let data = try? JSONEncoder().encode(priceAlerts) {
            UserDefaults.standard.set(data, forKey: Self.priceAlertsKey)
        }
    }

    func addPriceAlert(symbol: String, target: Double, direction: PriceAlert.Direction) {
        let up = symbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !up.isEmpty, target > 0 else { return }

        guard !priceAlerts.contains(where: {
            $0.isArmed && $0.symbol == up && $0.target == target && $0.direction == direction
        }) else { return }
        priceAlerts.append(PriceAlert(symbol: up, target: target, direction: direction))
        savePriceAlerts()
    }

    func removePriceAlert(_ id: UUID) {
        priceAlerts.removeAll { $0.id == id }
        savePriceAlerts()
    }

    /// Re-arm a triggered alert so it can fire again.
    func resetPriceAlert(_ id: UUID) {
        guard let i = priceAlerts.firstIndex(where: { $0.id == id }) else { return }
        priceAlerts[i].triggeredAt = nil
        savePriceAlerts()
    }

    /// Mark alerts triggered (one-shot). Called by the Monitor after it fires them.
    func markPriceAlertsTriggered(_ ids: [UUID], at when: Date = Date()) {
        guard !ids.isEmpty else { return }
        let set = Set(ids)
        for i in priceAlerts.indices where set.contains(priceAlerts[i].id) {
            priceAlerts[i].triggeredAt = when
        }
        savePriceAlerts()
    }

    nonisolated static func reconcileNewListings(
        current: Set<String>, pricedQuotes: [String: StockSageQuoteService.LiveQuote]
    ) -> Set<String> {
        var result = current
        for (sym, q) in pricedQuotes {
            if q.isNewListing {
                result.insert(sym)
            } else {
                result.remove(sym)
            }
        }
        return result
    }

    func mergeLiveQuotes(_ quotes: [String: StockSageQuoteService.LiveQuote]) {
        guard !quotes.isEmpty else { return }
        symbols = symbols.map { s in
            guard let q = quotes[s.symbol.uppercased()], q.price > 0 else { return s }
            return StockSageSymbol(symbol: s.symbol, market: s.market, quotes: [
                StockSageQuote(price: q.previousClose, previousPrice: q.previousClose,
                               time: Date(timeIntervalSinceNow: -86_400)),
                StockSageQuote(price: q.price, previousPrice: q.previousClose, marketTime: q.marketTime),
            ])
        }

        let priced = quotes.filter { $0.value.price > 0 }
        newListings = Self.reconcileNewListings(current: newListings, pricedQuotes: priced)

        if let newest = quotes.values.compactMap(\.marketTime).max() {
            quoteAsOf = [quoteAsOf, newest].compactMap { $0 }.max()
        }
    }

    private func loadCachedQuotes() {
        guard let cache = StockSageQuoteCache.load(), !cache.entries.isEmpty else { return }
        let labels = Dictionary(trackedDefs().map { ($0.symbol.uppercased(), $0.market) },
                                uniquingKeysWith: { a, _ in a })
        symbols = cache.symbols(marketFor: { labels[$0.uppercased()] ?? Self.userMarketLabel })
        isSampleData = false
        loadedFromCache = true
        cacheSavedAt = cache.savedAt

        newListings = Set(cache.entries.filter(\.isNewListing).map { $0.symbol.uppercased() })
    }

    enum TrackedScope { case full, core }

    /// The FX pairs the engine needs for currency conversions of KEPT-universe names
    /// (post-restriction: `.SR` ⇒ SAR is the only non-USD currency). Fetched by
    /// `refreshInfraFX()`, consumed by MarketsView's `fxRatesToUSD` as the fallback when the
    /// pair isn't user-tracked. Legacy holdings in OTHER currencies keep the existing honest
    /// degradation (excluded from USD totals + disclosed as untracked).
    nonisolated static let infraFXSymbols = ["USDSAR=X"]

    /// Best-effort infra FX refresh (1 request; failure keeps the last known rate).
    private func refreshInfraFX() async {
        let quotes = await StockSageQuoteService.fetchQuotes(for: Self.infraFXSymbols)
        for (sym, q) in quotes where q.price > 0 { infraFX[sym.uppercased()] = q.price }
    }

    private func trackedDefs(scope: TrackedScope = .full) -> [StockSageSymbol] {
        var defs = scope == .full ? StockSageUniverse.worldwide : StockSageUniverse.core
        let known = Set(defs.map { $0.symbol.uppercased() })
        for s in userSymbols where !known.contains(s.uppercased()) {
            defs.append(StockSageSymbol(symbol: s, market: Self.userMarketLabel))
        }
        return defs
    }

    static func validateNewSymbol(_ raw: String, alreadyTracked: Set<String>) -> (symbol: String?, error: String?) {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !s.isEmpty else { return (nil, "Enter a ticker.") }
        guard s.count <= 20, !s.contains(" ") else { return (nil, "That doesn't look like a ticker.") }
        guard !alreadyTracked.contains(s) else { return (nil, "\(s) is already tracked.") }
        return (s, nil)
    }

    /// Validate a typed ticker against a LIVE quote; if it prices, add it to the
    /// persisted watchlist and show it immediately. Honest rejection otherwise.
    func addSymbol(_ raw: String) async {
        guard !isAddingSymbol else { return }
        let tracked = Set(userSymbols.map { $0.uppercased() })
            .union(StockSageUniverse.worldwide.map { $0.symbol.uppercased() })
        let validation = Self.validateNewSymbol(raw, alreadyTracked: tracked)
        guard let symbol = validation.symbol else { addSymbolError = validation.error; return }
        if let reason = ToolPolicy.webToolsDisabledReason() { addSymbolError = reason; return }

        isAddingSymbol = true
        addSymbolError = nil
        let quotes = await StockSageQuoteService.fetchQuotes(for: [symbol])
        isAddingSymbol = false
        guard let q = quotes[symbol] else {
            addSymbolError = "Couldn't find a tradeable price for “\(symbol)”. Check the ticker (e.g. AAPL, 2222.SR, BTC-USD)."
            return
        }
        userSymbols.append(symbol)
        UserDefaults.standard.set(userSymbols, forKey: Self.userSymbolsKey)

        let added = StockSageSymbol(symbol: symbol, market: Self.userMarketLabel, quotes: [
            StockSageQuote(price: q.previousClose, previousPrice: q.previousClose, time: Date(timeIntervalSinceNow: -86_400)),
            StockSageQuote(price: q.price, previousPrice: q.previousClose),
        ])
        symbols = symbols.filter { $0.symbol.uppercased() != symbol } + [added]

        newListings = Self.reconcileNewListings(current: newListings, pricedQuotes: [symbol: q])
    }

    /// Remove a user-added ticker (no-op for curated-universe symbols).
    func removeSymbol(_ symbol: String) {
        let up = symbol.uppercased()
        guard userSymbols.contains(where: { $0.uppercased() == up }) else { return }
        userSymbols.removeAll { $0.uppercased() == up }
        UserDefaults.standard.set(userSymbols, forKey: Self.userSymbolsKey)
        symbols = symbols.filter { $0.symbol.uppercased() != up }
    }

    func refreshIdeas() async {
        guard !isLoadingIdeas else { return }
        if let reason = ToolPolicy.webToolsDisabledReason() {
            ideasError = reason
            return
        }
        isLoadingIdeas = true
        defer { isLoadingIdeas = false }
        let task = Task { await self.performRefreshIdeas() }
        ideasRefreshTask = task

        await task.value
        ideasRefreshTask = nil
    }

    private func performRefreshIdeas() async {
        ideasError = nil
        scanThrottled = false
        lastScanCancelled = false
        let universe = trackedDefs()
        let total = universe.count
        ideasProgress = (current: 0, total: total)
        defer { ideasProgress = nil }

        let cache = await Task.detached { StockSageHistoryCache.load() }.value

        let cachePriceHistories = cache?.priceHistories() ?? [:]
        let cal = convictionCalibration
        let journalTrades = StockSageJournalStore.shared.trades

        let benchmark = await StockSageQuoteService.fetchHistory("^GSPC", range: "1y")
        await refreshInfraFX()
        guard !Task.isCancelled else { lastScanCancelled = true; return }

        let preScanBoard = ideas

        let scan = await runChunkedScan(defs: universe, total: total, startingRanked: [],
                                        cache: cache, cachePriceHistories: cachePriceHistories,
                                        benchmark: benchmark, calibration: cal, journalTrades: journalTrades,
                                        onThrottle: { [weak self] in self?.scanThrottled = true })

        let historyUniverse = Set(universe.map { $0.symbol.uppercased() })

        if scan.wasCancelled {
            lastScanCancelled = true

            if let toSave = Self.cancelSaveDecision(priorCacheSymbols: Set(cachePriceHistories.keys),
                                                     priorCacheSavedAtDayKey: cache.map { StockSageScanChunking.utcDayKey($0.savedAt) },
                                                     accumulated: scan.accumulatedHistories,
                                                     priorCacheHistories: cachePriceHistories,
                                                     nowDayKey: StockSageScanChunking.utcDayKey(Date())) {

                Task.detached { await StockSageHistoryCache.from(histories: toSave, universe: historyUniverse, savedAt: Date()).saveSerialized() }
            }

            let stillTracked = Set(trackedDefs().map { $0.symbol.uppercased() })
            let publishedBoardSymbols = Set(scan.ranked.map { $0.symbol.uppercased() })
            if let commit = Self.cancelledScanCommit(universe: universe.map(\.symbol),
                                                      publishedBoardSymbols: publishedBoardSymbols,
                                                      stillTracked: stillTracked) {
                ideasMissing = commit.ideasMissing
                scanDeltas = commit.scanDeltas
            }
            return
        }

        if scan.firstChunkTotallyFailed {
            ideasError = "Couldn't reach the market feed for analysis — try again."
            return
        }

        let ranked = scan.ranked
        let accumulatedHistories = scan.accumulatedHistories

        let historiesToSave = accumulatedHistories

        Task.detached { await StockSageHistoryCache.from(histories: historiesToSave, universe: historyUniverse, savedAt: Date()).saveSerialized() }

        let stillTracked = Set(trackedDefs().map { $0.symbol.uppercased() })
        let finalRanked = ranked.filter { stillTracked.contains($0.symbol.uppercased()) }
            .sorted { Self.rankScore($0.advice) > Self.rankScore($1.advice) }

        if alertsEnabled, !preScanBoard.isEmpty {
            let fired = StockSageAlerts.detect(previous: preScanBoard, current: finalRanked)
            if !fired.isEmpty { alerts = Array((fired + alerts).prefix(Self.maxAlerts)) }
        }

        let analyzed = Set(finalRanked.map { $0.symbol.uppercased() })

        let missing = Self.missingAfterScan(universe: universe.map(\.symbol),
                                            analyzed: analyzed, stillTracked: stillTracked)
        ideasMissing = missing

        let snapshotStore = StockSageScanSnapshotStore.shared
        scanDeltas = StockSageScanDelta.deltas(current: finalRanked, previous: snapshotStore.entries)

        let nextBaseline = StockSageScanDelta.nextBaseline(ranked: finalRanked, missingButTracked: missing,
                                                            previous: snapshotStore.entries)
        snapshotStore.save(entries: nextBaseline)
        ideas = finalRanked

        updatePaperTrades(ideas: finalRanked, histories: accumulatedHistories)

        Task { await refreshEarningsForTopIdeas() }

        Task { await refreshSeasonalityForTopIdeas() }
        ideasUpdated = Date()

        if !Self.isRunningTests {
            Task { await autoFitCalibration(histories: accumulatedHistories, benchmark: benchmark,
                                            source: "scan-offline-1y", dataAsOf: Date()) }
        }
    }

    func cancelIdeasRefresh() { ideasRefreshTask?.cancel() }

    /// Result of `runChunkedScan` — everything a caller needs to commit (or discard) the scan.
    private struct ChunkedScanResult {
        var ranked: [StockSageIdea]
        var accumulatedHistories: [String: StockSagePriceHistory]
        var scanThrottled: Bool
        var firstChunkTotallyFailed: Bool
        var wasCancelled: Bool
    }

    private func runChunkedScan(defs: [StockSageSymbol], total: Int, startingRanked: [StockSageIdea],
                                 cache: StockSageHistoryCache?, cachePriceHistories: [String: StockSagePriceHistory],
                                 benchmark: StockSagePriceHistory?, calibration: StockSageConvictionCalibration?,
                                 journalTrades: [TradeRecord], onThrottle: (() -> Void)? = nil) async -> ChunkedScanResult {
        let chunks = StockSageScanChunking.chunks(defs)
        var accumulatedHistories: [String: StockSagePriceHistory] = [:]
        var ranked = startingRanked
        var firstChunkTotallyFailed = false
        var attemptedSoFar = 0

        var throttled = false

        for (chunkIndex, chunkDefs) in chunks.enumerated() {
            guard !Task.isCancelled else { return ChunkedScanResult(ranked: ranked, accumulatedHistories: accumulatedHistories, scanThrottled: throttled, firstChunkTotallyFailed: false, wasCancelled: true) }

            let symbols = chunkDefs.map(\.symbol)
            let (fromCache, toFetch): ([String], [String]) = cache != nil
                ? StockSageScanChunking.partitionByCacheFreshness(symbols: symbols, cache: cache)
                : ([], symbols)
            var cachedHistories: [String: StockSagePriceHistory] = [:]
            for sym in fromCache {
                if let h = cachePriceHistories[sym.uppercased()] { cachedHistories[sym.uppercased()] = h }
            }

            let priorAttempted = attemptedSoFar + cachedHistories.count
            let chunkWork = Task { [weak self, cachedHistories] () -> (histories: [String: StockSagePriceHistory], built: [StockSageIdea]) in
                let fetched = await StockSageQuoteService.fetchHistories(for: toFetch, onProgress: { [weak self] n in
                    self?.ideasProgress = (current: priorAttempted + n, total: total)
                })
                let merged = cachedHistories.merging(fetched) { _, new in new }
                guard !merged.isEmpty else { return (merged, []) }
                let built = await Self.buildIdeas(defs: chunkDefs, histories: merged, benchmark: benchmark,
                                                  calibration: calibration, journalTrades: journalTrades)
                return (merged, built)
            }
            let chunkWatchdog = Task {
                try? await Task.sleep(for: .seconds(120))
                if !Task.isCancelled { chunkWork.cancel() }
            }
            let (chunkHistories, built) = await withTaskCancellationHandler {
                await chunkWork.value
            } onCancel: {
                chunkWork.cancel()
            }
            chunkWatchdog.cancel()
            let chunkTimedOut = chunkWork.isCancelled

            guard !Task.isCancelled else { return ChunkedScanResult(ranked: ranked, accumulatedHistories: accumulatedHistories, scanThrottled: throttled, firstChunkTotallyFailed: false, wasCancelled: true) }

            let attempted = symbols.count
            let priced = chunkHistories.count

            if chunkIndex == 0 {
                guard !chunkHistories.isEmpty else {
                    firstChunkTotallyFailed = true
                    break
                }
            } else if StockSageScanChunking.shouldThrottle(chunkIndex: chunkIndex, priced: priced, attempted: attempted) {
                throttled = true
                onThrottle?()
            }

            accumulatedHistories.merge(chunkHistories) { _, new in new }
            attemptedSoFar += attempted
            ideasProgress = (current: attemptedSoFar, total: total)

            if !built.isEmpty {
                ranked = StockSageScanChunking.mergeChunk(current: ranked, newlyBuilt: built, rankScore: Self.rankScore)
                ideas = ranked
            }

            if chunkTimedOut, !throttled { throttled = true; onThrottle?() }
            if chunkTimedOut || (chunkIndex > 0 && throttled) { break }
        }

        return ChunkedScanResult(ranked: ranked, accumulatedHistories: accumulatedHistories,
                                  scanThrottled: throttled, firstChunkTotallyFailed: firstChunkTotallyFailed,
                                  wasCancelled: false)
    }

    private func updatePaperTrades(ideas: [StockSageIdea], histories: [String: StockSagePriceHistory]) {
        let store = StockSagePaperTradeStore.shared
        guard store.enabled else { return }
        let (closes, opens) = StockSagePaperTrader.step(
            current: store.trades, ideas: ideas, histories: histories, openDate: Date(),
            costsFor: { StockSageNetEdge.defaultCosts(forSymbol: $0) })

        store.apply(closes: closes, opens: opens)

        var latestClose: [String: Double] = [:]
        for (sym, h) in histories {
            if let c = h.closes.last, c > 0 { latestClose[sym.uppercased()] = c }
        }
        store.updateScoreboard(latestClose: latestClose)
    }

    func retryFailedIdeas() async {
        guard !isLoadingIdeas, !ideasMissing.isEmpty else { return }
        if let reason = ToolPolicy.webToolsDisabledReason() { ideasError = reason; return }
        isLoadingIdeas = true
        defer { isLoadingIdeas = false }
        let task = Task { await self.performRetryFailedIdeas() }
        ideasRefreshTask = task
        await task.value
        ideasRefreshTask = nil
    }

    private func performRetryFailedIdeas() async {
        ideasError = nil

        let retryTotal = ideasMissing.count
        ideasProgress = (current: 0, total: retryTotal)
        defer { ideasProgress = nil }
        let cal = convictionCalibration
        let journalTrades = StockSageJournalStore.shared.trades
        let retrySet = Set(ideasMissing.map { $0.uppercased() })

        let universe = trackedDefs()
        let defs = universe.filter { retrySet.contains($0.symbol.uppercased()) }
        let benchmark = await StockSageQuoteService.fetchHistory("^GSPC", range: "1y")
        guard !Task.isCancelled else { return }

        let scan = await runChunkedScan(defs: defs, total: defs.count, startingRanked: ideas,
                                        cache: nil, cachePriceHistories: [:],
                                        benchmark: benchmark, calibration: cal, journalTrades: journalTrades)
        if scan.wasCancelled {

            let stillTracked = Set(trackedDefs().map { $0.symbol.uppercased() })
            let publishedBoardSymbols = Set(scan.ranked.map { $0.symbol.uppercased() })
            if let commit = Self.cancelledScanCommit(universe: universe.map(\.symbol),
                                                      publishedBoardSymbols: publishedBoardSymbols,
                                                      stillTracked: stillTracked) {
                ideasMissing = commit.ideasMissing

            }
            return
        }
        guard !scan.accumulatedHistories.isEmpty else {
            ideasError = "Still couldn't reach those symbols — try again later."
            return
        }

        let stillTracked = Set(trackedDefs().map { $0.symbol.uppercased() })
        let merged = scan.ranked.filter { stillTracked.contains($0.symbol.uppercased()) }
            .sorted { Self.rankScore($0.advice) > Self.rankScore($1.advice) }
        ideas = merged
        let analyzed = Set(merged.map { $0.symbol.uppercased() })
        ideasMissing = Self.missingAfterScan(universe: universe.map(\.symbol),
                                             analyzed: analyzed, stillTracked: stillTracked)

        if ideasMissing.isEmpty { scanThrottled = false }

    }

    nonisolated static func missingAfterScan(universe: [String], analyzed: Set<String>,
                                             stillTracked: Set<String>) -> [String] {
        universe.filter {
            stillTracked.contains($0.uppercased()) &&
            !analyzed.contains($0.uppercased()) &&
            StockSageAllocation.assetClass($0) != "Index"
        }
    }

    struct CancelledScanCommit: Equatable {
        var ideasMissing: [String]
        var scanDeltas: [String: ScanDelta]
    }

    nonisolated static func cancelledScanCommit(universe: [String], publishedBoardSymbols: Set<String>,
                                                stillTracked: Set<String>) -> CancelledScanCommit? {
        guard !publishedBoardSymbols.isEmpty else { return nil }
        let missing = missingAfterScan(universe: universe, analyzed: publishedBoardSymbols, stillTracked: stillTracked)
        return CancelledScanCommit(ideasMissing: missing, scanDeltas: [:])
    }

    nonisolated static func cancelSaveDecision(priorCacheSymbols: Set<String>, priorCacheSavedAtDayKey: Int?,
                                               accumulated: [String: StockSagePriceHistory],
                                               priorCacheHistories: [String: StockSagePriceHistory],
                                               nowDayKey: Int) -> [String: StockSagePriceHistory]? {
        guard !accumulated.isEmpty else { return nil }
        if let priorDay = priorCacheSavedAtDayKey, priorDay == nowDayKey {
            return priorCacheHistories.merging(accumulated) { _, new in new }
        }
        let accumulatedSymbols = Set(accumulated.keys.map { $0.uppercased() })
        if priorCacheSymbols.isEmpty || accumulatedSymbols.isSuperset(of: priorCacheSymbols) {
            return accumulated
        }
        return nil
    }

    /// Build ranked ideas off the main actor (the advisor runs every indicator over each
    /// symbol's full year). Pure over its inputs; everything it touches is Sendable.
    nonisolated static func buildIdeas(defs: [StockSageSymbol],
                                       histories: [String: StockSagePriceHistory],
                                       benchmark: StockSagePriceHistory? = nil,
                                       calibration: StockSageConvictionCalibration? = nil,
                                       journalTrades: [TradeRecord] = []) async -> [StockSageIdea] {
        await Task.detached(priority: .userInitiated) {
            var out: [StockSageIdea] = []

            let sectorRotation = StockSageSectorRotation.analyze(allTrades: journalTrades)
            for sym in defs {
                guard let history = histories[sym.symbol.uppercased()], let price = history.latestClose else { continue }

                guard StockSageAllocation.assetClass(sym.symbol) != "Index" else { continue }

                let bench = StockSageAllocation.assetClass(sym.symbol) == "Equity" ? benchmark : nil
                var advice = StockSageAdvisor.advise(history: history, benchmark: bench)

                if let calibration {

                    let realizedVolForSizing = StockSageIndicators.annualizedVolatility(history.closes)
                    let calibratedWeight = StockSageAdvisor.suggestedWeight(
                        action: advice.action, conviction: advice.conviction, price: price,
                        stop: advice.stopPrice, target: advice.targetPrice,
                        realizedVol: realizedVolForSizing, calibration: calibration)
                    advice = TradeAdvice(action: advice.action, conviction: advice.conviction,
                                         regime: advice.regime, rationale: advice.rationale,
                                         stopPrice: advice.stopPrice, targetPrice: advice.targetPrice,
                                         suggestedWeight: calibratedWeight, caveat: advice.caveat,
                                         stopMultiplier: advice.stopMultiplier, stopReason: advice.stopReason,
                                         timeframeAligned: advice.timeframeAligned, confluenceNote: advice.confluenceNote)
                }

                var extraNotes: [String] = []
                if let shape = StockSageReturnShape.returnShape(closes: history.closes), shape.isLeftTailed {
                    extraNotes.append("⚠ Left-tailed history — worst days exceed what its volatility implies; your stop may gap. " + shape.note)
                }
                if let stab = StockSageVolStability.volStability(closes: history.closes) {
                    if case .erratic = stab.band {
                        extraNotes.append("⚠ Whippy volatility — stop width / size are less reliable here; trade smaller. " + stab.note)
                    }
                }

                let volRegime = StockSageVolRegime.regime(closes: history.closes)
                if let vr = volRegime, vr.sizingMultiplier < 0.95 {
                    extraNotes.append("⚠ " + vr.note)
                }

                if let rotation = sectorRotation.first(where: { $0.sector == StockSageSector.sector(sym.symbol) }),
                   rotation.isRotatingIn {
                    extraNotes.append("⚠ " + rotation.note)
                }

                if let timingNote = StockSageExecutionTiming.sessionNote(action: advice.action, regime: advice.regime, symbol: sym.symbol) {
                    extraNotes.append("⏱ " + timingNote)
                }
                if !extraNotes.isEmpty {
                    advice = TradeAdvice(action: advice.action, conviction: advice.conviction,
                                         regime: advice.regime, rationale: advice.rationale + extraNotes,
                                         stopPrice: advice.stopPrice, targetPrice: advice.targetPrice,
                                         suggestedWeight: advice.suggestedWeight, caveat: advice.caveat,
                                         stopMultiplier: advice.stopMultiplier, stopReason: advice.stopReason,
                                         timeframeAligned: advice.timeframeAligned, confluenceNote: advice.confluenceNote)
                }
                let recent = Array(history.closes.suffix(63))
                let spark = SparkSeries.downsample(recent)

                let dailyMove = StockSageExpectedValue.typicalDailyMove(recent)

                let realizedVol = StockSageIndicators.annualizedVolatility(history.closes)

                let momentumQuality: Double? = history.closes.count > 20
                    ? StockSageExpectedValue.momentumQuality(for: StockSageIdea(symbol: sym.symbol,
                        market: sym.market, price: price, advice: advice, spark: spark),
                        closes: history.closes)
                    : nil

                let recentExtreme = SparkSeries.extreme(recent)
                let recentExtremeSpan = recent.count

                let priceAsOf = history.dates.last
                out.append(StockSageIdea(symbol: sym.symbol, market: sym.market,
                                         price: price, advice: advice, spark: spark,
                                         dailyMove: dailyMove, realizedVol: realizedVol,
                                         volRegime: volRegime, generatedAt: Date(),
                                         momentumQuality: momentumQuality,
                                         recentExtreme: recentExtreme, recentExtremeSpan: recentExtremeSpan,
                                         priceAsOf: priceAsOf))
            }
            return out
        }.value
    }

    @Published private(set) var riskParity: [RiskParityTarget] = []
    /// Holdings excluded from the risk-parity calculation — no fetchable price history, or
    /// non-positive volatility — too sparse to size.
    @Published private(set) var riskParityDropped: [String] = []
    @Published private(set) var isComputingParity = false
    @Published private(set) var parityError: String?

    /// Fetch each holding's history, derive its annualized volatility, and compute
    /// inverse-vol (risk-parity) target weights + rebalance deltas. User-triggered;
    /// non-destructive on failure.
    func refreshRiskParity() async {
        guard !isComputingParity else { return }
        let positions = StockSagePortfolio.shared.positions
        guard !positions.isEmpty else {
            riskParity = []
            parityError = "Add holdings to your portfolio first."
            return
        }
        if let reason = ToolPolicy.webToolsDisabledReason() {
            parityError = reason
            return
        }
        isComputingParity = true
        parityError = nil
        let histories = await StockSageQuoteService.fetchHistories(for: positions.map(\.symbol))
        isComputingParity = false

        let (holdings, dropped) = Self.splitRiskParityHoldings(positions: positions, histories: histories)
        guard !holdings.isEmpty else {
            parityError = "Couldn't get enough history to risk-size the portfolio."
            return
        }
        riskParityDropped = dropped
        riskParity = StockSageRiskParity.targets(holdings)
    }

    /// Pure split of positions into risk-sizeable holdings vs the ones excluded (no fetchable
    /// history, non-positive volatility, or no price) — the exclusion is recorded AT THE POINT
    /// each position fails, not re-derived afterward by filtering the already-filtered
    /// `holdings` array (that predicate could never be true, since everything appended there
    /// already satisfies volatility > 0 by construction). Pure + testable without a network fetch.
    nonisolated static func splitRiskParityHoldings(positions: [PortfolioPosition],
                                                     histories: [String: StockSagePriceHistory])
        -> (holdings: [RiskParityHolding], dropped: [String]) {
        var holdings: [RiskParityHolding] = []
        var dropped: [String] = []
        for p in positions {
            guard let history = histories[p.symbol.uppercased()],
                  let vol = StockSageIndicators.annualizedVolatility(history.closes), vol > 0,
                  let price = history.latestClose else {
                dropped.append(p.symbol)
                continue
            }
            holdings.append(RiskParityHolding(symbol: p.symbol, currentValue: price * p.shares, volatility: vol))
        }
        return (holdings, dropped)
    }

    @Published private(set) var regime: MarketRegime?
    @Published private(set) var regimeGaugedAt: Date?
    @Published private(set) var isLoadingRegime = false
    @Published private(set) var regimeError: String?

    func refreshRegime() async {
        guard !isLoadingRegime else { return }
        if let reason = ToolPolicy.webToolsDisabledReason() {
            regimeError = reason
            return
        }
        isLoadingRegime = true
        defer { isLoadingRegime = false }
        regimeError = nil

        let sample = StockSageRegime.breadthSample
        async let indexHistory = StockSageQuoteService.fetchHistory("^GSPC", range: "1y")
        async let vixQuotes = StockSageQuoteService.fetchQuotes(for: ["^VIX"])
        async let breadthHistories = StockSageQuoteService.fetchHistories(for: sample)

        let idx = await indexHistory
        let vix = (await vixQuotes)["^VIX"]?.price
        let hists = await breadthHistories

        guard let idx else {
            regimeError = "Couldn't load the market index — try again."
            return
        }

        let priced = sample.compactMap { hists[$0.uppercased()] }
        let breadth = StockSageRegime.breadth(priced)

        regime = StockSageRegime.assess(indexCloses: idx.closes, vix: vix, breadthAbove200: breadth)
        regimeGaugedAt = Date()
    }

    /// True when the regime is older than ~6 trading hours (or never gauged) — a
    /// signal that any regime-derived sizing should be treated cautiously.
    var regimeIsStale: Bool {
        guard let at = regimeGaugedAt else { return true }
        return Date().timeIntervalSince(at) > 6 * 3600
    }

    var ideasIsStale: Bool {
        guard let at = ideasUpdated else { return false }
        return Date().timeIntervalSince(at) > 4 * 3600
    }

    @Published private(set) var multiTimeframe: [String: MultiTimeframeTrend] = [:]

    /// Fetch a daily (1y) AND a weekly (2y, interval=1wk) history for one symbol and
    /// cache whether the two timeframes' trends agree. Computed once per symbol.
    func refreshMultiTimeframe(symbol: String) async {
        let up = symbol.uppercased()
        guard multiTimeframe[up] == nil, ToolPolicy.isExternalAllowed else { return }
        async let dailyHistory = StockSageQuoteService.fetchHistory(symbol, range: "1y", interval: "1d")
        async let weeklyHistory = StockSageQuoteService.fetchHistory(symbol, range: "2y", interval: "1wk")
        guard let d = await dailyHistory, let w = await weeklyHistory else { return }
        multiTimeframe[up] = StockSageMultiTimeframe.assess(dailyCloses: d.closes, weeklyCloses: w.closes)
    }

    @Published private(set) var strategyBacktest: StrategyBacktest?
    @Published private(set) var isLoadingStrategy = false
    @Published private(set) var strategyError: String?
    /// Conviction→win-probability calibration learned from the strategy BACKTEST's trades. nil until
    /// a backtest has run with enough trades.
    @Published private(set) var backtestConvictionCalibration: StockSageConvictionCalibration?

    @Published private(set) var persistedCalibrationSnapshot: StockSageConvictionCalibration.Snapshot?

    struct JournalCalibrationCache {
        private var key: [TradeRecord]?
        private var cachedFit: StockSageConvictionCalibration?
        private var cachedOOS: StockSageConvictionCalibration.OOSCalibrationCheck?
        private(set) var fitCount = 0

        nonisolated mutating func value(for trades: [TradeRecord])
            -> (fit: StockSageConvictionCalibration?, oos: StockSageConvictionCalibration.OOSCalibrationCheck?) {
            if key != trades {
                cachedFit = StockSageConvictionCalibration.fit(fromJournal: trades)
                cachedOOS = StockSageConvictionCalibration.validateOutOfSample(trades)
                key = trades
                fitCount += 1
            }
            return (cachedFit, cachedOOS)
        }
    }
    private var calibrationFitCache = JournalCalibrationCache()

    nonisolated(unsafe) static var qaSuppressPersistedCalibration = false

    var convictionCalibration: StockSageConvictionCalibration? {
        let journalFit = calibrationFitCache.value(for: StockSageJournalStore.shared.trades).fit
        if Self.qaSuppressPersistedCalibration { return journalFit }
        return journalFit ?? backtestConvictionCalibration
    }

    var calibrationOOS: StockSageConvictionCalibration.OOSCalibrationCheck? {
        calibrationFitCache.value(for: StockSageJournalStore.shared.trades).oos
    }

    var convictionCalibrationIsFromBacktest: Bool {
        calibrationFitCache.value(for: StockSageJournalStore.shared.trades).fit == nil
            && backtestConvictionCalibration != nil
    }

    nonisolated static func shouldAutoFit(snapshot: StockSageConvictionCalibration.Snapshot?, now: Date) -> Bool {
        guard let s = snapshot else { return true }
        return now.timeIntervalSince(s.fittedAt) > 7 * 86_400
    }

    func autoFitCalibration(histories: [String: StockSagePriceHistory], benchmark: StockSagePriceHistory?,
                            source: String, dataAsOf: Date,
                            defaults: UserDefaults = .standard, key: String = "stocksage.calibration.v1") async {
        let fit = await Task.detached {
            StockSageStrategyBacktest.offlineCalibrationFit(histories: histories, benchmark: benchmark)
        }.value
        guard let fit else { return }
        let candidate = StockSageConvictionCalibration.Snapshot(calibration: fit, source: source, fittedAt: dataAsOf, oosBrier: nil)

        let existing = persistedCalibrationSnapshot
        let shouldReplace = existing.map { Self.shouldAutoFit(snapshot: $0, now: Date()) || candidate.sampleCount >= $0.sampleCount } ?? true
        guard shouldReplace else { return }
        backtestConvictionCalibration = fit
        persistedCalibrationSnapshot = candidate

        candidate.save(defaults: defaults, key: key)
    }

    /// Fetch ~5y for a bounded equity sample, walk-forward each off-main, and
    /// aggregate honest strategy-wide stats. User-triggered (heavy).
    func refreshStrategyBacktest() async {
        guard !isLoadingStrategy else { return }
        if let reason = ToolPolicy.webToolsDisabledReason() {
            strategyError = reason
            return
        }
        isLoadingStrategy = true
        defer { isLoadingStrategy = false }
        strategyError = nil

        let symbols = StockSageStrategyBacktest.sampleSymbols

        async let benchmarkTask = StockSageQuoteService.fetchHistory("^GSPC", range: "5y")
        let histories = await StockSageQuoteService.fetchHistories(for: symbols, range: "5y")
        let benchmark = await benchmarkTask
        guard !histories.isEmpty else {
            strategyError = "Couldn't load histories to backtest the strategy — try again."
            return
        }
        let (results, trades, tradeDates): ([BacktestResult], [BacktestTrade], [Date]) = await Task.detached {
            var rs: [BacktestResult] = []
            var ts: [BacktestTrade] = []
            var ds: [Date] = []
            for sym in symbols {
                guard let h = histories[sym.uppercased()] else { continue }

                let d = StockSageBacktester.runDetailed(h, costs: StockSageNetEdge.defaultCosts(forSymbol: sym),
                                                        benchmark: benchmark)
                rs.append(d.result)
                ts.append(contentsOf: d.trades)

                ds.append(contentsOf: d.trades.map { h.dates[$0.entryIndex] })
            }
            return (rs, ts, ds)
        }.value
        strategyBacktest = StockSageStrategyBacktest.aggregate(results, trades: trades, tradeEntryDates: tradeDates)

        backtestConvictionCalibration = StockSageConvictionCalibration.fit(fromBacktest: trades, dates: tradeDates)

        if let cal = backtestConvictionCalibration {
            let snap = StockSageConvictionCalibration.Snapshot(calibration: cal, source: "strategy-backtest-5y", fittedAt: Date(), oosBrier: nil)
            persistedCalibrationSnapshot = snap

            snap.save()
        }
    }

    @Published private(set) var analytics: PortfolioAnalytics?
    @Published private(set) var correlation: CorrelationMatrix?
    @Published private(set) var isLoadingAnalytics = false
    @Published private(set) var analyticsError: String?

    @Published private(set) var analyticsWeightsApproximate = false

    func refreshPortfolioAnalytics() async {
        guard !isLoadingAnalytics else { return }
        let positions = StockSagePortfolio.shared.positions
        guard !positions.isEmpty else {
            analytics = nil
            analyticsError = "Add holdings to your portfolio first."
            return
        }
        if let reason = ToolPolicy.webToolsDisabledReason() {
            analyticsError = reason
            return
        }
        isLoadingAnalytics = true
        defer { isLoadingAnalytics = false }
        analyticsError = nil

        async let gspcHistory = StockSageQuoteService.fetchHistory("^GSPC", range: "1y")
        let histories = await StockSageQuoteService.fetchHistories(for: positions.map(\.symbol))

        var symbols: [String] = []
        var weights: [Double] = []
        var datedHoldingReturns: [[(date: Date, ret: Double)]] = []
        for p in positions {
            guard let h = histories[p.symbol.uppercased()], let price = h.latestClose else { continue }
            let dr = StockSagePortfolioAnalytics.datedReturns(dates: h.dates, closes: h.closes)
            guard !dr.isEmpty else { continue }
            symbols.append(p.symbol)

            weights.append(StockSageCurrency.majorUnitValue(symbol: p.symbol, rawValue: price * p.shares))
            datedHoldingReturns.append(dr)
        }
        guard !symbols.isEmpty else {
            analyticsError = "Couldn't load enough history to analyze the portfolio."
            return
        }

        let marketDated = (await gspcHistory).map {
            StockSagePortfolioAnalytics.datedReturns(dates: $0.dates, closes: $0.closes)
        } ?? []

        let toAlign = marketDated.isEmpty ? datedHoldingReturns : datedHoldingReturns + [marketDated]
        let aligned = StockSagePortfolioAnalytics.alignByDate(toAlign)
        let holdingVecs = marketDated.isEmpty ? aligned : Array(aligned.dropLast())
        let marketVec = marketDated.isEmpty ? [] : (aligned.last ?? [])

        let alignedHoldings: [(weight: Double, closes: [Double])] = zip(weights, holdingVecs).map { w, rets in
            var closes: [Double] = [100]
            for r in rets { closes.append(closes[closes.count - 1] * (1 + r)) }
            return (weight: w, closes: closes)
        }
        let computed = await Task.detached { StockSagePortfolioAnalytics.compute(holdings: alignedHoldings) }.value
        analytics = computed

        analyticsWeightsApproximate = Set(symbols.map { StockSageCurrency.conversionCurrencyForSymbol($0) }).count > 1
        if computed == nil {
            analyticsError = "Not enough overlapping history across your holdings yet."
        }

        if symbols.count >= 2, (holdingVecs.first?.count ?? 0) >= 5 {

            correlation = CorrelationMatrix(symbols: symbols,
                                            matrix: StockSagePortfolioAnalytics.correlationMatrix(holdingVecs),
                                            defined: StockSagePortfolioAnalytics.correlationDefinedMask(holdingVecs))
        } else {
            correlation = nil
        }

        let port = StockSagePortfolioAnalytics.portfolioReturns(holdings: alignedHoldings)
        portfolioBeta = (port.isEmpty || marketVec.isEmpty)
            ? nil : StockSagePortfolioAnalytics.beta(portfolio: port, market: marketVec)
    }

    @Published private(set) var portfolioBeta: Double?

    @Published private(set) var precheck: [String: CorrelationPrecheck] = [:]

    private var precheckFingerprint: [String: String] = [:]

    @Published private(set) var precheckDatedReturns: [String: [(date: Date, ret: Double)]] = [:]

    /// Compute (and cache) how adding `symbol` would correlate with the current
    /// holdings. Cached per (symbol + holdings fingerprint); no-op when access is off.
    func refreshPrecheck(symbol: String) async {
        let up = symbol.uppercased()
        let positions = StockSagePortfolio.shared.positions
        let fingerprint = positions.map { $0.symbol.uppercased() }.sorted().joined(separator: ",")

        guard precheckFingerprint[up] != fingerprint else { return }
        if ToolPolicy.webToolsDisabledReason() != nil { return }
        guard !positions.isEmpty else {
            precheck[up] = CorrelationPrecheck(verdict: .noHoldings, avgCorrelation: 0,
                                               comparedCount: 0, mostCorrelatedSymbol: nil, mostCorrelation: 0)
            precheckFingerprint[up] = fingerprint
            return
        }
        var symbols = Set(positions.map { $0.symbol.uppercased() })
        symbols.insert(up)
        let hists = await StockSageQuoteService.fetchHistories(for: Array(symbols))

        for (sym, h) in hists {
            precheckDatedReturns[sym] = StockSagePortfolioAnalytics.datedReturns(dates: h.dates, closes: h.closes)
        }
        guard let cand = hists[up] else { return }
        let candReturns = StockSagePortfolioAnalytics.dailyReturns(cand.closes)
        let holdReturns: [(symbol: String, returns: [Double])] = positions.compactMap { p in
            let psym = p.symbol.uppercased()
            guard psym != up, let h = hists[psym] else { return nil }
            return (p.symbol, StockSagePortfolioAnalytics.dailyReturns(h.closes))
        }
        precheck[up] = await Task.detached {
            StockSageCorrelationPrecheck.assess(candidate: candReturns, holdings: holdReturns)
        }.value
        precheckFingerprint[up] = fingerprint
    }

    @Published private(set) var laneCorrelationValue: Double?

    @Published private(set) var laneCorrelationCompleted: Bool = false
    private var laneCorrelationFingerprint: String?

    /// Fetch history for the CURRENT crypto+equity fast-lane symbols and compute their average
    /// cross-group correlation. No-op if access is off or either side is empty (nothing to
    /// correlate — clears the stale value so a picker toggle to a one-sided view can't show a
    /// number from the OLD symbol set).
    func refreshLaneCorrelation(holds: VelocityHoldDays = .defaults) async {
        let split = StockSageExpectedValue.fastLaneByClass(ideas, holds: holds, calibration: convictionCalibration)
        guard !split.crypto.isEmpty, !split.equity.isEmpty else {
            laneCorrelationValue = nil; laneCorrelationFingerprint = nil; return
        }
        let symbols = (split.crypto + split.equity).map(\.symbol)
        let fingerprint = symbols.sorted().joined(separator: ",")
        guard laneCorrelationFingerprint != fingerprint else { return }
        guard ToolPolicy.webToolsDisabledReason() == nil else {

            laneCorrelationValue = nil; laneCorrelationCompleted = true; return
        }

        laneCorrelationValue = nil
        laneCorrelationCompleted = false
        let histories = await StockSageQuoteService.fetchHistories(for: symbols)
        guard !Task.isCancelled else { return }

        let datedReturns = histories.mapValues {
            StockSagePortfolioAnalytics.datedReturns(dates: $0.dates, closes: $0.closes)
        }
        let result = StockSageExpectedValue.laneCorrelation(
            crypto: split.crypto, equity: split.equity, dated: datedReturns)

        laneCorrelationValue = result
        laneCorrelationFingerprint = (result != nil) ? fingerprint : nil
        laneCorrelationCompleted = true
    }

    @Published private(set) var newListings: Set<String> = []

    @Published private(set) var earningsDates: [String: Date] = [:]

    nonisolated static func deriveEarningsProximity(_ dates: [String: Date], now: Date = Date()) -> [String: EarningsProximity] {

        dates.compactMapValues { date in
            guard date.timeIntervalSince(now) >= -86_400 else { return nil }
            return StockSageEarnings.proximity(now: now, earnings: date)
        }
    }

    /// Earnings proximity — overnight-gap event risk for an equity. Recomputed fresh from
    /// `earningsDates` on every access; never cached as a stale derived value.
    var earnings: [String: EarningsProximity] { Self.deriveEarningsProximity(earningsDates) }

    func refreshEarnings(symbol: String) async {
        let up = symbol.uppercased()
        guard earningsDates[up] == nil else { return }
        guard let date = await StockSageEarnings.fetchNextEarnings(for: symbol),
              date.timeIntervalSinceNow > -86_400 else { return }
        earningsDates[up] = date
    }

    /// Feed earnings for the TOP-ranked ideas (bounded) so the imminent-earnings DEMOTION + warnings
    /// fire on the BOARDS / best-bet / allocation — not only after a detail expand. Each symbol is
    /// cached once (refreshEarnings no-ops when present), so this only fetches the new top names.
    func refreshEarningsForTopIdeas(limit: Int = 15) async {

        let top = Array(ideas.prefix(limit))
        let chunks = stride(from: 0, to: top.count, by: 4).map { Array(top[$0 ..< min($0 + 4, top.count)]) }
        for chunk in chunks {
            await withTaskGroup(of: Void.self) { group in
                for idea in chunk { group.addTask { await self.refreshEarnings(symbol: idea.symbol) } }
                for await _ in group { }
            }
        }
    }

    @Published private(set) var seasonality: [String: MonthlySeasonality] = [:]

    func refreshSeasonalityForTopIdeas(limit: Int = 15) async {
        guard StockSageAdvisor.turnOfMonthEnabled else { return }

        let evTop = StockSageExpectedValue.rankByEV(ideas, regime: regime, earnings: earnings,
                                                    liquidity: liquidity,
                                                    calibration: convictionCalibration)
        let top = Array(evTop.prefix(limit))
        let chunks = stride(from: 0, to: top.count, by: 4).map { Array(top[$0 ..< min($0 + 4, top.count)]) }
        for chunk in chunks {
            await withTaskGroup(of: Void.self) { group in
                for idea in chunk { group.addTask { await self.refreshSeasonality(symbol: idea.symbol) } }
                for await _ in group { }
            }
        }
    }

    func refreshSeasonality(symbol: String) async {
        let up = symbol.uppercased()
        guard seasonality[up] == nil else { return }
        if ToolPolicy.webToolsDisabledReason() != nil { return }
        guard let h = await StockSageQuoteService.fetchHistory(symbol, range: "10y", interval: "1mo") else { return }
        seasonality[up] = await Task.detached {
            StockSageSeasonality.compute(dates: h.dates, closes: h.closes)
        }.value
    }

    @Published private(set) var liquidity: [String: LiquidityProfile] = [:]

    func refreshLiquidity(symbol: String) async {
        let up = symbol.uppercased()
        guard liquidity[up] == nil else { return }

        guard StockSageLiquidity.isUSDPriced(symbol) else { return }
        if ToolPolicy.webToolsDisabledReason() != nil { return }
        guard let h = await StockSageQuoteService.fetchHistory(symbol, range: "3mo") else { return }
        if let p = StockSageLiquidity.profile(closes: h.closes, volumes: h.volumes) {
            liquidity[up] = p
        }
    }

    @Published private(set) var trailingStop: [String: TrailingStop] = [:]

    func refreshTrailingStop(symbol: String) async {
        let up = symbol.uppercased()
        guard trailingStop[up] == nil else { return }
        if ToolPolicy.webToolsDisabledReason() != nil { return }
        guard let h = await StockSageQuoteService.fetchHistory(symbol, range: "6mo") else { return }
        if let ts = StockSageTrailingStop.suggest(highs: h.highs, lows: h.lows, closes: h.closes) {
            trailingStop[up] = ts
        }
    }

    @Published private(set) var backtest: BacktestResult?

    @Published private(set) var backtestTrail: BacktestResult?
    @Published private(set) var backtestSymbol: String?
    @Published private(set) var isBacktesting = false
    @Published private(set) var backtestError: String?

    /// Fetch a multi-year history for `symbol` and walk-forward backtest the
    /// advisor's rules over it. User-triggered; non-destructive on failure.
    func runBacktest(symbol: String) async {
        guard !isBacktesting else { return }
        backtestSymbol = symbol

        backtest = nil
        backtestTrail = nil
        underwater = nil
        if let reason = ToolPolicy.webToolsDisabledReason() {
            backtestError = reason
            return
        }
        isBacktesting = true
        defer { isBacktesting = false }
        backtestError = nil

        let history = await StockSageQuoteService.fetchHistory(symbol, range: "5y")
        guard let history else {
            backtestError = "Couldn't load enough history to backtest \(symbol)."
            return
        }

        let btCosts = StockSageNetEdge.defaultCosts(forSymbol: symbol)

        let (fixed, trail) = await Task.detached(priority: .userInitiated) {
            (StockSageBacktester.run(history, costs: btCosts),
             StockSageBacktester.run(history, costs: btCosts, exitMode: .chandelierTrail(atrMult: 3, period: 22)))
        }.value
        backtest = fixed
        backtestTrail = trail

        underwater = StockSageDrawdown.underwater(history.closes)
    }

    /// Buy-and-hold underwater curve for the last backtested symbol (5y closes).
    @Published private(set) var underwater: UnderwaterCurve?

    static func rankScore(_ a: TradeAdvice) -> Double {
        switch a.action {
        case .strongBuy: return 2 + a.conviction
        case .buy:       return 1 + a.conviction
        case .hold:      return 0
        case .avoid:     return -0.1
        case .reduce:    return -1 - a.conviction
        case .sell:      return -2 - a.conviction
        }
    }

    // MARK: - Live worldwide feed

    nonisolated static func coverageGuardShouldBail(coverage: Double, hasExistingSymbols: Bool) -> Bool {
        coverage < 0.5 && hasExistingSymbols
    }

    func refresh(scope: TrackedScope = .full) async {
        guard !isRefreshing else { return }
        if let reason = ToolPolicy.webToolsDisabledReason() {
            feedError = reason
            return
        }

        isRefreshing = true
        feedError = nil
        let universe = trackedDefs(scope: scope)
        let quotes = await StockSageQuoteService.fetchQuotes(for: universe.map(\.symbol))
        await refreshInfraFX()
        isRefreshing = false

        let live: [StockSageSymbol] = universe.compactMap { sym in
            guard let q = quotes[sym.symbol.uppercased()] else { return nil }
            return StockSageSymbol(symbol: sym.symbol, market: sym.market, quotes: [
                StockSageQuote(price: q.previousClose, previousPrice: q.previousClose,
                               time: Date(timeIntervalSinceNow: -86_400)),

                StockSageQuote(price: q.price, previousPrice: q.previousClose, marketTime: q.marketTime),
            ])
        }
        guard !live.isEmpty else {
            feedError = "Couldn't reach the market feed — showing the last data."
            return
        }

        let coverage = Double(live.count) / Double(max(universe.count, 1))
        if Self.coverageGuardShouldBail(coverage: coverage, hasExistingSymbols: !symbols.isEmpty) {
            feedError = "Partial market data this refresh — keeping the last full snapshot."
            return
        }

        let tracked = Set(userSymbols.map { $0.uppercased() })
        let liveFiltered = live.filter {
            $0.market != Self.userMarketLabel || tracked.contains($0.symbol.uppercased())
        }
        let liveKeys = Set(liveFiltered.map { $0.symbol.uppercased() })
        let preservedUserRows = symbols.filter {
            $0.market == Self.userMarketLabel && !liveKeys.contains($0.symbol.uppercased())
        }

        let scopedKeys = Set(universe.map { $0.symbol.uppercased() })

        let preservedOutOfScopeRows = symbols.filter {
            $0.market != Self.userMarketLabel
                && !scopedKeys.contains($0.symbol.uppercased())
                && !liveKeys.contains($0.symbol.uppercased())
        }
        let committed = liveFiltered + preservedUserRows + preservedOutOfScopeRows

        newListings = Self.reconcileNewListings(current: newListings, pricedQuotes: quotes)
        replaceAll(committed, isSample: false)
        lastUpdated = Date()

        quoteAsOf = quotes.values.compactMap(\.marketTime).max()

        loadedFromCache = false
        StockSageQuoteCache.from(symbols: committed, savedAt: lastUpdated ?? Date(), newListings: newListings).save()
    }

    func fetchAllSymbols() -> [StockSageSymbol] {
        symbols.sorted { $0.symbol < $1.symbol }
    }

    func symbol(named name: String) -> StockSageSymbol? {
        symbols.first { $0.symbol.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// Replace the whole set (e.g. when a live feed delivers a fresh snapshot).
    /// Marks the store as no-longer-sample.
    func replaceAll(_ newSymbols: [StockSageSymbol], isSample: Bool = false) {
        symbols = newSymbols
        isSampleData = isSample
    }

    // MARK: - Sample data

    func seedSampleData() {
        symbols = [
            Self.sample("2222.SR", "TASI", previous: 28.50, current: 30.40),
            Self.sample("1120.SR", "TASI", previous: 92.10, current: 89.30),
            Self.sample("AAPL",    "NASDAQ", previous: 226.0, current: 227.1),
            Self.sample("NVDA",    "NASDAQ", previous: 118.0, current: 126.5),
            Self.sample("7010.SR", "TASI", previous: 41.0,  current: 42.3),
        ]
        isSampleData = true
    }

    private static func sample(_ ticker: String, _ market: String,
                               previous: Double, current: Double) -> StockSageSymbol {
        StockSageSymbol(symbol: ticker, market: market, quotes: [
            StockSageQuote(price: previous, previousPrice: previous,
                           time: Date(timeIntervalSinceNow: -3600)),
            StockSageQuote(price: current, previousPrice: previous),
        ])
    }

    // MARK: - QA fixture ideas (QA/test-only seam — reachable ONLY from the --qa

    static func qaFixtureDefs() -> [StockSageSymbol] {
        [
            StockSageSymbol(symbol: "NVDA",    market: "NASDAQ"),
            StockSageSymbol(symbol: "AAPL",    market: "NASDAQ"),
            StockSageSymbol(symbol: "1120.SR", market: "TASI"),
            StockSageSymbol(symbol: "BTC-USD", market: "Crypto"),
            StockSageSymbol(symbol: "7010.SR", market: "TASI"),
        ]
    }

    nonisolated static func qaFixtureHistories() -> [String: StockSagePriceHistory] {
        func hist(_ sym: String, _ closes: [Double]) -> StockSagePriceHistory {

            let base = Date().addingTimeInterval(-Double(max(0, closes.count - 1)) * 86_400)
            let dates = closes.enumerated().map { base.addingTimeInterval(Double($0.offset) * 86_400) }
            return StockSagePriceHistory(symbol: sym, dates: dates,
                opens: closes, highs: closes.map { $0 * 1.005 }, lows: closes.map { $0 * 0.995 },
                closes: closes, volumes: closes.map { _ in 100_000 })
        }

        let up250 = (0..<250).map { 50.0 + 0.0153 * pow(Double($0), 2) }

        let up70 = (0..<70).map { 50.0 + 0.0153 * pow(Double($0), 2) }

        let down250 = (0..<250).map { 200.0 - Double($0) * 0.602 }

        var px = 100.0; var brake = [px]
        for i in 0..<272 { px *= (1 + sin(Double(i)) * 0.005); brake.append(px) }
        for i in 0..<20  { px *= (1 + (i % 2 == 0 ? 1.0 : -1.0) * 0.030); brake.append(px) }
        return [
            "NVDA":    hist("NVDA", up250),
            "AAPL":    hist("AAPL", up70),
            "1120.SR": hist("1120.SR", down250),

            "BTC-USD": hist("BTC-USD", up250.map { $0 * 600 }),
            "7010.SR": hist("7010.SR", brake),
        ]
    }

    func seedQAIdeas() async {
        seedSampleData()

        loadedFromCache = false
        cacheSavedAt = nil
        let built = await Self.buildIdeas(defs: Self.qaFixtureDefs(),
                                          histories: Self.qaFixtureHistories(),
                                          benchmark: nil,
                                          calibration: nil,
                                          journalTrades: [])
        ideas = built.sorted { Self.rankScore($0.advice) > Self.rankScore($1.advice) }
        ideasUpdated = Date()

        earningsDates["AAPL"] = Date().addingTimeInterval(2 * 86_400)

        scanDeltas = StockSageScanDelta.deltas(current: ideas, previous: StockSageScanSnapshotStore.shared.entries)
    }
}
