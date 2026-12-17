import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Crypto net-edge honesty (CRYPTO_RISK #2)

struct StockSageCryptoHonestyTests {
    typealias H = StockSageCryptoHonesty

    private func uptrendHistory() -> StockSagePriceHistory {

        let closes = (0..<600).map { 100.0 + Double($0) }
        return StockSagePriceHistory(
            symbol: "TST-USD",
            dates: closes.enumerated().map { Date(timeIntervalSince1970: Double($0.offset) * 86_400) },
            opens: closes, highs: closes.map { $0 + 1 }, lows: closes.map { $0 - 1 },
            closes: closes, volumes: closes.map { _ in 1000 })
    }

    @Test func classifyCoversEveryVerdictBranchHonestly() {

        let thin = H.classify(grossTotalR: 9, netTotalRMid: 8, netTotalRWorst: 7, trades: 30,
                              thinNote: "THIN crypto liquidity (~$3.0M/day est.) — modeled fills are optimistic.")
        #expect(!thin.survivesMid && !thin.survivesWorst && thin.verdict.contains("UNPROVEN"))
        let noise = H.classify(grossTotalR: 9, netTotalRMid: 8, netTotalRWorst: 7, trades: 19)
        #expect(!noise.survivesMid && noise.verdict.contains("noise"))
        let noGross = H.classify(grossTotalR: -1, netTotalRMid: -2, netTotalRWorst: -3, trades: 30)
        #expect(!noGross.survivesMid && noGross.verdict.contains("BEFORE costs"))
        let flip = H.classify(grossTotalR: 5, netTotalRMid: -0.5, netTotalRWorst: -1, trades: 30)
        #expect(!flip.survivesMid && flip.verdict.contains("net-negative") && flip.verdict.contains("Do not trade"))
        let fragile = H.classify(grossTotalR: 5, netTotalRMid: 2, netTotalRWorst: -0.1, trades: 30)
        #expect(fragile.survivesMid && !fragile.survivesWorst && fragile.verdict.contains("fragile"))
        let survives = H.classify(grossTotalR: 5, netTotalRMid: 4, netTotalRWorst: 2, trades: 30)
        #expect(survives.survivesMid && survives.survivesWorst && survives.verdict.contains("estimate"))
        for v in [thin, noise, noGross, flip, fragile, survives] {
            #expect(!v.verdict.lowercased().contains("guarantee") && !v.verdict.lowercased().contains("risk-free"))
        }
    }

    @Test func evaluateComposesTheRealBacktesterExactly() {
        let history = uptrendHistory()
        let costs = StockSageNetEdge.cryptoCosts(forSymbol: "BTC-USD", advDollar: nil)
        let h = H.evaluate(history, costs: costs)
        #expect(h.trades > 0)
        let independentGross = StockSageBacktester.run(history, costs: nil)
        #expect(h.grossAvgR == independentGross.avgR && h.grossTotalR == independentGross.totalR)
        #expect(h.netAvgRMid < h.grossAvgR)
        #expect(h.netAvgRWorst <= h.netAvgRMid)
        #expect(h.frictionDragR > 0 && abs(h.frictionDragR - (h.grossAvgR - h.netAvgRMid)) < 1e-12)
        #expect(H.evaluate(history, costs: costs) == h)
    }

    @Test func thinLiquidityGateForcesUnproven() {

        let history = uptrendHistory()
        let gate = StockSageCryptoLiquidityGate.assess(symbol: "TST-USD", closes: history.closes,
                                                       opens: history.opens, volumes: history.volumes)
        guard let gate else { Issue.record("gate nil for a -USD symbol"); return }
        #expect(gate.isThinForCrypto)
        let h = H.evaluate(history, costs: StockSageNetEdge.cryptoCosts(forSymbol: "TST-USD", advDollar: gate.advDollar),
                           liquidityGate: gate)
        #expect(h.trades > 0)
        #expect(!h.edgeSurvivesCostsMid && !h.edgeSurvivesCostsWorst)
        #expect(h.verdict.contains("UNPROVEN") && h.liquidityGate == gate)
    }

    @Test func caveatIsPermanentAndHedged() {
        let c = StockSageCryptoHonesty.caveat.lowercased()
        #expect(c.contains("estimate") && c.contains("past performance") && !c.contains("guarantee"))
    }

    // MARK: - Audit 2026-07-12 #1 — crypto band-vs-priced optimism disclosure

    @Test func cryptoOptimismNoteFiresOnlyWhenBandLowExceedsPricedCost() {
        let priced = StockSageNetEdge.defaultCosts(forSymbol: "TST-USD").roundTripBps

        let thinAdv = StockSageLiquidity.thinBelow - 1
        let thinBand = StockSageNetEdge.cryptoCosts(forSymbol: "ALT-USD", advDollar: thinAdv)
        #expect(thinBand.estimateLowBps > priced)
        #expect(!StockSageNetEdge.costsDisplayNote(forSymbol: "ALT-USD", advDollar: thinAdv).isEmpty)
        #expect(StockSageNetEdge.costsOptimismSentence(forSymbol: "ALT-USD", advDollar: thinAdv) != nil)

        let sentence = StockSageNetEdge.costsOptimismSentence(forSymbol: "ALT-USD", advDollar: thinAdv)!.lowercased()
        #expect(sentence.contains("optimistic") && sentence.contains("floor") && !sentence.contains("guarantee"))

        #expect(StockSageNetEdge.cryptoCosts(forSymbol: "BTC-USD", advDollar: nil).estimateLowBps < priced)
        #expect(StockSageNetEdge.costsDisplayNote(forSymbol: "BTC-USD", advDollar: nil).isEmpty)
        #expect(StockSageNetEdge.costsOptimismSentence(forSymbol: "BTC-USD", advDollar: nil) == nil)

        #expect(StockSageNetEdge.costsDisplayNote(forSymbol: "AAPL", advDollar: nil).isEmpty)
        #expect(StockSageNetEdge.costsOptimismSentence(forSymbol: "AAPL", advDollar: nil) == nil)
    }
}
