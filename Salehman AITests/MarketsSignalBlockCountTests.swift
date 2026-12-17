import Testing
@testable import Salehman_AI

// MARK: - signalBlockCount fill-count (F2, 2026-07-07 audit)

struct MarketsSignalBlockCountTests {
    typealias M = MarketsView

    @Test func straddlesTheHalfBoundaryEachBlockGap() {

        #expect(M.signalBlockCount(0.09) == 0)

        #expect(M.signalBlockCount(0.10) == 1)

        #expect(M.signalBlockCount(0.49) == 2)

        #expect(M.signalBlockCount(0.50) == 3)

        #expect(M.signalBlockCount(0.89) == 4)

        #expect(M.signalBlockCount(0.90) == 5)
    }

    @Test func clampsOutOfRangeInputsBeforeScaling() {

        #expect(M.signalBlockCount(-0.5) == 0)

        #expect(M.signalBlockCount(1.5) == 5)
    }

    @Test func boundsAreExact() {

        #expect(M.signalBlockCount(0) == 0)

        #expect(M.signalBlockCount(1) == 5)
    }

    @Test func agreesWithTodaysOnSheetPixelCaptures() {

        #expect(M.signalBlockCount(0.55) == 3)

        #expect(M.signalBlockCount(0.39) == 2)
    }
}
