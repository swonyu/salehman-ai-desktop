import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Board default-ordering (rankScore) total-order pins — AUDIT F41

struct StockSageRankScoreTests {

    /// Minimal TradeAdvice for ranking — only `action`/`conviction` feed rankScore; the rest
    /// are inert placeholders (the memberwise init requires them, defaults cover the rest).
    private func adv(_ action: TradeAdvice.Action, _ conviction: Double) -> TradeAdvice {
        TradeAdvice(action: action, conviction: conviction, regime: .bullTrend,
                    rationale: [], stopPrice: nil, targetPrice: nil,
                    suggestedWeight: 0, caveat: "")
    }
    private func score(_ action: TradeAdvice.Action, _ c: Double) -> Double {
        StockSageStore.rankScore(adv(action, c))
    }

    @Test func totalOrderAcrossAllSixActionsAtEqualConviction() {
        let c = 0.5
        let ordered: [TradeAdvice.Action] = [.strongBuy, .buy, .hold, .avoid, .reduce, .sell]
        let scores = ordered.map { score($0, c) }

        for (hi, lo) in zip(scores, scores.dropFirst()) { #expect(hi > lo) }

        #expect(scores == [2.5, 1.5, 0.0, -0.1, -1.5, -2.5])
    }

    @Test func convictionTieBreakDirection() {

        #expect(score(.strongBuy, 0.8) > score(.strongBuy, 0.2))
        #expect(score(.buy, 0.8) > score(.buy, 0.2))

        #expect(score(.sell, 0.8) < score(.sell, 0.2))
        #expect(score(.reduce, 0.8) < score(.reduce, 0.2))

        #expect(score(.hold, 0.9) == score(.hold, 0.1))
        #expect(score(.avoid, 0.9) == score(.avoid, 0.1))
    }

    @Test func actionClassBoundariesTouchButNeverCross() {

        #expect(score(.buy, 1.0) <= score(.strongBuy, 0.0))
        #expect(score(.reduce, 1.0) >= score(.sell, 0.0))

        #expect(score(.strongBuy, 0.0) < score(.strongBuy, 1.0))
    }
}
