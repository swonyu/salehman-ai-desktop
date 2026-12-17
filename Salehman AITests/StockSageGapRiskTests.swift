import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Gap risk (pure) — a stop is a trigger, not a guaranteed fill.

struct StockSageGapRiskTests {
    typealias GR = StockSageGapRisk

    @Test func gapRiskExceedsOneRAndCanExceedAccount() {

        let base = GR.scenario(side: .long, entry: 100, stop: 95, shares: 100, gapPct: 0, accountEquity: 10_000)!
        #expect(base.gapFillPrice == 95 && abs(base.rMultiple - 1) < 1e-9)
        #expect(base.beyondPlanDollars == 0 && !base.blowsThroughStop)

        let g = GR.scenario(side: .long, entry: 100, stop: 95, shares: 100, gapPct: 0.10, accountEquity: 10_000)!
        #expect(abs(g.gapFillPrice - 85.5) < 1e-9 && abs(g.rMultiple - 2.9) < 1e-9)
        #expect(abs(g.dollarsLost - 1450) < 1e-9 && abs(g.beyondPlanDollars - 950) < 1e-9 && g.blowsThroughStop)

        let s = GR.scenario(side: .short, entry: 100, stop: 105, shares: 100, gapPct: 0.10, accountEquity: 10_000)!
        #expect(abs(s.gapFillPrice - 115.5) < 1e-9 && abs(s.rMultiple - 3.1) < 1e-9)

        let blow = GR.scenario(side: .long, entry: 100, stop: 95, shares: 100, gapPct: 0.35, accountEquity: 1_000)!
        #expect(blow.exceedsAccount && abs(blow.accountLossPct - 3.825) < 1e-9)
        #expect(blow.caveat.lowercased().contains("gap") && blow.verdict.lowercased().contains("more than"))

        let wc = GR.worstCase(side: .long, entry: 100, stop: 95, shares: 100, accountEquity: 10_000)
        #expect(wc.count == 4)
        #expect(zip(wc, wc.dropFirst()).allSatisfy { $0.dollarsLost < $1.dollarsLost })

        #expect(GR.scenario(side: .long, entry: 100, stop: 100, shares: 100, gapPct: 0.1, accountEquity: 10_000) == nil)
        #expect(GR.scenario(side: .long, entry: 100, stop: 95, shares: 0, gapPct: 0.1, accountEquity: 10_000) == nil)
        #expect(GR.scenario(side: .long, entry: 100, stop: 95, shares: 100, gapPct: -0.1, accountEquity: 10_000) == nil)

        #expect(GR.scenario(side: .long, entry: 100, stop: 105, shares: 100, gapPct: 0.1, accountEquity: 10_000) == nil)
        #expect(GR.scenario(side: .short, entry: 100, stop: 95, shares: 100, gapPct: 0.1, accountEquity: 10_000) == nil)
    }

    @Test func worstCaseSortsAnyCallerLadderAscending() {

        let wc = GR.worstCase(side: .long, entry: 100, stop: 95, shares: 100,
                              accountEquity: 10_000, gaps: [0.20, 0.05, 0.35])
        #expect(wc.count == 3)
        #expect(wc.map(\.gapPct) == [0.05, 0.20, 0.35])
        #expect(abs(wc[0].dollarsLost - 975) < 1e-9)
        #expect(abs(wc[1].dollarsLost - 2400) < 1e-9)
        #expect(abs(wc[2].dollarsLost - 3825) < 1e-9)
    }

    @Test func longGapBeyondFullWipeoutClampsFillAtZeroShortStaysUnclamped() {

        let long = GR.scenario(side: .long, entry: 100, stop: 95, shares: 100, gapPct: 1.5, accountEquity: 10_000)
        #expect(long != nil && long!.gapFillPrice == 0)
        #expect(long != nil && abs(long!.lossPerShare - 100) < 1e-9 && abs(long!.dollarsLost - 10_000) < 1e-9)
        let short = GR.scenario(side: .short, entry: 100, stop: 105, shares: 100, gapPct: 1.5, accountEquity: 10_000)
        #expect(short != nil && abs(short!.gapFillPrice - 262.5) < 1e-9 && abs(short!.lossPerShare - 162.5) < 1e-9)
    }
}
