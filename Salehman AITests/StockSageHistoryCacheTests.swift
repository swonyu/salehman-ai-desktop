import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Disk history cache (pure model + panel builder)

struct StockSageHistoryCacheTests {

    typealias HC = StockSageHistoryCache

    private func history(_ symbol: String, bars: Int, base: Double = 0) -> StockSagePriceHistory {
        let closes = (0..<bars).map { base + Double($0) }
        let dates = (0..<bars).map { Date(timeIntervalSince1970: Double($0) * 86_400) }
        return StockSagePriceHistory(symbol: symbol, dates: dates, opens: closes,
                                     highs: closes, lows: closes, closes: closes, volumes: closes)
    }

    @Test func codecRoundTripPreservesEntries() throws {
        let e = HC.Entry(symbol: "AAA",
                         dates: [Date(timeIntervalSince1970: 0), Date(timeIntervalSince1970: 86_400)],
                         opens: [1, 2], highs: [1, 2], lows: [1, 2], closes: [10, 11], volumes: [100, 200])
        let cache = HC(schemaVersion: HC.currentSchemaVersion, entries: [e], savedAt: Date(timeIntervalSince1970: 500))
        let data = try JSONEncoder().encode(cache)
        let back = try #require(HC.decode(data))
        #expect(back == cache)
        #expect(back.entries.first?.closes == [10, 11])
        #expect(back.entries.first?.dates.count == back.entries.first?.closes.count)
    }

    @Test func fromTrimsToLastMaxBars() {

        let h = history("AAA", bars: 400, base: 1)
        let cache = HC.from(histories: ["AAA": h], universe: ["AAA"], savedAt: Date(timeIntervalSince1970: 0), maxBars: 252)
        let entry = cache.entries.first
        #expect(cache.entries.count == 1)
        #expect(entry?.closes.count == 252)
        #expect(entry?.closes.first == 149)
        #expect(entry?.closes.last == 400)
        #expect(entry?.dates.count == 252)
    }

    @Test func fromDropsSymbolsNotInUniverse() {
        let hs = ["AAA": history("AAA", bars: 5), "BBB": history("BBB", bars: 5)]
        let cache = HC.from(histories: hs, universe: ["AAA"], savedAt: Date(timeIntervalSince1970: 0))
        #expect(cache.entries.count == 1)
        #expect(cache.entries.first?.symbol == "AAA")
    }

    @Test func nonShrinkMergeKeepsSameDaySupersetOnDiskFromASmallerCandidate() {
        let day = Date(timeIntervalSince1970: 100 * 86_400)

        let disk = HC.from(histories: ["AAA": history("AAA", bars: 5), "BBB": history("BBB", bars: 5), "CCC": history("CCC", bars: 5)],
                           universe: ["AAA", "BBB", "CCC"], savedAt: day)
        let candidate = HC.from(histories: ["AAA": history("AAA", bars: 5)], universe: ["AAA"], savedAt: day)
        let result = HC.nonShrinkMerge(disk: disk, candidate: candidate)

        #expect(Set(result.priceHistories().keys) == ["AAA", "BBB", "CCC"])
    }

    @Test func nonShrinkMergeLetsANewDayReplaceAndASupersetPassThrough() {
        let d1 = Date(timeIntervalSince1970: 100 * 86_400), d2 = Date(timeIntervalSince1970: 101 * 86_400)
        let disk = HC.from(histories: ["OLD": history("OLD", bars: 5)], universe: ["OLD"], savedAt: d1)

        let nextDay = HC.from(histories: ["NEW": history("NEW", bars: 5)], universe: ["NEW"], savedAt: d2)
        #expect(Set(HC.nonShrinkMerge(disk: disk, candidate: nextDay).priceHistories().keys) == ["NEW"])

        let superset = HC.from(histories: ["OLD": history("OLD", bars: 5), "EXTRA": history("EXTRA", bars: 5)],
                               universe: ["OLD", "EXTRA"], savedAt: d1)
        #expect(Set(HC.nonShrinkMerge(disk: disk, candidate: superset).priceHistories().keys) == ["OLD", "EXTRA"])

        #expect(Set(HC.nonShrinkMerge(disk: nil, candidate: superset).priceHistories().keys) == ["OLD", "EXTRA"])
    }

    @Test func decodeRejectsWrongVersionAndMalformed() throws {
        let wrong = HC(schemaVersion: 999, entries: [], savedAt: Date(timeIntervalSince1970: 0))
        #expect(HC.decode(try JSONEncoder().encode(wrong)) == nil)
        let ok = HC(schemaVersion: HC.currentSchemaVersion, entries: [], savedAt: Date(timeIntervalSince1970: 0))
        #expect(HC.decode(try JSONEncoder().encode(ok)) != nil)
        #expect(HC.decode(Data("{\"schemaVersion\":1}".utf8)) == nil)
    }

    @Test func isStaleStraddlesTheDayBoundary() {
        let newest = Date(timeIntervalSince1970: 100 * 86_400)
        let e = HC.Entry(symbol: "AAA", dates: [newest], opens: [1], highs: [1], lows: [1], closes: [1], volumes: [1])
        let cache = HC(schemaVersion: HC.currentSchemaVersion, entries: [e], savedAt: newest)
        let asOf7 = Date(timeIntervalSince1970: 107 * 86_400)
        let asOf8 = Date(timeIntervalSince1970: 108 * 86_400)
        #expect(cache.isStale(symbol: "AAA", asOf: asOf7, maxAgeDays: 7) == false)
        #expect(cache.isStale(symbol: "AAA", asOf: asOf8, maxAgeDays: 7) == true)
        #expect(cache.isStale(symbol: "ZZZ", asOf: asOf7, maxAgeDays: 7) == true)
    }

    @Test func cachedHistoriesEnableTheNetCostSim() {
        let hs = ["AAA": history("AAA", bars: 40, base: 100),
                  "BBB": history("BBB", bars: 40, base: 50),
                  "CCC": history("CCC", bars: 40, base: 200)]
        let cache = HC.from(histories: hs, universe: ["AAA", "BBB", "CCC"], savedAt: Date(timeIntervalSince1970: 39 * 86_400))
        let panel = HC.panel(from: cache.priceHistories(), industryOf: { $0 == "CCC" ? 1 : 0 })
        #expect(panel != nil)
        guard let panel else { Issue.record("panel builder returned nil from a valid 3-symbol cache"); return }
        #expect(panel.symbolCount == 3)
        let result = StockSageNetCostSim.simulate(panel, lookback: 5, hold: 2, roundTripBps: 13)
        #expect(result != nil)
        #expect((result?.rebalances.count ?? 0) >= 4)
    }

    @Test func panelAlignsOnSharedDateAxisIntersection() throws {
        let d = (0..<4).map { Date(timeIntervalSince1970: Double($0) * 86_400) }

        let a = StockSagePriceHistory(symbol: "AAA", dates: d, opens: [10, 11, 12, 13], highs: [10, 11, 12, 13],
                                      lows: [10, 11, 12, 13], closes: [10, 11, 12, 13], volumes: [1, 1, 1, 1])
        let b = StockSagePriceHistory(symbol: "BBB", dates: [d[0], d[2], d[3]], opens: [20, 22, 23], highs: [20, 22, 23],
                                      lows: [20, 22, 23], closes: [20, 22, 23], volumes: [1, 1, 1])
        let p = try #require(HC.panel(from: ["AAA": a, "BBB": b], industryOf: { _ in 0 }))
        #expect(p.symbolCount == 2)
        #expect(p.periodCount == 2)

        #expect(abs(p.returns[0][0] - 0.2) < 1e-9)
        #expect(abs(p.returns[0][1] - (13.0 / 12.0 - 1.0)) < 1e-9)

        #expect(abs(p.returns[1][0] - 0.1) < 1e-9)
        #expect(abs(p.returns[1][1] - (23.0 / 22.0 - 1.0)) < 1e-9)
    }

    @Test func panelBucketsByUTCDayAcrossExchangeSessionOffsets() throws {
        let day = 86_400.0

        let usDates  = (0..<3).map { Date(timeIntervalSince1970: Double($0) * day + 13.5 * 3600) }
        let btcDates = (0..<3).map { Date(timeIntervalSince1970: Double($0) * day) }

        #expect(Set(usDates).intersection(Set(btcDates)).isEmpty)
        let us  = StockSagePriceHistory(symbol: "US", dates: usDates, opens: [100, 110, 121], highs: [100, 110, 121],
                                        lows: [100, 110, 121], closes: [100, 110, 121], volumes: [1, 1, 1])
        let btc = StockSagePriceHistory(symbol: "BTC-USD", dates: btcDates, opens: [50, 52, 54.6], highs: [50, 52, 54.6],
                                        lows: [50, 52, 54.6], closes: [50, 52, 54.6], volumes: [1, 1, 1])
        let p = try #require(HC.panel(from: ["US": us, "BTC-USD": btc], industryOf: { _ in 0 }))
        #expect(p.symbolCount == 2)
        #expect(p.periodCount == 2)

        #expect(abs(p.returns[0][0] - 0.04) < 1e-9)
        #expect(abs(p.returns[0][1] - 0.05) < 1e-9)

        #expect(abs(p.returns[1][0] - 0.1) < 1e-9)
        #expect(abs(p.returns[1][1] - 0.1) < 1e-9)
    }
}
