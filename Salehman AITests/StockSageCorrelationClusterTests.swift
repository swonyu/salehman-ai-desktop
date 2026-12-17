import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Correlation clusters (pure)

struct StockSageCorrelationClusterTests {

    typealias CC = StockSageCorrelationCluster

    @Test func findsTheMutuallyCorrelatedBlock() {

        let m = CorrelationMatrix(symbols: ["AAA", "BBB", "CCC", "DDD"], matrix: [
            [1.0, 0.8, 0.8, 0.1],
            [0.8, 1.0, 0.8, 0.1],
            [0.8, 0.8, 1.0, 0.1],
            [0.1, 0.1, 0.1, 1.0],
        ])
        let c = CC.largest(m)!
        #expect(c.symbols == ["AAA", "BBB", "CCC"])
        #expect(abs(c.minPairwise - 0.8) < 1e-9)
        #expect(c.note.contains("~1 bet"))
    }

    @Test func uncorrelatedBookHasNoCluster() {
        let m = CorrelationMatrix(symbols: ["A", "B", "C"], matrix: [
            [1.0, 0.3, 0.2],
            [0.3, 1.0, 0.25],
            [0.2, 0.25, 1.0],
        ])
        #expect(CC.largest(m) == nil)
    }

    @Test func pairIsNotACluster() {

        let m = CorrelationMatrix(symbols: ["A", "B", "C"], matrix: [
            [1.0, 0.9, 0.1],
            [0.9, 1.0, 0.1],
            [0.1, 0.1, 1.0],
        ])
        #expect(CC.largest(m) == nil)
    }

    @Test func growsToTheFullCliqueWhenAllCorrelated() {
        let m = CorrelationMatrix(symbols: ["W", "X", "Y", "Z"], matrix: [
            [1.0, 0.9, 0.9, 0.9],
            [0.9, 1.0, 0.9, 0.9],
            [0.9, 0.9, 1.0, 0.9],
            [0.9, 0.9, 0.9, 1.0],
        ])
        let c = CC.largest(m)!
        #expect(c.symbols.count == 4)
        #expect(abs(c.minPairwise - 0.9) < 1e-9)
    }

    @Test func tooFewSymbolsIsNil() {
        let m = CorrelationMatrix(symbols: ["A", "B"], matrix: [[1.0, 0.9], [0.9, 1.0]])
        #expect(CC.largest(m) == nil)
    }
}

// MARK: - Effective bets (Kish/design-effect concentration diagnostic, L1 2026-07-09)

struct StockSageEffectiveBetsTests {

    typealias CC = StockSageCorrelationCluster

    @Test func threeIdenticalSeriesGiveFullyConcentratedNEffOfOne() {

        let s = (0..<20).map { $0 % 2 == 0 ? 1.0 : -1.0 }
        let eb = CC.effectiveBets(symbols: ["AAA", "BBB", "CCC"], returns: [s, s, s])
        #expect(eb != nil)
        guard let eb else { Issue.record("effectiveBets returned nil"); return }
        #expect(abs(eb.meanPairwise - 1.0) < 1e-9)
        #expect(abs(eb.nEff - 1.0) < 1e-9)
        #expect(eb.n == 3)
        #expect(eb.windowBars == 20)
    }

    @Test func periodFourOrthogonalPatternGivesNEffOfOnePointEight() {

        let s2 = (0..<20).map { [1.0, 1.0, -1.0, -1.0][$0 % 4] }
        let s3 = (0..<20).map { [1.0, -1.0, 1.0, -1.0][$0 % 4] }
        let eb = CC.effectiveBets(symbols: ["A", "B", "C"], returns: [s2, s2, s3])
        #expect(eb != nil)
        guard let eb else { Issue.record("effectiveBets returned nil"); return }
        #expect(abs(eb.meanPairwise - 1.0 / 3.0) < 1e-9)
        #expect(abs(eb.nEff - 1.8) < 1e-9)
    }

    @Test func negativeCorrelationRaisesRawAboveNAndClamps() {

        let a = [2.0, -1.0, -1.0]
        let b = [-1.0, 2.0, -1.0]
        let eb = CC.effectiveBets(symbols: ["X", "Y"], returns: [a, b], minBars: 3)
        #expect(eb != nil)
        guard let eb else { Issue.record("effectiveBets returned nil"); return }
        #expect(abs(eb.meanPairwise - (-0.5)) < 1e-9)
        #expect(abs(eb.nEff - 2.0) < 1e-9)
    }

    @Test func perfectNegativeCorrelationAtNTwoIsNilDenominatorZero() {

        let eb = CC.effectiveBets(symbols: ["X", "Y"], returns: [[1.0, -1.0], [-1.0, 1.0]], minBars: 2)
        #expect(eb == nil)
    }

    @Test func fewerThanTwoSymbolsIsNil() {
        #expect(CC.effectiveBets(symbols: ["A"], returns: [[1.0, -1.0]], minBars: 2) == nil)
        #expect(CC.effectiveBets(symbols: [], returns: []) == nil)
    }

    @Test func mismatchedSymbolAndReturnCountsIsNil() {
        #expect(CC.effectiveBets(symbols: ["A", "B"], returns: [[1.0, -1.0]], minBars: 2) == nil)
    }

    @Test func duplicateSymbolsIsNil() {
        let s = [1.0, -1.0, 1.0, -1.0]
        #expect(CC.effectiveBets(symbols: ["A", "A"], returns: [s, s], minBars: 4) == nil)
    }

    @Test func windowShorterThanMinBarsIsNil() {

        let s = [1.0, -1.0, 1.0, -1.0, 1.0]
        #expect(CC.effectiveBets(symbols: ["A", "B"], returns: [s, s]) == nil)
    }

    @Test func zeroVariancePairsAreExcludedNotCountedAsZero() {
        let wiggle: [Double] = (0..<24).map { Double($0 % 4) - 1.5 }
        let flat = [Double](repeating: 0, count: 24)
        let eb = StockSageCorrelationCluster.effectiveBets(
            symbols: ["A", "B", "C"], returns: [wiggle, wiggle, flat], minBars: 20)
        #expect(eb != nil)
        #expect(abs((eb?.meanPairwise ?? 0) - 1.0) < 1e-12)
        #expect(abs((eb?.nEff ?? 0) - 1.0) < 1e-12)
    }

    @Test func allPairsUndefinedIsNil() {
        let flat = [Double](repeating: 0, count: 24)
        let eb = StockSageCorrelationCluster.effectiveBets(
            symbols: ["A", "B"], returns: [flat, flat], minBars: 20)
        #expect(eb == nil)
    }
}
