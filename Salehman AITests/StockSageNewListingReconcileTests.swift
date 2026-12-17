import Testing
@testable import Salehman_AI

// MARK: - newListings badge reconcile (L3-03, 2026-07-07 audit)

private func quote(_ symbol: String, price: Double = 100, isNewListing: Bool) -> StockSageQuoteService.LiveQuote {
    StockSageQuoteService.LiveQuote(symbol: symbol, price: price, previousClose: price, isNewListing: isNewListing)
}

struct StockSageNewListingReconcileTests {
    typealias Store = StockSageStore

    @Test func insertsWhenFeedSaysNewListing() {

        let result = Store.reconcileNewListings(current: [], pricedQuotes: ["NEWCO": quote("NEWCO", isNewListing: true)])
        #expect(result.contains("NEWCO"))
    }

    @Test func removesWhenFeedNowSaysFalse() {

        let result = Store.reconcileNewListings(current: ["STALE"], pricedQuotes: ["STALE": quote("STALE", isNewListing: false)])
        #expect(!result.contains("STALE"))
    }

    @Test func leavesUnrelatedSymbolsUntouched() {

        let result = Store.reconcileNewListings(current: ["UNTOUCHED"], pricedQuotes: ["OTHER": quote("OTHER", isNewListing: true)])
        #expect(result.contains("UNTOUCHED"))
        #expect(result.contains("OTHER"))
    }

    @Test func neverInsertsWithoutTheFeedSayingSo() {

        let result = Store.reconcileNewListings(current: [], pricedQuotes: ["ORDINARY": quote("ORDINARY", isNewListing: false)])
        #expect(result.isEmpty)
    }

    @Test func throttledUserNewListingKeepsFlagWhileRepricedAndOutOfScopeResolveCorrectly() {
        let current: Set<String> = ["THROTTLED_NEW", "REPRICED_NOW_ORDINARY", "OUT_OF_SCOPE_NEW"]

        let quotes: [String: StockSageQuoteService.LiveQuote] = [
            "REPRICED_NOW_ORDINARY": quote("REPRICED_NOW_ORDINARY", isNewListing: false),
        ]
        let result = Store.reconcileNewListings(current: current, pricedQuotes: quotes)
        #expect(result.contains("THROTTLED_NEW"))
        #expect(!result.contains("REPRICED_NOW_ORDINARY"))
        #expect(result.contains("OUT_OF_SCOPE_NEW"))
    }

    @Test func mixedBatchReconcilesEachSymbolIndependently() {

        let result = Store.reconcileNewListings(
            current: ["ALREADY_FLAGGED_STAYS_TRUE", "WAS_FLAGGED_NOW_CLEARS"],
            pricedQuotes: [
                "ALREADY_FLAGGED_STAYS_TRUE": quote("ALREADY_FLAGGED_STAYS_TRUE", isNewListing: true),
                "WAS_FLAGGED_NOW_CLEARS": quote("WAS_FLAGGED_NOW_CLEARS", isNewListing: false),
                "FRESH_INSERT": quote("FRESH_INSERT", isNewListing: true),
            ]
        )
        #expect(result == ["ALREADY_FLAGGED_STAYS_TRUE", "FRESH_INSERT"])
    }
}
