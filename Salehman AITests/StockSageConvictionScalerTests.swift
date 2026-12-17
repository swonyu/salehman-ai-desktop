import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Conviction-scaled, regime-gated per-trade risk cap (FASTMONEY_BACKLOG #6) — pure,

struct StockSageConvictionScalerTests {
    typealias Scaler = StockSageConvictionScaler

    private let crisisBias = 0.25
    private let bearFloorBias = 0.40
    private let bearBoundaryBias = 0.55
    private let bullBoundaryBias = 0.95
    private let bullCeilingBias = 1.25

    @Test func convictionBelowPoint3NeverExceedsBase() {
        let base = 0.01
        for conviction in [0.0, 0.1, 0.2, 0.29] {
            for bias in [crisisBias, bearFloorBias, bearBoundaryBias, bullBoundaryBias, bullCeilingBias] {
                let f = Scaler.scaledRiskFraction(base: base, conviction: conviction, regimeBias: bias)
                #expect(f <= base, "conviction \(conviction) bias \(bias) -> \(f) exceeded base \(base)")
            }
        }
    }

    @Test func crisisRegimeAlwaysFloorsAtMinRiskFractionRegardlessOfConviction() {

        for conviction in [0.0, 0.2, 0.5, 0.8, 1.0] {
            let f = Scaler.scaledRiskFraction(base: 0.01, conviction: conviction, regimeBias: crisisBias)
            #expect(f == Scaler.minRiskFraction)
            #expect(f <= 0.005)
        }
    }

    @Test func neverExceedsTheHardTwoPercentCapAcrossRealisticInputs() {
        let convictions = [0.0, 0.25, 0.5, 0.75, 1.0]
        let biases = [crisisBias, bearFloorBias, bearBoundaryBias, bullBoundaryBias, bullCeilingBias]
        for c in convictions {
            for b in biases {
                #expect(Scaler.scaledRiskFraction(base: 0.01, conviction: c, regimeBias: b) <= Scaler.maxRiskFraction)
            }
        }

        let maxRealistic = Scaler.scaledRiskFraction(base: 0.01, conviction: 1.0, regimeBias: bullCeilingBias)
        #expect(abs(maxRealistic - 0.01875) < 1e-9)
    }

    @Test func capBitesOnAnAdversarialOutOfRangeBias() {

        let f = Scaler.scaledRiskFraction(base: 0.01, conviction: 1.0, regimeBias: 10.0)
        #expect(f == Scaler.maxRiskFraction)
    }

    @Test func convictionMonotonicallyScalesUpAtAFixedRegime() {

        var last = 0.0
        for c in [0.0, 0.2, 0.4, 0.6, 0.8, 1.0] {
            let f = Scaler.scaledRiskFraction(base: 0.01, conviction: c, regimeBias: bullBoundaryBias)
            #expect(f >= last)
            last = f
        }
    }

    @Test func nonFinitOrNonPositiveBaseYieldsZero() {
        #expect(Scaler.scaledRiskFraction(base: 0, conviction: 1.0, regimeBias: 1.0) == 0)
        #expect(Scaler.scaledRiskFraction(base: -0.01, conviction: 1.0, regimeBias: 1.0) == 0)
        #expect(Scaler.scaledRiskFraction(base: .nan, conviction: 1.0, regimeBias: 1.0) == 0)
        #expect(Scaler.scaledRiskFraction(base: .infinity, conviction: 1.0, regimeBias: 1.0) == 0)
    }

    @Test func nonFiniteOrNonPositiveRegimeBiasFallsBackToNeutralOne() {

        let expectedNeutral = Scaler.scaledRiskFraction(base: 0.01, conviction: 0.7, regimeBias: 1.0)
        #expect(Scaler.scaledRiskFraction(base: 0.01, conviction: 0.7, regimeBias: 0) == expectedNeutral)
        #expect(Scaler.scaledRiskFraction(base: 0.01, conviction: 0.7, regimeBias: -5) == expectedNeutral)
        #expect(Scaler.scaledRiskFraction(base: 0.01, conviction: 0.7, regimeBias: .nan) == expectedNeutral)
        #expect(Scaler.scaledRiskFraction(base: 0.01, conviction: 0.7, regimeBias: .infinity) == expectedNeutral)
    }

    @Test func convictionClampsToZeroToOneRange() {

        let below = Scaler.scaledRiskFraction(base: 0.01, conviction: -1.0, regimeBias: 1.0)
        let atZero = Scaler.scaledRiskFraction(base: 0.01, conviction: 0.0, regimeBias: 1.0)
        #expect(below == atZero)
        let above = Scaler.scaledRiskFraction(base: 0.01, conviction: 5.0, regimeBias: 1.0)
        let atOne = Scaler.scaledRiskFraction(base: 0.01, conviction: 1.0, regimeBias: 1.0)
        #expect(above == atOne)
    }

    @Test func caveatIsAlwaysPresentAndLoadBearing() {
        #expect(!Scaler.caveat.isEmpty)
        #expect(Scaler.caveat.localizedCaseInsensitiveContains("size"))
        #expect(Scaler.caveat.localizedCaseInsensitiveContains("stop"))
    }

    @Test func smallBaseIsNeverFlooredAboveItself() {

        let f = Scaler.scaledRiskFraction(base: 0.001, conviction: 0.2, regimeBias: 1.0)
        #expect(abs(f - 0.0007) < 1e-15)
        #expect(f < Scaler.minRiskFraction)
    }

    @Test func smallBaseFloorIsHalfTheBase() {

        let f = Scaler.scaledRiskFraction(base: 0.001, conviction: 0.0, regimeBias: 0.25)
        #expect(abs(f - 0.0005) < 1e-15)
    }

    @Test func onePercentBaseFloorBehaviorIsUnchangedByTheSmallBaseFix() {

        let f = Scaler.scaledRiskFraction(base: 0.01, conviction: 0.0, regimeBias: 0.25)
        #expect(f == Scaler.minRiskFraction)
    }
}
