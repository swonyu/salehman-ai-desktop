import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Loss-limit circuit breaker (pure) — the halt-after-a-bad-run guardrail.

struct StockSageLossLimitTests {
    typealias LL = StockSageLossLimit

    private let cal = StockSageLossLimit.utcCalendar
    private var dayStart: Date { cal.startOfDay(for: Date(timeIntervalSince1970: 1_700_000_000)) }
    private var now: Date { cal.date(byAdding: .hour, value: 12, to: dayStart)! }
    private func todayAt(_ hoursBeforeNow: Int) -> Date { cal.date(byAdding: .hour, value: -hoursBeforeNow, to: now)! }
    private var yesterday: Date { cal.date(byAdding: .hour, value: -2, to: dayStart)! }

    private func t(_ r: Double, shares: Double = 10, closedAt: Date?) -> TradeRecord {
        TradeRecord(symbol: "X", side: .long, entry: 100, stop: 90, target: 130, shares: shares,
                    openedAt: Date(timeIntervalSince1970: 0),
                    exitPrice: closedAt == nil ? nil : 100 + r * 10, closedAt: closedAt)
    }

    @Test func profitableDayIsOk() {
        let s = LL.evaluate(closedTrades: [t(2, closedAt: now)],
                            policy: LossLimitPolicy(maxDailyLoss: 150), now: now)
        #expect(s.status == .ok && abs(s.dailyRealized - 200) < 1e-9)
    }

    @Test func dailyDollarLossHalts() {
        let s = LL.evaluate(closedTrades: [t(-1, closedAt: now), t(-1, closedAt: todayAt(1))],
                            policy: LossLimitPolicy(maxDailyLoss: 150, standDownLossRun: 0), now: now)
        #expect(s.status == .halted && abs(s.dailyRealized + 200) < 1e-9)
        #expect(s.haltReason?.lowercased().contains("daily") == true)
    }

    @Test func warnBandAtSeventyPercent() {

        let s = LL.evaluate(closedTrades: [t(-1, closedAt: now)],
                            policy: LossLimitPolicy(maxDailyLoss: 130, standDownLossRun: 0), now: now)
        #expect(s.status == .warn)
    }

    @Test func threeLossStreakStandsDown() {
        let s = LL.evaluate(closedTrades: [t(-1, closedAt: now), t(-1, closedAt: todayAt(1)), t(-1, closedAt: todayAt(2))],
                            policy: LossLimitPolicy(standDownLossRun: 3), now: now)
        #expect(s.lossRun == 3 && s.status == .halted)
        #expect(s.haltReason?.lowercased().contains("streak") == true)
    }

    @Test func breakevenScratchBreaksTheRun() {

        let s = LL.evaluate(closedTrades: [t(-1, closedAt: now), t(0, closedAt: todayAt(1)), t(-1, closedAt: todayAt(2))],
                            policy: LossLimitPolicy(standDownLossRun: 3), now: now)
        #expect(s.lossRun == 1 && s.status == .ok)
    }

    @Test func yesterdaysLossExcludedFromTodayTally() {
        let s = LL.evaluate(closedTrades: [t(-5, closedAt: yesterday)],
                            policy: LossLimitPolicy(maxDailyLoss: 100, standDownLossRun: 0), now: now)
        #expect(abs(s.dailyRealized) < 1e-9 && s.status == .ok)
    }

    @Test func openTradesContributeNothing() {
        let s = LL.evaluate(closedTrades: [t(-1, closedAt: nil)],
                            policy: LossLimitPolicy(maxDailyLoss: 100), now: now)
        #expect(abs(s.dailyRealized) < 1e-9 && s.lossRun == 0 && s.status == .ok)
    }

    @Test func futureDatedWinnerDoesNotHideActiveStreak() {

        let futureWinner = t(2, closedAt: todayAt(-1))
        let s = LL.evaluate(closedTrades: [t(-1, closedAt: now), t(-1, closedAt: todayAt(1)), t(-1, closedAt: todayAt(2)), futureWinner],
                            policy: LossLimitPolicy(standDownLossRun: 3), now: now)
        #expect(s.lossRun == 3 && s.status == .halted)
    }

    @Test func futureDatedLoserDoesNotInflateStreak() {

        let futureLoser = t(-3, closedAt: todayAt(-1))
        let s = LL.evaluate(closedTrades: [t(-1, closedAt: now), futureLoser],
                            policy: LossLimitPolicy(standDownLossRun: 3), now: now)
        #expect(s.lossRun == 1 && s.status == .ok)
    }

    @Test func stopEqualsEntryLoserStillCountsInTheRun() {

        let zeroRiskLoser = TradeRecord(symbol: "Z", side: .long, entry: 100, stop: 100, target: nil,
                                        shares: 10, openedAt: Date(timeIntervalSince1970: 0),
                                        exitPrice: 95, closedAt: now)
        let s = LL.evaluate(closedTrades: [t(-1, closedAt: todayAt(1)), zeroRiskLoser],
                            policy: LossLimitPolicy(standDownLossRun: 2), now: now)
        #expect(s.lossRun == 2 && s.status == .halted)
    }

    @Test func weeklyFallbackWindowIsSevenDaysNotOneDay() {

        let dayStart = Date(timeIntervalSince1970: 1_751_500_800)
        let fallback = StockSageLossLimit.sevenDayFallbackStart(dayStart: dayStart)
        #expect(fallback.timeIntervalSince1970 == 1_751_500_800 - 518_400)
        #expect(fallback < dayStart)
    }
}
