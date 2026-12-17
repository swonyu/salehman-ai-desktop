import Testing
@testable import Salehman_AI

// MARK: - missingAfterScan (CONCURRENCY #3) — one snapshot, no false failure banners.

struct StockSageIdeasMissingTests {

    @Test func filtersByTrackedAnalyzedAndIndexClass() {

        let missing = StockSageStore.missingAfterScan(
            universe: ["AAPL", "GONE", "^GSPC", "2222.SR", "nvda"],
            analyzed: ["2222.SR"],
            stillTracked: ["AAPL", "^GSPC", "2222.SR", "NVDA"])
        #expect(missing == ["AAPL", "nvda"])
    }

    @Test func tickerAddedDuringTheAwaitIsNeverBanneredAsAFailure() {

        let missing = StockSageStore.missingAfterScan(
            universe: ["AAPL"],
            analyzed: [],
            stillTracked: ["AAPL", "NEWB"])
        #expect(missing == ["AAPL"])
        #expect(!missing.contains("NEWB"))
    }
}
