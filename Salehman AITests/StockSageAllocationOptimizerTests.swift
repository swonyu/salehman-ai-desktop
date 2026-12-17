import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Sharpe-max, de-correlated capital allocator (ALLOC_BACKLOG #6, "stretch")

struct StockSageAllocationOptimizerTests {
    typealias Opt = StockSageAllocationOptimizer

    private func idea(_ symbol: String, conviction: Double, entry: Double, stop: Double, target: Double,
                      closes: [Double]) -> StockSageIdea {
        StockSageIdea(symbol: symbol, market: "M", price: entry,
                      advice: TradeAdvice(action: .buy, conviction: conviction, regime: .bullTrend, rationale: [],
                                          stopPrice: stop, targetPrice: target, suggestedWeight: 0.05, caveat: "x"),
                      spark: closes)
    }

    private var lowVolCloses: [Double] { (0..<20).map { 100.0 + 0.3 * Double($0) } }

    private var noisyCloses: [Double] {
        var out: [Double] = [100.0]
        var seed = 0.37
        for _ in 0..<29 {
            seed = (seed * 9301 + 49297).truncatingRemainder(dividingBy: 233280) / 233280
            let noise = (seed - 0.5) * 3.0
            out.append(out.last! + 0.4 + noise)
        }
        return out
    }

    // MARK: - Single-idea, exact hand-derivation (isolates box/heat-cap logic)

    @Test func singleIdeaLandsExactlyAtItsBoxCapWhenHeatCapIsGenerous() {

        let only = idea("SOLO", conviction: 0.5, entry: 100, stop: 90, target: 130, closes: lowVolCloses)
        let result = Opt.optimizeSharpeDeCorrelated(ideas: [only], account: 10_000, heatCap: 0.5)!
        #expect(result.positions.count == 1)
        #expect(abs(result.positions[0].riskFraction - 0.14333333333333) < 1e-6)
        #expect(result.bindingConstraints.contains("SOLO"))
        #expect(!result.bindingConstraints.contains("heat"))
        #expect(result.converged)
    }

    @Test func singleIdeaLandsExactlyAtHeatCapWhenItsTighterThanTheBoxCap() {

        let only = idea("SOLO", conviction: 0.5, entry: 100, stop: 90, target: 130, closes: lowVolCloses)
        let result = Opt.optimizeSharpeDeCorrelated(ideas: [only], account: 10_000, heatCap: 0.05)!
        #expect(result.positions.count == 1)
        #expect(abs(result.positions[0].riskFraction - 0.05) < 1e-6)
        #expect(result.bindingConstraints.contains("heat"))
        #expect(!result.bindingConstraints.contains("SOLO"))
    }

    // MARK: - De-correlation: the actual point of this engine

    @Test func aCorrelatedPairEachGetsLessWeightThanAnIndependentEqualIdea() {

        let a = idea("A", conviction: 0.5, entry: 100, stop: 90, target: 130, closes: noisyCloses)
        let b = idea("B", conviction: 0.5, entry: 100, stop: 90, target: 130, closes: noisyCloses)
        let indepCloses = (0..<30).map { 100.0 + 0.03 * sin(Double($0) * 2 * Double.pi / 7) }
        let c = idea("C", conviction: 0.5, entry: 100, stop: 90, target: 130, closes: indepCloses)

        let result = Opt.optimizeSharpeDeCorrelated(ideas: [a, b, c], account: 10_000, heatCap: 0.10)!
        let bySymbol = Dictionary(uniqueKeysWithValues: result.positions.map { ($0.symbol, $0.riskFraction) })

        let wc = bySymbol["C"] ?? 0
        let wRedundantPair = (bySymbol["A"] ?? 0) + (bySymbol["B"] ?? 0)
        #expect(wc > 0, "the independent idea must receive SOME weight")
        #expect(wc >= wRedundantPair - 1e-6, "the independent idea should get at least as much as the redundant pair combined got individually funded")
    }

    // MARK: - Structural invariants (across every case, not just the hand-derived ones)

    @Test func noPositionEverExceedsItsOwnBoxCap() {
        let ideas = [
            idea("A", conviction: 0.9, entry: 100, stop: 95, target: 200, closes: noisyCloses),
            idea("B", conviction: 0.3, entry: 50, stop: 48, target: 54, closes: lowVolCloses),
            idea("C", conviction: 0.6, entry: 200, stop: 180, target: 260, closes: noisyCloses),
        ]
        let result = Opt.optimizeSharpeDeCorrelated(ideas: ideas, account: 50_000, heatCap: 0.30)!
        for p in result.positions {
            #expect(p.riskFraction <= p.halfKelly + 1e-6, "\(p.symbol) exceeded its own box cap")
            #expect(p.riskFraction <= StockSageKelly.maxFraction + 1e-6)
        }
    }

    @Test func theSumOfRiskFractionsNeverExceedsHeatCap() {
        let ideas = (0..<6).map { i in
            idea("SYM\(i)", conviction: 0.5 + Double(i) * 0.05, entry: 100, stop: 92, target: 120 + Double(i) * 5,
                closes: noisyCloses)
        }
        let result = Opt.optimizeSharpeDeCorrelated(ideas: ideas, account: 20_000, heatCap: 0.08)!
        let total = result.positions.reduce(0.0) { $0 + $1.riskFraction }
        #expect(total <= 0.08 + 1e-6)
    }

    @Test func resultReportsAConsistentPortfolioEVRAndVariance() {
        let ideas = [
            idea("A", conviction: 0.6, entry: 100, stop: 90, target: 140, closes: noisyCloses),
            idea("B", conviction: 0.5, entry: 50, stop: 45, target: 65, closes: lowVolCloses),
        ]
        let result = Opt.optimizeSharpeDeCorrelated(ideas: ideas, account: 10_000, heatCap: 0.10)!
        #expect(result.estPortfolioEVR > 0)
        #expect(result.estPortfolioVariance >= 0)
        if let sharpe = result.estPortfolioSharpe {
            #expect(abs(sharpe - result.estPortfolioEVR / result.estPortfolioVariance.squareRoot()) < 1e-9)
        }
    }

    // MARK: - Degenerate-input guards

    @Test func guardsDegenerateTopLevelInputs() {
        let ok = idea("A", conviction: 0.6, entry: 100, stop: 90, target: 140, closes: noisyCloses)
        #expect(Opt.optimizeSharpeDeCorrelated(ideas: [ok], account: 0, heatCap: 0.08) == nil)
        #expect(Opt.optimizeSharpeDeCorrelated(ideas: [ok], account: -100, heatCap: 0.08) == nil)
        #expect(Opt.optimizeSharpeDeCorrelated(ideas: [ok], account: 10_000, heatCap: 0) == nil)
        #expect(Opt.optimizeSharpeDeCorrelated(ideas: [ok], account: 10_000, heatCap: -0.1) == nil)
        #expect(Opt.optimizeSharpeDeCorrelated(ideas: [ok], account: 10_000, lambda: 0, heatCap: 0.08) == nil)
        #expect(Opt.optimizeSharpeDeCorrelated(ideas: [ok], account: 10_000, heatCap: 0.08, maxIterations: 0) == nil)
        #expect(Opt.optimizeSharpeDeCorrelated(ideas: [ok], account: .infinity, heatCap: 0.08) == nil)
        #expect(Opt.optimizeSharpeDeCorrelated(ideas: [], account: 10_000, heatCap: 0.08) == nil)
    }

    @Test func excludesNonBuyFamilyAndNonPositiveEVIdeas() {
        let sell = StockSageIdea(symbol: "SHORT", market: "M", price: 100,
                                  advice: TradeAdvice(action: .sell, conviction: 0.9, regime: .bearTrend, rationale: [],
                                                       stopPrice: 110, targetPrice: 80, suggestedWeight: 0.05, caveat: "x"),
                                  spark: noisyCloses)
        let negativeEV = idea("NEG", conviction: 0.0, entry: 100, stop: 90, target: 101, closes: noisyCloses)
        #expect(Opt.optimizeSharpeDeCorrelated(ideas: [sell, negativeEV], account: 10_000, heatCap: 0.08) == nil)
    }

    @Test func excludesIdeasWithTooLittleSparkHistoryRatherThanGuessingVolatility() {

        let thin = idea("THIN", conviction: 0.6, entry: 100, stop: 90, target: 140, closes: [100, 101])
        #expect(Opt.optimizeSharpeDeCorrelated(ideas: [thin], account: 10_000, heatCap: 0.08) == nil)
    }

    @Test func noStopOrTargetIsExcludedNotCrashed() {
        let noStop = StockSageIdea(symbol: "NS", market: "M", price: 100,
                                    advice: TradeAdvice(action: .buy, conviction: 0.8, regime: .bullTrend, rationale: [],
                                                         stopPrice: nil, targetPrice: 140, suggestedWeight: 0.05, caveat: "x"),
                                    spark: noisyCloses)
        #expect(Opt.optimizeSharpeDeCorrelated(ideas: [noStop], account: 10_000, heatCap: 0.08) == nil)
    }

    // MARK: - Convergence reporting

    @Test func convergedFlagAndIterationsAreConsistent() {
        let only = idea("SOLO", conviction: 0.5, entry: 100, stop: 90, target: 130, closes: lowVolCloses)
        let result = Opt.optimizeSharpeDeCorrelated(ideas: [only], account: 10_000, heatCap: 0.5, maxIterations: 100)!
        #expect(result.iterations >= 1 && result.iterations <= 100)
        #expect(result.converged)
        #expect(result.note.contains("Converged"))
    }

    @Test func caveatIsAlwaysPresentAndDisclosesLocalOptimum() {
        #expect(!Opt.caveat.isEmpty)
        #expect(Opt.caveat.localizedCaseInsensitiveContains("local optimum"))
        #expect(Opt.caveat.localizedCaseInsensitiveContains("estimate"))
    }
}
