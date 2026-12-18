import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Per-symbol vol regime brake tests (pure, deterministic)

struct StockSageVolRegimeTests {

    typealias VR = StockSageVolRegime

    // MARK: - Helpers

    private func flatCloses(count: Int, amplitude: Double = 0.008) -> [Double] {
        var px = 100.0
        var out = [px]
        for i in 1..<count { px *= (1 + sin(Double(i)) * amplitude); out.append(px) }
        return out
    }

    /// Build a close series that starts with low-vol returns and ends with high-vol returns.
    private func lowThenHighVolCloses(total: Int = 300) -> [Double] {
        let lowVol = 0.005
        let highVol = 0.040
        var px = 100.0
        var out = [px]

        for i in 0..<272 {
            let r = sin(Double(i)) * lowVol
            px *= (1 + r); out.append(px)
        }

        for i in 0..<21 {
            let sign: Double = i % 2 == 0 ? 1 : -1
            px *= (1 + sign * highVol); out.append(px)
        }
        return out
    }

    // MARK: - Tests

    @Test func flatVolGivesPercentileNearHalfAndMultiplierOne() throws {

        let closes = flatCloses(count: 300)
        let result = try #require(VR.regime(closes: closes))

        #expect(result.percentile >= 0.3 && result.percentile <= 0.7)

        #expect(abs(result.sizingMultiplier - 1.0) < 0.01)
    }

    @Test func lowThenHighVolGivesElevatedPercentileAndReducedMultiplier() throws {
        let closes = lowThenHighVolCloses()
        let result = try #require(VR.regime(closes: closes))

        #expect(result.percentile > 0.7)

        #expect(result.sizingMultiplier < 1.0)

        #expect(result.sizingMultiplier <= 1.0)
    }

    @Test func tooShortHistoryReturnsNil() {

        let closes = flatCloses(count: 272)
        #expect(VR.regime(closes: closes, volWindow: 21, historyWindow: 252) == nil)
    }

    @Test func minimumBarsReturnsSomething() {
        let closes = flatCloses(count: 273)
        #expect(VR.regime(closes: closes, volWindow: 21, historyWindow: 252) != nil)
    }

    @Test func perturbingOnlyTheMostRecentCloseChangesCurrentVol() {

        var base = flatCloses(count: 280)
        let baseline = VR.regime(closes: base, volWindow: 21, historyWindow: 252)!
        base[base.count - 1] *= 1.15
        let perturbed = VR.regime(closes: base, volWindow: 21, historyWindow: 252)!
        #expect(abs(perturbed.current - baseline.current) > 1e-9)
    }

    @Test func sizingMultiplierNonIncreasingAcrossPercentileSweep() {

        let currentVol = 0.30
        let medianVol  = 0.20
        var prev = Double.infinity
        for step in 0...10 {
            let p = Double(step) / 10.0
            let m = VR.sizingMultiplier(percentile: p, currentVol: currentVol, medianVol: medianVol)
            #expect(m <= prev + 1e-9)
            prev = m
        }
    }

    @Test func sizingMultiplierNeverExceedsOne() {
        let medianVol = 0.20
        for step in 0...10 {
            let p = Double(step) / 10.0
            for ratio in [0.5, 1.0, 1.5, 2.0, 3.0] {
                let m = VR.sizingMultiplier(percentile: p, currentVol: medianVol * ratio, medianVol: medianVol)
                #expect(m <= 1.0 + 1e-9)
            }
        }
    }

    @Test func multiplierAtVolBelowMedianIsOne() {

        let m = VR.sizingMultiplier(percentile: 0.3, currentVol: 0.10, medianVol: 0.20)
        #expect(abs(m - 1.0) < 0.01)
    }

    @Test func caveatIsNonEmpty() {
        #expect(!VR.caveat.isEmpty)
        let closes = flatCloses(count: 300)
        if let result = VR.regime(closes: closes) {
            #expect(!result.caveat.isEmpty)
            #expect(!result.note.isEmpty)
        }
    }

    // MARK: - F17: the 0.25 hard sizing floor ("sizing never goes to 0")

    @Test func sizingMultiplierFlooredAtQuarterUnderExtremeVol() {
        #expect(VR.sizingMultiplier(percentile: 1.0, currentVol: 1.0, medianVol: 0.2) == 0.25)
        #expect(VR.sizingMultiplier(percentile: 1.0, currentVol: 100.0, medianVol: 0.2) == 0.25)
        #expect(VR.sizingMultiplier(percentile: 1.0, currentVol: 0.8, medianVol: 0.2) == 0.25)
        #expect(VR.sizingMultiplier(percentile: 1.0, currentVol: 0.6, medianVol: 0.2) > 0.25)
    }

    @Test func regimeSizingMultiplierNeverBelowFloorEndToEnd() throws {

        let closes = lowThenHighVolCloses()
        let result = try #require(VR.regime(closes: closes))
        #expect(result.sizingMultiplier >= 0.25 - 1e-12)
        #expect(result.sizingMultiplier < 1.0)
    }
}
