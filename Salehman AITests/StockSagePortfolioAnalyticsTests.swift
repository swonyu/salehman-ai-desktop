import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Portfolio risk analytics (pure)

struct StockSagePortfolioAnalyticsTests {

    typealias PA = StockSagePortfolioAnalytics

    @Test func dailyReturnsComputeCorrectly() {
        let r = PA.dailyReturns([100, 110, 99])
        #expect(r.count == 2)
        #expect(abs(r[0] - 0.10) < 1e-9)
        #expect(abs(r[1] + 0.10) < 1e-9)
    }

    @Test func maxDrawdownIsPeakToTrough() {

        #expect(abs(PA.maxDrawdown([0.1, 0.1, -0.5]) - 0.5) < 1e-9)
        #expect(PA.maxDrawdown([0.01, 0.01, 0.01]) == 0)
    }

    @Test func correlationExtremes() {
        #expect(abs((PA.correlation([0.1, 0.2, 0.3], [0.1, 0.2, 0.3]) ?? 0) - 1) < 1e-9)
        #expect(abs((PA.correlation([0.1, -0.1, 0.1, -0.1], [-0.1, 0.1, -0.1, 0.1]) ?? 0) + 1) < 1e-9)
    }

    @Test func correlationIsNilNotZeroForInsufficientOverlap() {

        #expect(PA.correlation([], []) == nil)
        #expect(PA.correlation([0.1], [0.1]) == nil)
        #expect(PA.correlation([0.1, 0.2], [0.1]) == nil)
        #expect(PA.correlation([0.1], [0.1, 0.2]) == nil)

        #expect(PA.correlation([0.1, 0.2], [0.1, 0.2]) != nil)
    }

    @Test func correlationIsNilNotZeroForAZeroVarianceSeries() {

        let flat = [100.0, 100.0, 100.0, 100.0]
        let moving: [Double] = [0.01, -0.02, 0.03, -0.01]
        #expect(PA.correlation(flat, moving) == nil)
        #expect(PA.correlation(moving, flat) == nil)
        #expect(PA.correlation(flat, flat) == nil)
    }

    @Test func averageCorrelationOfSingleHoldingIsOne() {
        #expect(PA.averageCorrelation([[0.1, 0.2, 0.3]]) == 1)
        #expect(abs(PA.averageCorrelation([[0.1, 0.2], [0.1, 0.2]]) - 1) < 1e-9)
    }

    @Test func averageCorrelationExcludesAZeroVarianceHoldingRatherThanTreatingItAsUncorrelated() {

        let a: [Double] = [0.1, 0.2, 0.3, 0.1]
        let identicalToA = a
        let flat: [Double] = [100, 100, 100, 100]
        let avg = PA.averageCorrelation([a, identicalToA, flat])
        #expect(abs(avg - 1) < 1e-9)

        #expect(PA.averageCorrelation([flat, flat]) == 1)
    }

    @Test func percentileNearestRank() {
        #expect(PA.percentile([1, 2, 3, 4, 5], 0.0) == 1)
        #expect(PA.percentile([1, 2, 3, 4, 5], 1.0) == 5)
    }

    @Test func computeRejectsTooLittleHistory() {
        #expect(PA.compute(holdings: [(1.0, [100, 101, 102])]) == nil)
        #expect(PA.compute(holdings: []) == nil)
    }

    @Test func computeReturnsSuiteWithCorrectMetadata() {
        let rising = (0..<12).map { 100.0 + Double($0) }
        let a = PA.compute(holdings: [(1000, rising), (1000, rising)])
        #expect(a != nil)
        #expect(a?.holdingsAnalyzed == 2)
        #expect(a?.observations == 11)
        #expect(abs((a?.avgCorrelation ?? 0) - 1) < 1e-6)
        #expect((a?.diversificationScore ?? 100) < 20)
        #expect(a?.maxDrawdown == 0)
        #expect(a?.calmar == nil)
    }

    @Test func aNonFiniteHoldingWeightIsExcludedRatherThanPoisoningEveryOtherHoldingsWeight() {
        let closes = (0..<12).map { 100.0 + Double($0) }
        let poisoned = PA.compute(holdings: [(.infinity, closes), (1000, closes)])
        let clean = PA.compute(holdings: [(1000, closes)])

        #expect(poisoned != nil)
        #expect(poisoned?.annualizedReturn.isFinite == true)
        #expect(abs((poisoned?.annualizedReturn ?? .nan) - (clean?.annualizedReturn ?? .nan)) < 1e-6)
        #expect(poisoned?.sharpe?.isFinite ?? true)
    }

    @Test func allNonFiniteWeightsReturnNilRatherThanACrashOrNaNSuite() {
        let closes = (0..<12).map { 100.0 + Double($0) }
        #expect(PA.compute(holdings: [(.infinity, closes), (.nan, closes)]) == nil)
    }

    @Test func ratioMetricsAreConsistentWithTheirComponents() {

        let closes: [Double] = [100, 110, 105, 115, 108, 120, 112, 118]
        let a = PA.compute(holdings: [(1000, closes)])!
        let rets = PA.dailyReturns(closes)

        #expect(abs(a.maxDrawdown - PA.maxDrawdown(rets) * 100) < 1e-6)
        #expect(abs(a.valueAtRisk95 - max(0, -PA.percentile(rets, 0.05) * 100)) < 1e-6)
        #expect(a.annualizedVolatility > 0)
        #expect(a.sharpe != nil)
        #expect(abs(a.sharpe! - a.annualizedReturn / a.annualizedVolatility) < 1e-6)
        #expect(a.maxDrawdown > 0)
        #expect(a.calmar != nil)
        #expect(abs(a.calmar! - a.annualizedReturn / a.maxDrawdown) < 1e-6)

        let n = Double(rets.count)
        let downSq = rets.reduce(0.0) { $0 + min($1, 0) * min($1, 0) }
        let downDev = (downSq / n).squareRoot() * (252.0).squareRoot() * 100
        #expect(downDev > 0)
        #expect(a.sortino != nil)
        #expect(abs(a.sortino! - a.annualizedReturn / downDev) < 1e-6)
    }

    @Test func zeroVolatilityYieldsUndefinedSharpeSortino() {

        let flat = Array(repeating: 100.0, count: 8)
        let a = PA.compute(holdings: [(1000, flat)])!
        #expect(a.annualizedVolatility == 0)
        #expect(a.sharpe == nil)
        #expect(a.sortino == nil)
    }

    @Test func correlationMatrixIsSymmetricWithUnitDiagonal() {
        let a: [Double] = [0.1, 0.2, 0.3]
        let b: [Double] = [-0.1, -0.2, -0.3]
        let m = PA.correlationMatrix([a, b])
        #expect(m.count == 2 && m[0].count == 2)
        #expect(m[0][0] == 1 && m[1][1] == 1)
        #expect(abs(m[0][1] - m[1][0]) < 1e-12)
        #expect(abs(m[0][1] + 1) < 1e-9)
        #expect(PA.correlationMatrix([[0.1, 0.2]]) == [[1.0]])
    }

    @Test func correlationMatrixShowsAZeroFallbackForAnUndefinedZeroVariancePairForDisplayOnly() {

        let a: [Double] = [0.1, 0.2, 0.3]
        let flat: [Double] = [100, 100, 100]
        let m = PA.correlationMatrix([a, flat])
        #expect(m[0][1] == 0)
        #expect(m[1][0] == 0)
    }

    @Test func correlationDefinedMaskFlagsTheUndefinedZeroVariancePair() {
        let a: [Double] = [0.1, 0.2, 0.3, 0.15]
        let b: [Double] = [0.3, 0.1, 0.25, 0.2]
        let flat: [Double] = [100, 100, 100, 100]
        let mask = PA.correlationDefinedMask([a, b, flat])

        #expect(mask[0][0] && mask[1][1] && mask[2][2])

        #expect(mask[0][1] && mask[1][0])

        #expect(!mask[0][2] && !mask[2][0])
        #expect(!mask[1][2] && !mask[2][1])

        let m = PA.correlationMatrix([a, b, flat])
        #expect(m[0][2] == 0 && !mask[0][2])
    }

    @Test func computeDoesNotTreatAFlatHoldingAsMaximallyDiversifying() {

        let flat = Array(repeating: 100.0, count: 12)
        let moving = (0..<12).map { 100.0 + Double($0 % 3) - 1 }
        let a = PA.compute(holdings: [(1000, flat), (1000, moving)])
        #expect(a != nil)
        #expect(a?.avgCorrelation == 1)
    }

    @Test func antiCorrelatedHoldingsScoreWellDiversified() {
        let a: [Double] = [100, 110, 100, 110, 100, 110, 100]
        let b: [Double] = [110, 100, 110, 100, 110, 100, 110]
        let r = PA.compute(holdings: [(1000, a), (1000, b)])
        #expect(r != nil)
        #expect((r?.avgCorrelation ?? 1) < -0.9)
        #expect((r?.diversificationScore ?? 0) > 70)
    }

    @Test func conditionalVaRAveragesTheTailAndFallsBackToVaRWhenTailIsEmpty() {

        var normal = [100.0]
        for r in [-0.10] + (1...19).map({ Double($0) / 100 }) { normal.append(normal.last! * (1 + r)) }
        let a = PA.compute(holdings: [(1000, normal)])!
        #expect(abs(a.cVaR95 - 10.0) < 1e-6)
        #expect(abs(a.valueAtRisk95 - 0.0) < 1e-6)
        #expect(a.cVaR95 > a.valueAtRisk95)

        let f = PA.compute(holdings: [(1000, [100, 90, 91, 92, 93, 94])])!
        #expect(abs(f.cVaR95 - 10.0) < 1e-6)
        #expect(f.cVaR95 == f.valueAtRisk95)
    }
}
