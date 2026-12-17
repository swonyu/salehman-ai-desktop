import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Refuse-list policy (Item A, week-horizon research roadmap #1)

struct StockSageRefuseListTests {

    @Test func policyEncodesAllSevenVerifiedRefusals() {

        #expect(StockSageRefuseList.all.count == 7)
        #expect(Set(StockSageRefuseList.all.map(\.id)).count == 7)

        for setup in StockSageRefuseList.all {
            #expect(!setup.title.isEmpty)
            if setup.id == "overnight-roundtrip" {

                #expect(setup.evidence.contains("cost-devoured"))
                #expect(setup.evidence.contains("shuttered"))
            } else {
                #expect(setup.evidence.rangeOfCharacter(from: .decimalDigits) != nil)
            }
        }

        guard let reversal = StockSageRefuseList.all.first(where: { $0.id == "naive-reversal" }) else {
            Issue.record("naive-reversal entry missing"); return
        }
        #expect(reversal.evidence.contains("−1.28"))
    }

    @Test func publishedEffectHaircutMatchesMcLeanPontiff() {

        #expect(StockSageRefuseList.outOfSampleDecay == 0.26)
        #expect(StockSageRefuseList.postPublicationDecay == 0.58)
    }

    @Test func policySurfacesStayHonest() {
        let note = StockSageRefuseList.policyNote.lowercased()
        let caveat = StockSageRefuseList.caveat.lowercased()
        #expect(note.contains("refused"))
        #expect(caveat.contains("not alpha") && caveat.contains("never a promise"))

        for banned in ["guarantee", "sure thing", "free money", "risk-free"] {
            #expect(!note.contains(banned))
        }
    }

    // MARK: - Anti-edges (L2, 2026-07-09, DISPLAY-ONLY) — verified 2026-07-03, ANY horizon

    @Test func antiEdgesHasExactlyThreeUniqueIdsDisjointFromAll() {
        #expect(StockSageRefuseList.antiEdges.count == 3)
        let antiIds = Set(StockSageRefuseList.antiEdges.map(\.id))
        #expect(antiIds.count == 3)
        let allIds = Set(StockSageRefuseList.all.map(\.id))
        #expect(antiIds.isDisjoint(with: allIds))
    }

    @Test func antiEdgesCarryLoadBearingSpecNumbers() {
        for setup in StockSageRefuseList.antiEdges {
            #expect(setup.evidence.rangeOfCharacter(from: .decimalDigits) != nil)
        }
        guard let vol = StockSageRefuseList.antiEdges.first(where: { $0.id == "vol-managed-momentum" }) else {
            Issue.record("vol-managed-momentum entry missing"); return
        }
        #expect(vol.evidence.contains("864"))
        guard let bab = StockSageRefuseList.antiEdges.first(where: { $0.id == "betting-against-beta" }) else {
            Issue.record("betting-against-beta entry missing"); return
        }
        #expect(bab.evidence.contains("60bps"))
        guard let max = StockSageRefuseList.antiEdges.first(where: { $0.id == "max-lottery" }) else {
            Issue.record("max-lottery entry missing"); return
        }
        #expect(max.evidence.contains("6.47"))
    }

    @Test func policyNoteSurfacesAllThreeAntiEdgeTitlesAndAnyHorizon() {
        let note = StockSageRefuseList.policyNote
        for setup in StockSageRefuseList.antiEdges {
            #expect(note.contains(setup.title))
        }
        #expect(note.lowercased().contains("any horizon"))
    }
}
