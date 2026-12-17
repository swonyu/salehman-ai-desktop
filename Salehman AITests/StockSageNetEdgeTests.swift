import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Cost-aware net edge (pure)

struct StockSageNetEdgeTests {
    typealias NE = StockSageNetEdge

    @Test func breakEvenWinRateIsTheAfterCostBar() {

        let e = NE.evaluate(entry: 100, stop: 90, target: 130)!
        #expect(abs(e.netRR - 3) < 1e-9)
        #expect(abs((e.breakEvenWinRate ?? -1) - 0.25) < 1e-9)
        #expect(e.clearsCost(estWinProb: 0.40))
        #expect(!e.clearsCost(estWinProb: 0.20))

        let dead = NE.evaluate(entry: 100, stop: 99, target: 100.5, spreadBps: 100, slippageBps: 100)!
        #expect(dead.netRR <= 0)
        #expect(dead.breakEvenWinRate == nil)
        #expect(!dead.clearsCost(estWinProb: 0.99))
    }

    @Test func wideSetupBarelyDentedByCosts() {

        let e = NE.evaluate(entry: 100, stop: 95, target: 110,
                            spreadBps: 20, slippageBps: 10, commissionPerShare: 0.05, winProb: 0.5)!
        #expect(abs(e.grossRR - 2) < 1e-9)
        #expect(abs(e.costPerShare - 0.35) < 1e-9)
        #expect(abs(e.netRR - 9.65 / 5.35) < 1e-9)
        #expect(abs(e.costAsPctOfReward - 0.035) < 1e-9)
        #expect(abs(e.netExpectancyR! - 0.43) < 1e-9)
        #expect(!e.costErodesEdge)
        #expect(e.verdict.contains("acceptable"))
    }

    @Test func thinScalpEatenAliveByCosts() {

        let e = NE.evaluate(entry: 100, stop: 99, target: 101,
                            spreadBps: 50, slippageBps: 50, commissionPerShare: 0.10)!
        #expect(abs(e.costPerShare - 1.10) < 1e-9)
        #expect(e.netRR <= 0)
        #expect(e.costErodesEdge)
        #expect(e.verdict.contains("Costs exceed the target"))
    }

    @Test func zeroCostsLeaveGrossUnchanged() {
        let e = NE.evaluate(entry: 100, stop: 90, target: 130)!
        #expect(abs(e.grossRR - 3) < 1e-9 && abs(e.netRR - 3) < 1e-9)
        #expect(e.costPerShare == 0 && e.costAsPctOfReward == 0)
        #expect(e.netExpectancyR == nil)
    }

    @Test func defaultCostsScaleByAssetClass() {
        #expect(NE.defaultCosts(forSymbol: "BTC-USD").assetClass == "crypto")

        #expect(NE.defaultCosts(forSymbol: "BTC-USD").roundTripBps == 70)
        #expect(NE.defaultCosts(forSymbol: "BTC-USD").takerFeeBps == 20)
        #expect(NE.defaultCosts(forSymbol: "EURUSD=X").assetClass == "FX")
        #expect(NE.defaultCosts(forSymbol: "EURUSD=X").roundTripBps == 7)
        #expect(NE.defaultCosts(forSymbol: "^GSPC").assetClass == "index")

        #expect(NE.defaultCosts(forSymbol: "2222.SR").assetClass == "intl (Tadawul)")
        #expect(NE.defaultCosts(forSymbol: "2222.SR").roundTripBps == 60)

        #expect(NE.defaultCosts(forSymbol: "RELIANCE.NS").assetClass == "intl (EM)")
        #expect(NE.defaultCosts(forSymbol: "RELIANCE.NS").roundTripBps == 60)

        #expect(NE.defaultCosts(forSymbol: "7203.T").assetClass == "intl")
        #expect(NE.defaultCosts(forSymbol: "7203.T").roundTripBps == 30)
        #expect(NE.defaultCosts(forSymbol: "AAPL").assetClass == "US large-cap")
        #expect(NE.defaultCosts(forSymbol: "AAPL").roundTripBps == 13)

        let cr = NE.defaultCosts(forSymbol: "BTC-USD"), us = NE.defaultCosts(forSymbol: "AAPL")
        let eCr = NE.evaluate(entry: 100, stop: 90, target: 130, spreadBps: cr.spreadBps, slippageBps: cr.slippageBps)!
        let eUs = NE.evaluate(entry: 100, stop: 90, target: 130, spreadBps: us.spreadBps, slippageBps: us.slippageBps)!
        #expect(eCr.netRR < eUs.netRR)
    }

    @Test func emSuffixTierRoutesEveryUniverseMarketToTheSame60bps() {

        for sym in ["RELIANCE.NS", "500325.BO", "600519.SS", "PETR4.SA", "AMXB.MX",
                    "EMAAR.AE", "QNBK.QA", "COMI.CA", "NPN.JO"] {
            let c = NE.defaultCosts(forSymbol: sym)
            #expect(c.assetClass == "intl (EM)", "\(sym) assetClass")
            #expect(c.roundTripBps == 60, "\(sym) roundTripBps")
            #expect(c.takerFeeBps == 30, "\(sym) takerFeeBps")
        }

        for sym in ["7203.T", "SHEL.L", "0700.HK", "SAP.DE", "RY.TO"] {
            let c = NE.defaultCosts(forSymbol: sym)
            #expect(c.assetClass == "intl", "\(sym) assetClass")
            #expect(c.roundTripBps == 30, "\(sym) roundTripBps")
        }

        #expect(NE.defaultCosts(forSymbol: "005930.KS").assetClass == "intl")
        #expect(NE.defaultCosts(forSymbol: "005930.KS").roundTripBps == 30)
        #expect(NE.defaultCosts(forSymbol: "2330.TW").assetClass == "intl")
        #expect(NE.defaultCosts(forSymbol: "2330.TW").roundTripBps == 30)

        #expect(NE.defaultCosts(forSymbol: "2222.SR").assetClass == "intl (Tadawul)")
        #expect(NE.defaultCosts(forSymbol: "2222.SR").roundTripBps == 60)

        #expect(NE.defaultCosts(forSymbol: "^TASI.SR").assetClass == "index")
        #expect(NE.defaultCosts(forSymbol: "^TASI.SR").roundTripBps == 8)

        #expect(NE.defaultCosts(forSymbol: "AAPL").assetClass == "US large-cap")
        #expect(NE.defaultCosts(forSymbol: "AAPL").roundTripBps == 13)
        #expect(NE.defaultCosts(forSymbol: "BRK-B").assetClass == "US large-cap")
        #expect(NE.defaultCosts(forSymbol: "BRK-B").roundTripBps == 13)

        let em = NE.defaultCosts(forSymbol: "RELIANCE.NS")
        let intl = NE.defaultCosts(forSymbol: "7203.T")
        let us = NE.defaultCosts(forSymbol: "AAPL")
        let eEm = NE.evaluate(entry: 100, stop: 90, target: 130, spreadBps: em.spreadBps, slippageBps: em.slippageBps, takerFeeBps: em.takerFeeBps)!
        let eIntl = NE.evaluate(entry: 100, stop: 90, target: 130, spreadBps: intl.spreadBps, slippageBps: intl.slippageBps, takerFeeBps: intl.takerFeeBps)!
        let eUs2 = NE.evaluate(entry: 100, stop: 90, target: 130, spreadBps: us.spreadBps, slippageBps: us.slippageBps, takerFeeBps: us.takerFeeBps)!
        #expect(eEm.netRR < eIntl.netRR)
        #expect(eIntl.netRR < eUs2.netRR)
    }

    @Test func worksForShortsAndGuardsDegenerate() {

        let s = NE.evaluate(entry: 100, stop: 105, target: 90, spreadBps: 0, slippageBps: 0)!
        #expect(abs(s.grossRR - 2) < 1e-9)
        #expect(NE.evaluate(entry: 100, stop: 100, target: 110) == nil)
        #expect(NE.evaluate(entry: 100, stop: 95, target: 100) == nil)
    }

    @Test func netExpectancyRAtExtremeWinProbs() {
        let e0 = StockSageNetEdge.evaluate(entry: 100, stop: 90, target: 130, winProb: 0)!
        let e1 = StockSageNetEdge.evaluate(entry: 100, stop: 90, target: 130, winProb: 1)!
        #expect(abs(e0.netExpectancyR! - (-1.0)) < 1e-9)
        #expect(abs(e1.netExpectancyR! - 3.0) < 1e-9)
    }

    @Test func financingCostShrinksNetFiguresAndDefaultsToZero() {

        let noFinancing = NE.evaluate(entry: 100, stop: 90, target: 130, winProb: 0.5)!
        #expect(abs(noFinancing.netRR - 3.0) < 1e-9)
        #expect(abs(noFinancing.netExpectancyR! - 1.0) < 1e-9)

        let withFinancing = NE.evaluate(entry: 100, stop: 90, target: 130,
                                        annualFinancingRate: 0.10, holdDays: 365, winProb: 0.5)!
        #expect(abs(withFinancing.netRR - 1.0) < 1e-9)
        #expect(abs(withFinancing.netExpectancyR! - 0.0) < 1e-9)
        #expect(withFinancing.costPerShare > noFinancing.costPerShare)

        let explicitZero = NE.evaluate(entry: 100, stop: 90, target: 130,
                                       annualFinancingRate: 0, holdDays: 0, winProb: 0.5)!
        #expect(abs(explicitZero.costPerShare - noFinancing.costPerShare) < 1e-9)
        #expect(abs(explicitZero.netRR - noFinancing.netRR) < 1e-9)
        #expect(abs(explicitZero.netExpectancyR! - noFinancing.netExpectancyR!) < 1e-9)

        let negativeInputs = NE.evaluate(entry: 100, stop: 90, target: 130,
                                         annualFinancingRate: -0.5, holdDays: -100, winProb: 0.5)!
        #expect(abs(negativeInputs.costPerShare - noFinancing.costPerShare) < 1e-9)
        #expect(abs(negativeInputs.netRR - noFinancing.netRR) < 1e-9)
        #expect(abs(negativeInputs.netExpectancyR! - noFinancing.netExpectancyR!) < 1e-9)
    }

    @Test func hairThinStopCapsNetFiguresAtTheSame50to1CeilingEvUses() {

        let e = NE.evaluate(entry: 100, stop: 99.99, target: 110,
                            spreadBps: 8, slippageBps: 5, winProb: 0.5)!
        #expect(abs(e.grossRR - 1000) < 1)
        #expect(e.netRR < 10)
        #expect(abs(e.netRR - 0.37 / 0.14) < 1e-6)
        #expect(e.netExpectancyR! < 20)
        #expect(abs(e.netExpectancyR! - 11.5) < 1e-3)
        #expect(e.breakEvenWinRate! > 0.2)
        #expect(!e.clearsCost(estWinProb: 0.05))
    }

    // MARK: - costsDisplayLabel (F-round-j FIX 1: DISPLAY-only band for crypto)

    @Test func costsDisplayLabelShowsFlatPointForNonCrypto() {

        #expect(NE.costsDisplayLabel(forSymbol: "EURUSD=X", advDollar: nil) == "~7bps est. FX")
        #expect(NE.costsDisplayLabel(forSymbol: "^GSPC", advDollar: nil) == "~8bps est. index")
        #expect(NE.costsDisplayLabel(forSymbol: "SAP.DE", advDollar: nil) == "~30bps est. intl")
        #expect(NE.costsDisplayLabel(forSymbol: "2222.SR", advDollar: nil) == "~60bps est. intl (Tadawul)")
        #expect(NE.costsDisplayLabel(forSymbol: "RELIANCE.NS", advDollar: nil) == "~60bps est. intl (EM)")
        #expect(NE.costsDisplayLabel(forSymbol: "AAPL", advDollar: nil) == "~13bps est. US large-cap")
    }

    @Test func costsDisplayLabelShowsTierAwareBandForCrypto() {

        #expect(NE.costsDisplayLabel(forSymbol: "BTC-USD", advDollar: nil) == "~21–54bps est. crypto")
        #expect(NE.costsDisplayLabel(forSymbol: "ETH-USD", advDollar: 1) == "~21–54bps est. crypto")
        #expect(NE.costsDisplayLabel(forSymbol: "SOL-USD", advDollar: 60_000_000) == "~34–86bps est. crypto")
        #expect(NE.costsDisplayLabel(forSymbol: "SOL-USD", advDollar: nil) == "~70–180bps est. crypto")
        #expect(NE.costsDisplayLabel(forSymbol: "SOL-USD", advDollar: 10_000_000) == "~70–180bps est. crypto")
        #expect(NE.costsDisplayLabel(forSymbol: "ALT-USD", advDollar: 500_000) == "~160–440bps est. crypto")

        #expect(!NE.costsDisplayLabel(forSymbol: "ALT-USD", advDollar: 500_000).contains("70bps"))
    }

    @Test func costsDisplayLabelNeverChangesTheUnderlyingGateMath() {

        let before = NE.defaultCosts(forSymbol: "BTC-USD")
        _ = NE.costsDisplayLabel(forSymbol: "BTC-USD", advDollar: 500_000)
        let after = NE.defaultCosts(forSymbol: "BTC-USD")
        #expect(before == after)
        #expect(after.roundTripBps == 70)
    }
    // MARK: - F2 per-order commission minimums (OWNER-SIGNED 2026-07-10, "Ship F2" — TRIAGE

    @Test func evaluateWithNilNotionalIsByteIdenticalDespiteAMinimum() throws {
        let base = try #require(NE.evaluate(entry: 100, stop: 90, target: 140,
                                            spreadBps: 20, slippageBps: 10))
        let withMin = try #require(NE.evaluate(entry: 100, stop: 90, target: 140,
                                               spreadBps: 20, slippageBps: 10,
                                               perOrderMinimum: 1.30, orderNotional: nil))
        #expect(base == withMin)
    }

    @Test func perOrderMinimumDominatesSmallOrdersAndVanishesOnLarge() throws {
        let small = try #require(NE.evaluate(entry: 100, stop: 90, target: 140,
                                             spreadBps: 20, slippageBps: 10,
                                             perOrderMinimum: 1.30, orderNotional: 400))
        #expect(abs(small.netRR - 39.05 / 10.95) < 1e-12)
        let large = try #require(NE.evaluate(entry: 100, stop: 90, target: 140,
                                             spreadBps: 20, slippageBps: 10,
                                             perOrderMinimum: 1.30, orderNotional: 100_000))
        #expect(abs(large.netRR - 39.6974 / 10.3026) < 1e-12)
        let bpsOnly = try #require(NE.evaluate(entry: 100, stop: 90, target: 140,
                                               spreadBps: 20, slippageBps: 10))

        #expect(small.netRR < large.netRR)
        #expect(large.netRR < bpsOnly.netRR)
    }

    @Test func defaultCostsCarryPerOrderMinimumOnIntlTiersOnly() {
        #expect(NE.defaultCosts(forSymbol: "SAP.DE").perOrderMinimum == 1.30)
        #expect(NE.defaultCosts(forSymbol: "2222.SR").perOrderMinimum == 1.30)
        #expect(NE.defaultCosts(forSymbol: "RELIANCE.NS").perOrderMinimum == 1.30)
        #expect(NE.defaultCosts(forSymbol: "AAPL").perOrderMinimum == 0)
        #expect(NE.defaultCosts(forSymbol: "^GSPC").perOrderMinimum == 0)
        #expect(NE.defaultCosts(forSymbol: "EURUSD=X").perOrderMinimum == 0)
        #expect(NE.defaultCosts(forSymbol: "BTC-USD").perOrderMinimum == 0)
    }
}
