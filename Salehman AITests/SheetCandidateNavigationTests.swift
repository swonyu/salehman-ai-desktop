import Testing
@testable import Salehman_AI

// MARK: - Detail-sheet prev/next navigation (pure index math)

struct SheetCandidateNavigationTests {

    /// Hand-typed board-order ids (stand-ins for displayedIdeas.map(\.id)).
    private let ids = ["AAA", "BBB", "CCC"]

    @Test func nextFromMiddleStepsDown() {

        #expect(SheetCandidateNavigation.neighborIndex(ids: ids, currentID: "BBB", delta: +1) == 2)
    }

    @Test func prevFromMiddleStepsUp() {

        #expect(SheetCandidateNavigation.neighborIndex(ids: ids, currentID: "BBB", delta: -1) == 0)
    }

    @Test func prevClampsAtFirst() {
        #expect(SheetCandidateNavigation.neighborIndex(ids: ids, currentID: "AAA", delta: -1) == nil)

        #expect(SheetCandidateNavigation.neighborIndex(ids: ids, currentID: "AAA", delta: +1) == 1)
    }

    @Test func nextClampsAtLast() {
        #expect(SheetCandidateNavigation.neighborIndex(ids: ids, currentID: "CCC", delta: +1) == nil)
        #expect(SheetCandidateNavigation.neighborIndex(ids: ids, currentID: "CCC", delta: -1) == 1)
    }

    @Test func unknownIDResolvesNil() {

        #expect(SheetCandidateNavigation.neighborIndex(ids: ids, currentID: "GONE", delta: +1) == nil)
        #expect(SheetCandidateNavigation.positionLabel(ids: ids, currentID: "GONE") == nil)
    }

    @Test func positionLabelIsOneBased() {

        #expect(SheetCandidateNavigation.positionLabel(ids: ids, currentID: "AAA") == "1 of 3")
        #expect(SheetCandidateNavigation.positionLabel(ids: ids, currentID: "CCC") == "3 of 3")
    }

    @Test func singleIdeaBoardDisablesBothDirections() {
        #expect(SheetCandidateNavigation.neighborIndex(ids: ["ONLY"], currentID: "ONLY", delta: +1) == nil)
        #expect(SheetCandidateNavigation.neighborIndex(ids: ["ONLY"], currentID: "ONLY", delta: -1) == nil)
        #expect(SheetCandidateNavigation.positionLabel(ids: ["ONLY"], currentID: "ONLY") == "1 of 1")
    }

    @Test func emptyBoardResolvesNil() {
        #expect(SheetCandidateNavigation.neighborIndex(ids: [], currentID: "ANY", delta: +1) == nil)
        #expect(SheetCandidateNavigation.positionLabel(ids: [], currentID: "ANY") == nil)
    }
}
