import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Disk quote cache (pure round-trip + rebuild)

@MainActor
struct StockSageQuoteCacheTests {

    @Test func roundTripsAndRebuildsSymbolsLosslessly() throws {
        let t = Date(timeIntervalSince1970: 1_700_000_000)
        let cache = StockSageQuoteCache(entries: [
            .init(symbol: "AAPL", price: 110, previousClose: 100, time: t),
            .init(symbol: "BTC-USD", price: 50, previousClose: 50, time: t),
        ], savedAt: t)

        let data = try JSONEncoder().encode(cache)
        let back = try JSONDecoder().decode(StockSageQuoteCache.self, from: data)
        #expect(back == cache)

        let syms = cache.symbols(marketFor: { _ in "M" })
        let aapl = syms.first { $0.symbol == "AAPL" }!
        #expect(aapl.latest?.price == 110)
        #expect(abs((aapl.latest?.changePercent ?? 0) - 10) < 1e-9)
        #expect(aapl.market == "M")

        let rebuilt = StockSageQuoteCache.from(symbols: syms, savedAt: t)
        #expect(rebuilt.entries.count == 2)
        #expect(rebuilt.entries.first { $0.symbol == "AAPL" }?.price == 110)
        #expect(rebuilt.entries.first { $0.symbol == "AAPL" }?.previousClose == 100)
    }

    @Test func roundTripPreservesIsNewListingFlag() throws {
        let t = Date(timeIntervalSince1970: 1_700_000_000)
        let cache = StockSageQuoteCache(entries: [
            .init(symbol: "NEWCO", price: 42, previousClose: 42, time: t, isNewListing: true),
            .init(symbol: "AAPL", price: 110, previousClose: 100, time: t, isNewListing: false),
        ], savedAt: t)

        let data = try JSONEncoder().encode(cache)
        let back = try JSONDecoder().decode(StockSageQuoteCache.self, from: data)
        #expect(back == cache)
        #expect(back.entries.first { $0.symbol == "NEWCO" }?.isNewListing == true)
        #expect(back.entries.first { $0.symbol == "AAPL" }?.isNewListing == false)

        #expect(StockSageQuoteCache.Entry(symbol: "OLD", price: 10, previousClose: 10, time: t).isNewListing == false)

        let syms = cache.symbols(marketFor: { _ in "M" })
        let rebuilt = StockSageQuoteCache.from(symbols: syms, savedAt: t, newListings: ["NEWCO"])
        #expect(rebuilt.entries.first { $0.symbol == "NEWCO" }?.isNewListing == true)
        #expect(rebuilt.entries.first { $0.symbol == "AAPL" }?.isNewListing == false)
    }
}
