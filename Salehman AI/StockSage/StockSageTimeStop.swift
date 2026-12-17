import Foundation

// MARK: - Time stop (age-based / dead-money discipline)

struct TimeStopSuggestion: Sendable, Equatable {
    let daysHeld: Int
    let daysToHold: Int
    let daysRemaining: Int
    let shouldExit: Bool
    let rationale: String
}

enum StockSageTimeStop {

    nonisolated static func suggest(openedAt: Date, now: Date, daysToHold: Int) -> TimeStopSuggestion? {
        guard daysToHold > 0 else { return nil }
        let held = Swift.max(0, Int((now.timeIntervalSince(openedAt) / 86_400).rounded(.down)))
        let remaining = daysToHold - held
        let exit = held >= daysToHold
        let why = exit
            ? "Held \(held) of ~\(daysToHold) planned days — time-stop reached. If the thesis hasn't played out, the capital may compound better elsewhere (this is a clock, not a sell signal)."
            : "Day \(held) of ~\(daysToHold) — \(remaining) day\(remaining == 1 ? "" : "s") left on the plan."
        return TimeStopSuggestion(daysHeld: held, daysToHold: daysToHold,
                                  daysRemaining: remaining, shouldExit: exit, rationale: why)
    }
}
