import Testing
import Foundation
@testable import Salehman_AI

@MainActor
struct BrowseMarketsFilterTests {
    typealias F = BrowseMarketsView.AssetFilter

    @Test func availableFiltersDropPermanentlyEmptyClasses() {
        let avail = BrowseMarketsView.availableFilters
        #expect(avail.contains(.all))
        #expect(avail.contains(.stocks))
        #expect(avail.contains(.etf))
        #expect(avail.contains(.index))
        #expect(!avail.contains(.crypto))
        #expect(!avail.contains(.fx))
    }

    @Test func staticClassifierMatchesEachClassBySuffixRule() {
        func sym(_ s: String, market: String = "M") -> StockSageSymbol {
            StockSageSymbol(symbol: s, market: market)
        }
        #expect(BrowseMarketsView.matches(sym("BTC-USD"), filter: .crypto))
        #expect(BrowseMarketsView.matches(sym("USDSAR=X"), filter: .fx))
        #expect(BrowseMarketsView.matches(sym("^TASI.SR"), filter: .index))
        #expect(BrowseMarketsView.matches(sym("QQQ", market: "ETFs (broad)"), filter: .etf))
        #expect(BrowseMarketsView.matches(sym("AAPL"), filter: .stocks))
        #expect(!BrowseMarketsView.matches(sym("AAPL"), filter: .crypto))
        #expect(!BrowseMarketsView.matches(sym("^TASI.SR"), filter: .stocks))
        #expect(BrowseMarketsView.matches(sym("ANY"), filter: .all))
    }
}
