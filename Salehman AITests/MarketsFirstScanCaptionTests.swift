import Testing
import Foundation
@testable import Salehman_AI

// MARK: - firstScanProgressCaption (rotation-3 triage item F7, 2026-07-10)

struct MarketsFirstScanCaptionTests {
    typealias M = MarketsView

    @Test func firesOnlyDuringTheFirstEverScanWithPositiveProgress() {
        let text = M.firstScanProgressCaption(isLoadingIdeas: true, ideasUpdated: nil, progress: (current: 5, total: 20))
        #expect(text == "First scan in progress — 5 of 20 names analyzed; best-so-far, order may change.")
    }

    @Test func nilWhenNotLoading() {
        #expect(M.firstScanProgressCaption(isLoadingIdeas: false, ideasUpdated: nil, progress: (current: 5, total: 20)) == nil)
    }

    @Test func nilOnceABoardHasEverCommitted() {

        let committed = Date(timeIntervalSince1970: 1_000_000)
        #expect(M.firstScanProgressCaption(isLoadingIdeas: true, ideasUpdated: committed, progress: (current: 5, total: 20)) == nil)
    }

    @Test func nilWithNoProgressTuple() {
        #expect(M.firstScanProgressCaption(isLoadingIdeas: true, ideasUpdated: nil, progress: nil) == nil)
    }

    @Test func nilWhenTotalIsZero() {

        #expect(M.firstScanProgressCaption(isLoadingIdeas: true, ideasUpdated: nil, progress: (current: 0, total: 0)) == nil)
    }
}
