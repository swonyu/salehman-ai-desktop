import Testing
import Foundation
@testable import Salehman_AI

struct StockSageMoneyInvariantSweepTests {

    // MARK: 1. half-Kelly never exceeds full/2 nor the 0.20 cap

    @Test func halfKellyStaysUnderFullAndCap_parametricSweep() {

        let ws: [Double] = [0.3, 0.45, 0.5, 0.55, 0.7, 0.9]
        let rs: [Double] = [0.5, 1.0, 2.0, 3.0, 5.0]
        var count = 0
        for w in ws {
            for r in rs {
                let expectedFStar = max(0.0, min(1.0, w - (1 - w) / r))
                let k = StockSageKelly.compute(winRate: w, payoffRatio: r, accountSize: 10_000)

                #expect(abs(k.fullKelly - expectedFStar) < 1e-9)

                #expect(abs(k.halfKelly - k.fullKelly / 2) < 1e-12)

                #expect(k.suggestedFraction <= k.halfKelly + 1e-12)
                #expect(k.suggestedFraction <= StockSageKelly.maxFraction + 1e-12)

                #expect(k.fullKelly >= 0 && k.fullKelly <= 1)
                count += 1
            }
        }
        #expect(count == 30)

        let hot = StockSageKelly.compute(winRate: 0.9, payoffRatio: 5.0, accountSize: 10_000)
        #expect(abs(hot.fullKelly - 0.88) < 1e-9 && abs(hot.halfKelly - 0.44) < 1e-9)
        #expect(abs(hot.suggestedFraction - 0.20) < 1e-9)
        let cold = StockSageKelly.compute(winRate: 0.3, payoffRatio: 0.5, accountSize: 10_000)
        #expect(cold.fullKelly == 0 && cold.suggestedFraction == 0)
    }

    // MARK: 2. grossRR ≥ netRR, monotone non-increasing in cost

    @Test func grossRRneverBelowNetRR_costSweep() {

        let expected: [(Double, Double)] = [
            (0, 2.000000), (5, 1.970297), (13, 1.923977),
            (30, 1.830189), (70, 1.631579), (200, 1.142857),
        ]
        var prev = Double.infinity
        var count = 0
        for (bps, wantNetRR) in expected {
            guard let e = StockSageNetEdge.evaluate(entry: 100, stop: 95, target: 110, spreadBps: bps) else {
                Issue.record("evaluate returned nil for spreadBps \(bps)"); return
            }
            #expect(abs(e.grossRR - 2.0) < 1e-9)
            #expect(abs(e.netRR - wantNetRR) < 1e-6)
            #expect(e.grossRR >= e.netRR)
            #expect(e.netRR <= prev + 1e-12)
            prev = e.netRR
            count += 1
        }
        #expect(count == 6)
    }

    // MARK: 3. dollarsAtRisk ≤ budget even when shares floor to 0

    @Test func positionSizerRespectsBudgetWhenSharesFloorToZero() {

        let cases: [(Double, Double, Double, Double)] = [
            (100, 0.01, 50, 38),
            (500, 0.005, 200, 190),
        ]
        var count = 0
        for (acct, rf, entry, stop) in cases {
            guard let ps = StockSagePositionSizer.size(account: acct, riskFraction: rf, entry: entry, stop: stop) else {
                Issue.record("size returned nil for acct \(acct)"); return
            }
            #expect(ps.shares == 0)
            #expect(ps.dollarsAtRisk == 0)
            #expect(ps.dollarsAtRisk <= acct * rf + 1e-12)
            count += 1
        }
        #expect(count == 2)
    }

    // MARK: 4. priorWinProb output stays finite and in [0.35, 0.58] for ANY input

    @Test func priorWinProbStaysInBandForAnyInputIncludingNaN() {

        let exact: [(Double, Double)] = [(0, 0.35), (0.5, 0.465), (1, 0.58), (-5, 0.35), (5, 0.58)]
        for (c, want) in exact { #expect(abs(StockSageExpectedValue.priorWinProb(c) - want) < 1e-9) }
        for c in [Double.infinity, -Double.infinity, Double.nan] {
            let r = StockSageExpectedValue.priorWinProb(c)
            #expect(r.isFinite)
            #expect(r >= 0.35 && r <= 0.58)
        }
    }
}
