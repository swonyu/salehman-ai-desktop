import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Time stop (pure)

struct StockSageTimeStopTests {
    typealias TS = StockSageTimeStop
    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)
    private func plus(_ days: Double) -> Date { t0.addingTimeInterval(days * 86_400) }

    @Test func countsDaysAndFlagsAtTheLimit() {

        let mid = TS.suggest(openedAt: t0, now: plus(5), daysToHold: 10)!
        #expect(mid.daysHeld == 5 && mid.daysRemaining == 5 && !mid.shouldExit)
        #expect(mid.rationale.contains("5 days left"))

        let at = TS.suggest(openedAt: t0, now: plus(10), daysToHold: 10)!
        #expect(at.daysHeld == 10 && at.daysRemaining == 0 && at.shouldExit)
        #expect(at.rationale.lowercased().contains("time-stop reached"))

        let over = TS.suggest(openedAt: t0, now: plus(12), daysToHold: 10)!
        #expect(over.daysHeld == 12 && over.daysRemaining == -2 && over.shouldExit)
    }

    @Test func sameDayAndGuards() {
        let sameDay = TS.suggest(openedAt: t0, now: t0, daysToHold: 10)!
        #expect(sameDay.daysHeld == 0 && !sameDay.shouldExit)
        #expect(TS.suggest(openedAt: t0, now: plus(5), daysToHold: 0) == nil)

        #expect(TS.suggest(openedAt: t0, now: plus(-3), daysToHold: 10)!.daysHeld == 0)
    }

    @Test func tradeRecordDaysHeld() {

        let open = TradeRecord(symbol: "X", side: .long, entry: 100, stop: 90, target: nil, shares: 1,
                               openedAt: t0, exitPrice: nil, closedAt: nil)
        #expect(open.daysHeld(asOf: plus(7)) == 7)
        let closed = TradeRecord(symbol: "X", side: .long, entry: 100, stop: 90, target: nil, shares: 1,
                                 openedAt: t0, exitPrice: 110, closedAt: plus(4))
        #expect(closed.daysHeld(asOf: plus(99)) == 4)
    }
}
