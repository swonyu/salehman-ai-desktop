import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Correlation-cluster add pre-check (pure)

struct StockSageClusterCheckTests {
    typealias CK = StockSageClusterCheck

    private let cand: [Double] = [0.01, -0.02, 0.03, -0.01]
    private var identical: [Double] { cand }
    private var negated: [Double] { cand.map { -$0 } }

    @Test func flagsAHighlyCorrelatedHolding() {
        let r = CK.check(candidate: "NEW",
                         candidateReturns: cand,
                         holdings: [("A", identical), ("B", negated)])!
        #expect(r.isConcentrating)
        #expect(r.highlyCorrelated.map(\.symbol) == ["A"])
        #expect(abs(r.highlyCorrelated.first!.correlation - 1) < 1e-9)
        #expect(r.nearest?.symbol == "A")
        #expect(r.note.contains("doubling down on A"))
    }

    @Test func anticorrelatedHoldingIsNotConcentration() {
        let r = CK.check(candidate: "NEW", candidateReturns: cand, holdings: [("B", negated)])!
        #expect(!r.isConcentrating)
        #expect(abs(r.nearest!.correlation - (-1)) < 1e-9)
        #expect(r.note.contains("adds diversification"))
    }

    @Test func skipsTheSameSymbolAndGuardsEmpties() {

        #expect(CK.check(candidate: "A", candidateReturns: cand, holdings: [("a", identical)]) == nil)
        #expect(CK.check(candidate: "NEW", candidateReturns: cand, holdings: []) == nil)
        #expect(CK.check(candidate: "NEW", candidateReturns: [0.01], holdings: [("A", identical)]) == nil)
    }

    // MARK: - Date-aligned variant (F14) — checkDated

    private func dated(_ rets: [Double], startDay: Int, hour: Int = 12) -> [(date: Date, ret: Double)] {
        rets.enumerated().map { i, r in
            (date: Date(timeIntervalSince1970: Double(startDay + i) * 86_400 + Double(hour) * 3_600), ret: r)
        }
    }

    @Test func datedDisjointCalendarsAreUnknownNotFabricated() {
        let cand5 = dated([0.01, -0.02, 0.03, -0.01, 0.02], startDay: 0)

        let disjoint = dated([0.02, -0.01, 0.02, -0.03, 0.01], startDay: 10)
        #expect(CK.checkDated(candidate: "NEW", candidateReturns: cand5, holdings: [("H", disjoint)]) == nil)

        let thinOverlap = dated([0.02, -0.01, 0.02, -0.03, 0.01], startDay: 3)
        #expect(CK.checkDated(candidate: "NEW", candidateReturns: cand5, holdings: [("H", thinOverlap)]) == nil)

        let shortCand = dated([0.01, -0.02, 0.03], startDay: 0)
        let aligned3 = dated([0.02, -0.01, 0.02], startDay: 0)
        #expect(CK.checkDated(candidate: "NEW", candidateReturns: shortCand, holdings: [("H", aligned3)]) == nil)

        let flat = dated([0.0, 0.0, 0.0, 0.0, 0.0], startDay: 0)
        #expect(CK.checkDated(candidate: "NEW", candidateReturns: cand5, holdings: [("FLAT", flat)]) == nil)
    }

    @Test func datedAlignedSeriesMatchesHandDerivedPearson() {

        let cand = dated([0.01, -0.02, 0.03, -0.01, 0.02], startDay: 0, hour: 21)
        let hold = dated([0.02, -0.01, 0.02, -0.03, 0.01], startDay: 0, hour: 3)
        guard let (r, skipped) = CK.checkDated(candidate: "NEW", candidateReturns: cand,
                                               holdings: [("H", hold)]) else {
            Issue.record("a fully aligned 5-day pair must be scorable")
            return
        }

        #expect(skipped == 0)
        #expect(r.nearest?.symbol == "H")
        #expect(abs((r.nearest?.correlation ?? 0) - 0.8007912959402325) < 1e-9)
        #expect(r.isConcentrating, "0.80079 ≥ 0.8 default threshold → flagged as concentration")
    }

    @Test func datedCrossCalendarOverlapUsesOnlyTheIntersection() {

        let cand = dated([0.05, -0.04, 0.01, -0.02, 0.03, -0.01, 0.02], startDay: 0)
        let hold = dated([0.02, -0.04, 0.06, -0.02, 0.04, 0.05, -0.03], startDay: 2)
        guard let (r, skipped) = CK.checkDated(candidate: "NEW", candidateReturns: cand,
                                               holdings: [("H", hold)]) else {
            Issue.record("a 5-common-day cross-calendar pair must be scorable")
            return
        }
        #expect(skipped == 0)
        #expect(abs((r.nearest?.correlation ?? 0) - 1.0) < 1e-9,
                "intersection days 2..6: hold = 2×cand exactly → r = +1")
        #expect(r.isConcentrating)
        #expect(r.note.contains("doubling down on H"))

        let positional = StockSagePortfolioAnalytics.correlation(cand.map(\.ret), hold.map(\.ret)) ?? 0
        #expect(abs(positional - 1.0) > 0.5,
                "positional pairing (≈0.425) must NOT be what checkDated reports")
    }

    @Test func datedMixedCoverageScoresTheAlignedHoldingAndTalliesTheSkipped() {
        let cand = dated([0.01, -0.02, 0.03, -0.01, 0.02], startDay: 0)
        let aligned = dated([0.02, -0.01, 0.02, -0.03, 0.01], startDay: 0)
        let disjoint = dated([0.02, -0.01, 0.02, -0.03, 0.01], startDay: 20)
        guard let (r, skipped) = CK.checkDated(candidate: "NEW", candidateReturns: cand,
                                               holdings: [("GOOD", aligned), ("GONE", disjoint)]) else {
            Issue.record("one scorable holding must still yield a check")
            return
        }
        #expect(skipped == 1, "the no-overlap holding is tallied as skipped (unknown), never scored as 0")
        #expect(r.nearest?.symbol == "GOOD")
        #expect(r.highlyCorrelated.map(\.symbol) == ["GOOD"])

        #expect(CK.checkDated(candidate: "GOOD", candidateReturns: cand, holdings: [("good", aligned)]) == nil)
    }

    @Test func excludesAZeroVarianceHoldingRatherThanTreatingItAsDiversifying() {

        let flat: [Double] = [0.0, 0.0, 0.0, 0.0]
        let r = CK.check(candidate: "NEW", candidateReturns: cand,
                         holdings: [("A", identical), ("FLAT", flat)])!
        #expect(r.highlyCorrelated.map(\.symbol) == ["A"])
        #expect(r.nearest?.symbol == "A")

        let onlyFlat = CK.check(candidate: "NEW", candidateReturns: cand, holdings: [("FLAT", flat)])!
        #expect(onlyFlat.nearest == nil)
        #expect(onlyFlat.highlyCorrelated.isEmpty)
        #expect(!onlyFlat.isConcentrating)
    }
}
