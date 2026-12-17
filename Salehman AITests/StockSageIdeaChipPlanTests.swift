import Testing
@testable import Salehman_AI

// MARK: - Idea-card chip density plan — pure static visibleChips(), hand-derived

struct StockSageIdeaChipPlanTests {

    @Test func fourConditionalsAllVisibleUnderCap() {

        let result = IdeaChipPlan.visibleChips(stale: true, earnings: true, floor: true,
                                                heldOrTraded: true, delta: false, extreme: false,
                                                confluence: false)
        #expect(result == [.stale, .earnings, .floor, .heldOrTraded])
        #expect(result.count == 4)
    }

    @Test func fiveConditionalsAllVisibleExactlyAtCap() {

        let result = IdeaChipPlan.visibleChips(stale: true, earnings: true, floor: true,
                                                heldOrTraded: true, delta: true, extreme: false,
                                                confluence: false)
        #expect(result == [.stale, .earnings, .floor, .heldOrTraded, .delta])
        #expect(result.count == 5)
    }

    @Test func sixConditionalsDropsLowestPriorityPresent_extreme() {

        let result = IdeaChipPlan.visibleChips(stale: true, earnings: true, floor: true,
                                                heldOrTraded: true, delta: true, extreme: true,
                                                confluence: false)
        #expect(result == [.stale, .earnings, .floor, .heldOrTraded, .delta])
        #expect(!result.contains(.extreme))
        #expect(result.count == 5)
    }

    @Test func sixConditionalsWithConfluenceInsteadOfExtremeDropsConfluence() {

        let result = IdeaChipPlan.visibleChips(stale: true, earnings: true, floor: true,
                                                heldOrTraded: true, delta: true, extreme: false,
                                                confluence: true)
        #expect(result == [.stale, .earnings, .floor, .heldOrTraded, .delta])
        #expect(!result.contains(.confluence))
        #expect(result.count == 5)
    }

    @Test func allSevenConditionalsDropsTwoLowestPriority_extremeAndConfluence() {
        let result = IdeaChipPlan.visibleChips(stale: true, earnings: true, floor: true,
                                                heldOrTraded: true, delta: true, extreme: true,
                                                confluence: true)
        #expect(result == [.stale, .earnings, .floor, .heldOrTraded, .delta])
        #expect(!result.contains(.extreme))
        #expect(!result.contains(.confluence))
        #expect(result.count == 5)
    }

    @Test func zeroConditionalsIsEmpty() {
        let result = IdeaChipPlan.visibleChips(stale: false, earnings: false, floor: false,
                                                heldOrTraded: false, delta: false, extreme: false,
                                                confluence: false)
        #expect(result.isEmpty)
    }

    @Test func onlyLowPriorityChipsPresentStillRenderUnderCap() {

        let result = IdeaChipPlan.visibleChips(stale: false, earnings: false, floor: false,
                                                heldOrTraded: false, delta: false, extreme: true,
                                                confluence: true)
        #expect(result == [.extreme, .confluence])
    }
}
