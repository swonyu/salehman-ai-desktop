import Testing
import Foundation
@testable import Salehman_AI

@MainActor
struct StockSageStalenessTests {
    private func sym(_ ticker: String, at marketTime: Date?) -> StockSageSymbol {
        StockSageSymbol(symbol: ticker, market: "M",
                        quotes: [StockSageQuote(price: 100, previousPrice: 100, marketTime: marketTime)])
    }

    @Test func equityToleratesOvernightCryptoFlagsFast() {
        let now = Date(timeIntervalSince1970: 1_000_000)

        #expect(sym("AAPL", at: now.addingTimeInterval(-24 * 3600)).isStale(asOf: now) == false)
        #expect(sym("AAPL", at: now.addingTimeInterval(-60 * 3600)).isStale(asOf: now) == true)

        #expect(sym("BTC-USD", at: now.addingTimeInterval(-3 * 3600)).isStale(asOf: now) == false)
        #expect(sym("BTC-USD", at: now.addingTimeInterval(-12 * 3600)).isStale(asOf: now) == true)

        #expect(StockSageSymbol(symbol: "AAPL", market: "M").isStale(asOf: now) == false)

        #expect(sym("AAPL", at: nil).isStale(asOf: now) == false)
    }

    @Test func closeableQuoteAsOfIgnoresAlwaysOnCrypto() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let freshCrypto = sym("BTC-USD", at: now.addingTimeInterval(-60))
        let staleEquity = sym("AAPL", at: now.addingTimeInterval(-72 * 3600))

        #expect(StockSageStore.closeableQuoteAsOf([freshCrypto, staleEquity]) == now.addingTimeInterval(-72 * 3600))

        #expect(StockSageStore.closeableQuoteAsOf([freshCrypto]) == nil)
    }

    @Test func sharedFreshnessRuleMatchesPerClassTolerances() {

        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(StockSageQuoteFreshness.isStale(symbol: "AAPL", marketTime: now.addingTimeInterval(-60 * 3600), asOf: now))
        #expect(!StockSageQuoteFreshness.isStale(symbol: "AAPL", marketTime: now.addingTimeInterval(-24 * 3600), asOf: now))
        #expect(StockSageQuoteFreshness.isStale(symbol: "BTC-USD", marketTime: now.addingTimeInterval(-12 * 3600), asOf: now))
        #expect(!StockSageQuoteFreshness.isStale(symbol: "BTC-USD", marketTime: now.addingTimeInterval(-3 * 3600), asOf: now))

        #expect(!StockSageQuoteFreshness.isStale(symbol: "AAPL", marketTime: nil, asOf: now))
    }
}
