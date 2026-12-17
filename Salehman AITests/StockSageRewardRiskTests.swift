import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Reward:risk quality (pure)

struct StockSageRewardRiskTests {

    typealias RR = StockSageRewardRisk

    @Test func strongSetupHasHighRatioAndLowBreakeven() {

        let r = RR.assess(entry: 100, stop: 90, target: 130)!
        #expect(abs(r.ratio - 3.0) < 1e-9)
        #expect(r.quality == .strong)
        #expect(abs(r.breakevenWinRate - 0.25) < 1e-9)
    }

    @Test func fairSetupAtRatioTwo() {

        let r = RR.assess(entry: 100, stop: 90, target: 120)!
        #expect(abs(r.ratio - 2.0) < 1e-9)
        #expect(r.quality == .fair)
        #expect(abs(r.breakevenWinRate - (1.0 / 3.0)) < 1e-9)
    }

    @Test func poorSetupNeedsAMajorityWinRate() {

        let r = RR.assess(entry: 100, stop: 90, target: 110)!
        #expect(abs(r.ratio - 1.0) < 1e-9)
        #expect(r.quality == .poor)
        #expect(abs(r.breakevenWinRate - 0.5) < 1e-9)
    }

    @Test func bandBoundaries() {

        #expect(RR.assess(entry: 100, stop: 90, target: 115)!.quality == .fair)
        #expect(RR.assess(entry: 100, stop: 90, target: 125)!.quality == .strong)
    }

    @Test func zeroRiskOrRewardIsNil() {
        #expect(RR.assess(entry: 100, stop: 100, target: 120) == nil)
        #expect(RR.assess(entry: 100, stop: 90, target: 100) == nil)
    }

    // MARK: - wave-11 "gross" note tests (F18) — hand-derived via derive_wave11f.swift

    @Test func noteContainsGrossLabelForStrongSetup() {

        let r = RR.assess(entry: 100, stop: 90, target: 130)!
        #expect(r.note.contains("gross"))

        #expect(r.note.contains("25.0"))
    }

    @Test func noteContainsGrossLabelAndDecimalForFairSetup() {

        let r = RR.assess(entry: 100, stop: 90, target: 120)!
        #expect(r.note.contains("gross"))

        #expect(r.note.contains("33.3"))
    }
}
