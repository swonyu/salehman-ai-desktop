import Foundation

// MARK: - Disk history cache

nonisolated struct StockSageHistoryCache: Codable, Sendable, Equatable {
    /// Bumped when the on-disk shape or its semantics change; a file whose version != current
    /// decodes to nil (one clean re-fetch), never a partial / guessed read (the `isNewListing`
    /// precedent in `StockSageQuoteCache`).
    static let currentSchemaVersion = 1
    /// One year of daily bars — matches `StockSageQuoteService.fetchHistories`' default range.
    static let defaultMaxBars = 252

    nonisolated struct Entry: Codable, Sendable, Equatable {
        let symbol: String
        let dates: [Date]
        let opens: [Double]
        let highs: [Double]
        let lows: [Double]
        let closes: [Double]
        let volumes: [Double]
    }

    var schemaVersion: Int
    var entries: [Entry]
    var savedAt: Date

    // MARK: Build (pure) — trim + universe eviction

    /// Build a cache from a completed `fetchHistories` result. Keeps only the last `maxBars`
    /// bars per symbol (older trimmed) and DROPS symbols not in `universe` (uppercased) so a
    /// rotating / shrinking universe cannot leak storage. Rows with unequal parallel-array
    /// lengths are skipped, never repaired-by-guess. Entries are symbol-sorted so equality and
    /// the on-disk bytes are deterministic (stable tests, stable diffs).
    static func from(histories: [String: StockSagePriceHistory], universe: Set<String>,
                     savedAt: Date, maxBars: Int = defaultMaxBars) -> StockSageHistoryCache {
        let entries = histories.values.compactMap { h -> Entry? in
            guard universe.contains(h.symbol.uppercased()) else { return nil }
            let n = h.closes.count
            guard n > 0, h.dates.count == n, h.opens.count == n, h.highs.count == n,
                  h.lows.count == n, h.volumes.count == n else { return nil }
            let k = Swift.max(0, maxBars)
            return Entry(symbol: h.symbol,
                         dates: Array(h.dates.suffix(k)),  opens:  Array(h.opens.suffix(k)),
                         highs: Array(h.highs.suffix(k)),  lows:   Array(h.lows.suffix(k)),
                         closes: Array(h.closes.suffix(k)), volumes: Array(h.volumes.suffix(k)))
        }.sorted { $0.symbol < $1.symbol }
        return StockSageHistoryCache(schemaVersion: currentSchemaVersion, entries: entries, savedAt: savedAt)
    }

    /// Reconstruct the `[symbol: StockSagePriceHistory]` map (uppercased keys) for consumers.
    func priceHistories() -> [String: StockSagePriceHistory] {
        var out: [String: StockSagePriceHistory] = [:]
        for e in entries {
            out[e.symbol.uppercased()] = StockSagePriceHistory(
                symbol: e.symbol, dates: e.dates, opens: e.opens, highs: e.highs,
                lows: e.lows, closes: e.closes, volumes: e.volumes)
        }
        return out
    }

    // MARK: Staleness (honesty floor)

    /// A symbol's cached history is STALE when its newest bar is more than `maxAgeDays` full
    /// calendar days before `asOf` (≈ 5 trading days at the default 7). Computed from the raw
    /// time interval (timezone-independent, so it can't flake across machines). Stale history
    /// is fine for a backtest (inherently historical) but must NOT back a "fresh idea" presented
    /// as current. Returns true (stale) for an unknown or empty symbol — absence is not freshness.
    func isStale(symbol: String, asOf: Date, maxAgeDays: Int = 7) -> Bool {
        guard let e = entries.first(where: { $0.symbol.uppercased() == symbol.uppercased() }),
              let newest = e.dates.last else { return true }
        let ageDays = Int(asOf.timeIntervalSince(newest) / 86_400)
        return ageDays > maxAgeDays
    }

    // MARK: Thin file I/O (Application Support) — mirrors StockSageQuoteCache

    nonisolated static func diskURL() -> URL? {
        guard NSClassFromString("XCTestCase") == nil,
              ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
              let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        let study = dir.appendingPathComponent("SalehmanStudy", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: study, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            return study.appendingPathComponent("history.json")
        } catch { return nil }
    }

    /// Decode + validate the schema version. Separated from the disk read so the version guard
    /// is unit-testable without touching Application Support.
    nonisolated static func decode(_ data: Data) -> StockSageHistoryCache? {
        guard let cache = try? JSONDecoder().decode(StockSageHistoryCache.self, from: data),
              cache.schemaVersion == currentSchemaVersion else { return nil }
        return cache
    }

    nonisolated static func load() -> StockSageHistoryCache? {
        guard let url = diskURL(), let data = try? Data(contentsOf: url) else { return nil }
        return decode(data)
    }

    nonisolated func save() {
        guard let url = Self.diskURL(), let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: url, options: .atomic)
    }

    func saveSerialized() async {
        await CacheWriter.shared.write(self)
    }

    nonisolated static func nonShrinkMerge(disk: StockSageHistoryCache?, candidate: StockSageHistoryCache) -> StockSageHistoryCache {
        guard let disk else { return candidate }
        let diskKeys = Set(disk.priceHistories().keys), candKeys = Set(candidate.priceHistories().keys)
        guard StockSageScanChunking.utcDayKey(disk.savedAt) == StockSageScanChunking.utcDayKey(candidate.savedAt),
              !diskKeys.isSubset(of: candKeys) else { return candidate }
        let merged = disk.priceHistories().merging(candidate.priceHistories()) { _, new in new }

        return StockSageHistoryCache.from(histories: merged, universe: diskKeys.union(candKeys), savedAt: candidate.savedAt)
    }

    actor CacheWriter {
        static let shared = CacheWriter()
        func write(_ candidate: StockSageHistoryCache) {
            StockSageHistoryCache.nonShrinkMerge(disk: StockSageHistoryCache.load(), candidate: candidate).save()
        }
    }

    // MARK: Panel builder for the net-cost sim (offline validation)

    /// Build a `StockSageNetCostSim.Panel` from cached histories, aligned on the DATE axis
    /// SHARED by every included symbol (set intersection — correct across holidays / late
    /// listings; no look-ahead, no fabricated bars). `industryOf` groups symbols for the
    /// industry-relative demeaning. Returns nil when fewer than 2 symbols or fewer than 2
    /// shared dates survive (nothing to simulate) — never a padded or guessed panel.
    static func panel(from histories: [String: StockSagePriceHistory],
                      industryOf: (String) -> Int) -> StockSageNetCostSim.Panel? {
        let syms = histories.keys.sorted()
        guard syms.count >= 2 else { return nil }

        func dayKey(_ d: Date) -> Int { Int((d.timeIntervalSince1970 / 86_400).rounded(.down)) }
        var shared: Set<Int>? = nil
        for s in syms {
            let ds = Set(histories[s]!.dates.map(dayKey))
            shared = shared.map { $0.intersection(ds) } ?? ds
        }
        let days = (shared ?? []).sorted()
        guard days.count >= 2 else { return nil }
        var returns: [[Double]] = []
        var industry: [Int] = []
        for s in syms {
            guard let h = histories[s] else { return nil }
            var byDate: [Int: Double] = [:]
            for (d, c) in zip(h.dates, h.closes) { byDate[dayKey(d)] = c }
            let closes = days.map { byDate[$0] ?? Double.nan }
            guard !closes.contains(where: { $0.isNaN || $0 <= 0 }) else { return nil }
            let r = (1..<closes.count).map { closes[$0] / closes[$0 - 1] - 1 }
            returns.append(r)
            industry.append(industryOf(s))
        }
        return StockSageNetCostSim.Panel(returns: returns, industry: industry)
    }
}
