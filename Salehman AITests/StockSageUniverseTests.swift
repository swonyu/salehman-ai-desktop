import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Universe + catalog search (pure)

struct StockSageUniverseCatalogTests {
    typealias U = StockSageUniverse

    @Test func catalogAndWorldwideAreTheSameDedupedSetPostPromotion() {
        let coreSyms = Set(U.worldwide.map { $0.symbol.uppercased() })
        let catSyms = Set(U.catalog.map { $0.symbol.uppercased() })
        #expect(catSyms == coreSyms)
        #expect(U.catalog.count == U.worldwide.count)
        #expect(catSyms.count == U.catalog.count)
        #expect(coreSyms.count == U.worldwide.count)
    }

    @Test func searchRanksExactThenPrefixThenSubstring() {
        #expect(U.search("AAPL").first?.symbol == "AAPL")
        #expect(U.search("aap").contains { $0.symbol == "AAPL" })

        #expect(!U.search("BTC-USD").contains { $0.symbol == "BTC-USD" })
        #expect(U.search("A", limit: 5).count <= 5)
        #expect(U.search("").isEmpty)
        #expect(U.search("ZZZZNOPE").isEmpty)
    }
}
