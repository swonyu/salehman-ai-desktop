import Foundation

// MARK: - Loss-limit circuit breaker (the guardrail that halts a bad run)

struct LossLimitPolicy: Sendable, Equatable {
    var maxDailyLoss: Double?
    var maxWeeklyLoss: Double?
    var maxDailyLossR: Double?
    var maxWeeklyLossR: Double?
    var standDownLossRun: Int
    var warnFraction: Double

    nonisolated init(maxDailyLoss: Double? = nil, maxWeeklyLoss: Double? = nil,
                     maxDailyLossR: Double? = nil, maxWeeklyLossR: Double? = nil,
                     standDownLossRun: Int = 3, warnFraction: Double = 0.70) {
        self.maxDailyLoss = maxDailyLoss; self.maxWeeklyLoss = maxWeeklyLoss
        self.maxDailyLossR = maxDailyLossR; self.maxWeeklyLossR = maxWeeklyLossR
        self.standDownLossRun = standDownLossRun; self.warnFraction = warnFraction
    }
}

struct LossLimitState: Sendable, Equatable {
    enum Status: String, Sendable { case ok, warn, halted }
    let status: Status
    let dailyRealized: Double
    let weeklyRealized: Double
    let dailyRealizedR: Double
    let lossRun: Int
    let haltReason: String?
    let caveat: String
}

enum StockSageLossLimit {
    nonisolated static let caveat = "A behavioral brake, not a probability edge — a losing streak does NOT make the next trade likelier to lose; markets have no memory. It only sees trades you LOGGED, and only CLOSED trades count toward today's tally. Period boundaries are UTC, matching the journal's own aggregation."

    nonisolated static let utcCalendar: Calendar = {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c
    }()

    nonisolated static func sevenDayFallbackStart(dayStart: Date, calendar: Calendar = utcCalendar) -> Date {
        calendar.date(byAdding: .day, value: -6, to: dayStart) ?? dayStart.addingTimeInterval(-6 * 86_400)
    }

    /// Aggregate realized losses + the consecutive-loss run vs `policy`. Open trades (no
    /// closedAt) contribute 0; a breakeven or a win breaks the loss run.
    nonisolated static func evaluate(closedTrades: [TradeRecord], policy: LossLimitPolicy,
                                     now: Date, calendar: Calendar = utcCalendar) -> LossLimitState {
        let closed = closedTrades.filter { $0.closedAt != nil }
        let dayStart = calendar.startOfDay(for: now)

        let weekStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start
            ?? sevenDayFallbackStart(dayStart: dayStart, calendar: calendar)

        func realized(since from: Date) -> (dollars: Double, r: Double) {
            var d = 0.0, r = 0.0
            for t in closed {
                guard let c = t.closedAt, c >= from, c <= now else { continue }
                if let p = t.realizedProfit { d += p }
                if let rr = t.realizedR { r += rr }
            }
            return (d, r)
        }
        let day = realized(since: dayStart), week = realized(since: weekStart)

        let recent = closed.compactMap { t -> (Date, Double)? in
            guard let c = t.closedAt, c <= now else { return nil }
            if let p = t.realizedProfit { return (c, p) }
            if let rr = t.realizedR { return (c, rr) }
            return nil
        }.sorted { $0.0 > $1.0 }
        var lossRun = 0
        for (_, v) in recent { if v < 0 { lossRun += 1 } else { break } }

        var halts: [String] = [], warn = false
        func gate(_ realizedValue: Double, _ limit: Double?, _ label: String) {
            guard let lim = limit, lim > 0 else { return }
            let loss = -realizedValue
            if loss >= lim { halts.append(label) }
            else if loss >= lim * policy.warnFraction { warn = true }
        }
        gate(day.dollars, policy.maxDailyLoss, "daily loss limit hit")
        gate(week.dollars, policy.maxWeeklyLoss, "weekly loss limit hit")
        gate(day.r, policy.maxDailyLossR, "daily R limit hit")
        gate(week.r, policy.maxWeeklyLossR, "weekly R limit hit")
        if policy.standDownLossRun > 0 {
            if lossRun >= policy.standDownLossRun { halts.append("\(lossRun)-loss streak — stand down") }
            else if lossRun > 0, Double(lossRun) >= Double(policy.standDownLossRun) * policy.warnFraction { warn = true }
        }

        let status: LossLimitState.Status = !halts.isEmpty ? .halted : (warn ? .warn : .ok)
        return LossLimitState(status: status, dailyRealized: day.dollars, weeklyRealized: week.dollars,
                              dailyRealizedR: day.r, lossRun: lossRun,
                              haltReason: halts.isEmpty ? nil : halts.joined(separator: "; "), caveat: caveat)
    }
}
