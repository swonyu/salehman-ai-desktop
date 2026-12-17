import Testing
import Foundation
@testable import Salehman_AI

// MARK: - PLAN_2026-07-08_equity2000 Stage 3 — perf probe at n≈2,400

struct StockSagePerfProbeTests {

    private func syntheticIdeas(count: Int = 2_400) -> [StockSageIdea] {
        let actions: [TradeAdvice.Action] = [.strongBuy, .buy, .hold, .reduce, .sell]
        let regimes: [TradeAdvice.Regime] = [.bullTrend, .bearTrend, .range]

        let suffixes = ["", ".SR", "-USD"]
        return (0..<count).map { i in
            let conviction = Double(i % 100) / 100.0
            let action = actions[i % actions.count]
            let regime = regimes[i % regimes.count]
            let price = 10.0 + Double(i % 500)
            let riskDistance = 1.0 + Double(i % 20) * 0.5
            let suffix = suffixes[i % suffixes.count]
            return SageFix.idea("SYM\(i)\(suffix)", conviction: conviction, action: action,
                                regime: regime, rr: 1.5 + Double(i % 5) * 0.5,
                                price: price, riskDistance: riskDistance)
        }
    }

    @Test func rankByVelocityAt2400ScaleIsWithinSanityBound() {
        let ideas = syntheticIdeas()
        #expect(ideas.count == 2_400)

        let clock = ContinuousClock()

        let elapsed = clock.measure {
            for _ in 0..<3 {
                _ = StockSageExpectedValue.rankByVelocity(ideas)
            }
        }
        let totalMs = Double(elapsed.components.seconds) * 1_000
            + Double(elapsed.components.attoseconds) / 1e15
        let perSortMs = totalMs / 3

        print("[PERF] rankByVelocity ×3 at n=\(ideas.count): total \(totalMs)ms, per-sort \(perSortMs)ms")

        #expect(totalMs < 5_000)
    }

    // MARK: - Whole-render-equivalent probe (post-ship critique verification)

    private func auxEarnings(for ideas: [StockSageIdea]) -> [String: EarningsProximity] {

        Dictionary(uniqueKeysWithValues: ideas.enumerated().compactMap { i, idea -> (String, EarningsProximity)? in
            guard i % 7 == 0 else { return nil }
            return (idea.symbol.uppercased(), EarningsProximity(daysUntil: 5, severity: .soon))
        })
    }

    private func auxLiquidity(for ideas: [StockSageIdea]) -> [String: LiquidityProfile] {

        Dictionary(uniqueKeysWithValues: ideas.enumerated().compactMap { i, idea -> (String, LiquidityProfile)? in
            guard i % 11 == 0 else { return nil }
            return (idea.symbol.uppercased(), LiquidityProfile(avgDollarVolume: 500_000, tier: .thin))
        })
    }

    private func oneWholeRenderPass(ideas: [StockSageIdea],
                                    trades: [TradeRecord],
                                    earnings: [String: EarningsProximity],
                                    liquidity: [String: LiquidityProfile],
                                    calibration: StockSageConvictionCalibration?) {
        let holds = VelocityHoldDays.defaults
        let account = 10_000.0, riskFraction = 0.01

        _ = StockSageExpectedValue.summary(ideas, trades: trades, fraction: riskFraction, holds: holds,
                                           regime: nil, earnings: earnings, liquidity: liquidity, calibration: calibration)
        _ = StockSageExpectedValue.fastLaneConcentration(ideas, holds: holds, calibration: calibration,
                                                          earnings: earnings, liquidity: liquidity)
        _ = StockSageExpectedValue.tradingDaysForLane(ideas, holds: holds, calibration: calibration)

        _ = StockSageExpectedValue.bestOpportunity(ideas, regime: nil, earnings: earnings, liquidity: liquidity, calibration: calibration)

        _ = StockSageExpectedValue.rankByVelocity(ideas, holds: holds, earnings: earnings, liquidity: liquidity, calibration: calibration)

        _ = StockSageExpectedValue.bestOpportunity(ideas, regime: nil, earnings: earnings, liquidity: liquidity, calibration: calibration)

        _ = StockSageCapitalAllocator.allocate(ideas: ideas, account: account, calibration: calibration, regime: nil)

        let lane = StockSageExpectedValue.fastLane(ideas, holds: holds, calibration: calibration, earnings: earnings, liquidity: liquidity)
        let tradingDays = StockSageExpectedValue.tradingDaysForLane(ideas, holds: holds, calibration: calibration)
        _ = StockSageExpectedValue.expectedWeeklyR(ideas, tradingDays: tradingDays, holds: holds, calibration: calibration)
        _ = StockSageExpectedValue.netExpectedWeeklyR(ideas, tradingDays: tradingDays, holds: holds, calibration: calibration,
                                                       earnings: earnings, liquidity: liquidity)
        _ = StockSageExpectedValue.fastLaneConcentration(ideas, holds: holds, calibration: calibration,
                                                          earnings: earnings, liquidity: liquidity)
        _ = StockSageExpectedValue.tradingDaysForLane(ideas, holds: holds, calibration: calibration)

        _ = StockSageTodayPlan.rankedActions(ideas, account: account, riskFraction: riskFraction, holds: holds,
                                             calibration: calibration, earnings: earnings, liquidity: liquidity)
        _ = lane
    }

    private func oneWholeRenderPassDeduped(ideas: [StockSageIdea],
                                           trades: [TradeRecord],
                                           earnings: [String: EarningsProximity],
                                           liquidity: [String: LiquidityProfile],
                                           calibration: StockSageConvictionCalibration?) {
        let holds = VelocityHoldDays.defaults
        let account = 10_000.0, riskFraction = 0.01

        _ = StockSageExpectedValue.summary(ideas, trades: trades, fraction: riskFraction, holds: holds,
                                           regime: nil, earnings: earnings, liquidity: liquidity, calibration: calibration)
        _ = StockSageExpectedValue.fastLaneConcentration(ideas, holds: holds, calibration: calibration,
                                                          earnings: earnings, liquidity: liquidity)
        _ = StockSageExpectedValue.tradingDaysForLane(ideas, holds: holds, calibration: calibration)

        _ = StockSageExpectedValue.bestOpportunity(ideas, regime: nil, earnings: earnings, liquidity: liquidity, calibration: calibration)

        _ = StockSageExpectedValue.rankByVelocity(ideas, holds: holds, earnings: earnings, liquidity: liquidity, calibration: calibration)

        _ = StockSageExpectedValue.bestOpportunity(ideas, regime: nil, earnings: earnings, liquidity: liquidity, calibration: calibration)

        _ = StockSageCapitalAllocator.allocate(ideas: ideas, account: account, calibration: calibration, regime: nil)

        let lane = StockSageExpectedValue.fastLane(ideas, holds: holds, calibration: calibration, earnings: earnings, liquidity: liquidity)
        let tradingDays = StockSageExpectedValue.tradingDaysForLane(lane: lane)
        _ = StockSageExpectedValue.expectedWeeklyR(ideas, tradingDays: tradingDays, holds: holds, calibration: calibration)
        _ = StockSageExpectedValue.netExpectedWeeklyR(lane: lane, ideas: ideas, tradingDays: tradingDays, holds: holds, calibration: calibration,
                                                       earnings: earnings, liquidity: liquidity)
        _ = StockSageExpectedValue.fastLaneConcentration(lane: lane)

        _ = StockSageTodayPlan.rankedActions(ideas, account: account, riskFraction: riskFraction, holds: holds,
                                             calibration: calibration, earnings: earnings, liquidity: liquidity)
    }

    @Test func wholeRenderEquivalentAt2400ScaleColdStart() {
        let ideas = syntheticIdeas()
        #expect(ideas.count == 2_400)
        let clock = ContinuousClock()

        let beforeElapsed = clock.measure {
            for _ in 0..<3 {
                oneWholeRenderPass(ideas: ideas, trades: [], earnings: [:], liquidity: [:], calibration: nil)
            }
        }
        let afterElapsed = clock.measure {
            for _ in 0..<3 {
                oneWholeRenderPassDeduped(ideas: ideas, trades: [], earnings: [:], liquidity: [:], calibration: nil)
            }
        }
        let beforeMs = Double(beforeElapsed.components.seconds) * 1_000 + Double(beforeElapsed.components.attoseconds) / 1e15
        let afterMs = Double(afterElapsed.components.seconds) * 1_000 + Double(afterElapsed.components.attoseconds) / 1e15
        print("[PERF] whole-render-equivalent BEFORE dedupe (cold-start) ×3 at n=\(ideas.count): total \(beforeMs)ms, per-invalidation \(beforeMs / 3)ms")
        print("[PERF] whole-render-equivalent AFTER dedupe (cold-start) ×3 at n=\(ideas.count): total \(afterMs)ms, per-invalidation \(afterMs / 3)ms")

        #expect(beforeMs < 20_000)
        #expect(afterMs < 20_000)
    }

    @Test func wholeRenderEquivalentAt2400ScaleWithEarningsAndLiquidity() {
        let ideas = syntheticIdeas()
        #expect(ideas.count == 2_400)
        let earnings = auxEarnings(for: ideas)
        let liquidity = auxLiquidity(for: ideas)
        #expect(!earnings.isEmpty && !liquidity.isEmpty)
        let clock = ContinuousClock()
        let beforeElapsed = clock.measure {
            for _ in 0..<3 {
                oneWholeRenderPass(ideas: ideas, trades: [], earnings: earnings, liquidity: liquidity, calibration: nil)
            }
        }
        let afterElapsed = clock.measure {
            for _ in 0..<3 {
                oneWholeRenderPassDeduped(ideas: ideas, trades: [], earnings: earnings, liquidity: liquidity, calibration: nil)
            }
        }
        let beforeMs = Double(beforeElapsed.components.seconds) * 1_000 + Double(beforeElapsed.components.attoseconds) / 1e15
        let afterMs = Double(afterElapsed.components.seconds) * 1_000 + Double(afterElapsed.components.attoseconds) / 1e15
        print("[PERF] whole-render-equivalent BEFORE dedupe (earnings+liquidity-aware) ×3 at n=\(ideas.count): total \(beforeMs)ms, per-invalidation \(beforeMs / 3)ms")
        print("[PERF] whole-render-equivalent AFTER dedupe (earnings+liquidity-aware) ×3 at n=\(ideas.count): total \(afterMs)ms, per-invalidation \(afterMs / 3)ms")
        #expect(beforeMs < 20_000)
        #expect(afterMs < 20_000)
    }

    // MARK: - Equivalence proof: deduped lane:-overload outputs == direct-call outputs

    @Test func dedupedFastLaneFamilyMatchesDirectCallsAt2400Scale() {
        let ideas = syntheticIdeas()
        let holds = VelocityHoldDays.defaults
        for (label, earnings, liquidity) in [("cold-start", [String: EarningsProximity](), [String: LiquidityProfile]()),
                                              ("earnings+liquidity", auxEarnings(for: ideas), auxLiquidity(for: ideas))] {
            let lane = StockSageExpectedValue.fastLane(ideas, holds: holds, calibration: nil, earnings: earnings, liquidity: liquidity)
            #expect(!lane.isEmpty, "fixture must produce a non-empty fast lane for \(label) — else this proves nothing")

            let plainLane = StockSageExpectedValue.fastLane(ideas, holds: holds, calibration: nil)
            let directDays = StockSageExpectedValue.tradingDaysForLane(ideas, holds: holds, calibration: nil)
            let dedupedDays = StockSageExpectedValue.tradingDaysForLane(lane: plainLane)
            #expect(directDays == dedupedDays, "tradingDaysForLane mismatch for \(label)")

            let directWk = StockSageExpectedValue.expectedWeeklyR(ideas, tradingDays: directDays, holds: holds, calibration: nil)
            let dedupedWk = StockSageExpectedValue.expectedWeeklyR(lane: plainLane, ideas: ideas, tradingDays: directDays, holds: holds, calibration: nil)
            #expect(directWk == dedupedWk, "expectedWeeklyR mismatch for \(label)")

            let directNetWk = StockSageExpectedValue.netExpectedWeeklyR(ideas, tradingDays: directDays, holds: holds, calibration: nil, earnings: earnings, liquidity: liquidity)
            let dedupedNetWk = StockSageExpectedValue.netExpectedWeeklyR(lane: lane, ideas: ideas, tradingDays: directDays, holds: holds, calibration: nil, earnings: earnings, liquidity: liquidity)
            #expect(directNetWk == dedupedNetWk, "netExpectedWeeklyR mismatch for \(label)")

            let directConc = StockSageExpectedValue.fastLaneConcentration(ideas, holds: holds, calibration: nil, earnings: earnings, liquidity: liquidity)
            let dedupedConc = StockSageExpectedValue.fastLaneConcentration(lane: lane)
            #expect(directConc == dedupedConc, "fastLaneConcentration mismatch for \(label)")
        }
    }

    // MARK: - Hand-derived value pin (review round, 2026-07-08)

    @Test func expectedWeeklyRLaneOverloadMatchesHandDerivedPin() {
        let ideas = [
            SageFix.idea("AAA", conviction: 0.90, action: .buy, regime: .bullTrend, rr: 2.0, price: 100.0, riskDistance: 10.0),
            SageFix.idea("BBB", conviction: 0.70, action: .buy, regime: .bullTrend, rr: 2.0, price: 100.0, riskDistance: 10.0),
            SageFix.idea("CCC", conviction: 0.50, action: .buy, regime: .bullTrend, rr: 2.0, price: 100.0, riskDistance: 10.0),
        ]
        let holds = VelocityHoldDays.defaults
        let lane = StockSageExpectedValue.fastLane(ideas, holds: holds, calibration: nil)
        #expect(lane.map(\.symbol) == ["AAA", "BBB", "CCC"], "fixture's fastLane order must match the hand derivation's assumed order — else the pin below proves nothing")

        let conc = StockSageExpectedValue.fastLaneConcentration(lane: lane)
        #expect(conc?.isConcentrated == true, "fixture must hit the 0.70-concentration-haircut case per the hand derivation")

        let tradingDays = StockSageExpectedValue.tradingDaysForLane(lane: lane)
        #expect(tradingDays == 5.0, "hand-derived tradingDays mismatch")

        let wk = StockSageExpectedValue.expectedWeeklyR(lane: lane, ideas: ideas, tradingDays: tradingDays, holds: holds, calibration: nil)
        let expected = 0.466375
        #expect(wk != nil)
        #expect(abs((wk ?? 0) - expected) < 1e-9, "expectedWeeklyR(lane:) diverged from the hand-derived pin: got \(String(describing: wk)), expected \(expected)")
    }
}
