import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Vol-of-vol sizing-reliability read (pure, deterministic)

struct StockSageVolStabilityTests {

    typealias VS = StockSageVolStability

    // MARK: - Helpers

    private func closes(fromReturns rets: [Double]) -> [Double] {
        var px = 100.0
        var out = [px]
        for r in rets { px *= (1 + r); out.append(px) }
        return out
    }

    private func flatVolCloses(magnitude: Double = 0.01, bars: Int = 200) -> [Double] {
        let rets = (0..<bars).map { $0 % 2 == 0 ? magnitude : -magnitude }
        return closes(fromReturns: rets)
    }

    private func alternatingVolCloses(
        calmMag: Double = 0.002,
        violentMag: Double = 0.05,
        blockLen: Int = 30,
        cycles: Int = 3,
        totalBars: Int = 200
    ) -> [Double] {
        var rets: [Double] = []
        var bar = 0
        var calm = true
        while bar < totalBars {
            let mag = calm ? calmMag : violentMag
            for j in 0..<blockLen where bar + j < totalBars {
                rets.append((bar + j) % 2 == 0 ? mag : -mag)
            }
            bar += blockLen
            calm.toggle()
        }
        return closes(fromReturns: rets)
    }

    // MARK: - Test 1: Constant-vol series → CoV ≈ 0, band == .steady, sizingReliability ≈ 1

    @Test func constantVolSeriesIsSteadyAndFullyReliable() throws {

        let c = flatVolCloses(magnitude: 0.01, bars: 200)

        #expect(c.count >= 21 + 126)

        let vs = VS.volStability(closes: c)
        let result = try #require(vs)

        #expect(result.coeffOfVariation < 0.02)
        #expect(result.band == .steady)
        #expect(result.sizingReliability > 0.98)
        #expect(!result.caveat.isEmpty)
    }

    // MARK: - Test 2: Alternating calm/violent series → high CoV, band == .erratic, reliability < steady

    @Test func alternatingCalmViolentSeriesIsErraticAndLessReliable() throws {
        let calmCloses = flatVolCloses(magnitude: 0.01, bars: 200)
        let violentCloses = alternatingVolCloses(calmMag: 0.002, violentMag: 0.05, blockLen: 25, cycles: 4, totalBars: 200)

        let steadyResult = try #require(VS.volStability(closes: calmCloses))
        let erraticResult = try #require(VS.volStability(closes: violentCloses))

        #expect(erraticResult.coeffOfVariation > 0.35)
        #expect(erraticResult.band == .erratic)
        #expect(erraticResult.sizingReliability < steadyResult.sizingReliability)
    }

    // MARK: - Test 3: Insufficient bars → nil

    @Test func insufficientBarsReturnsNil() {
        let volWindow = 21
        let historyWindow = 126
        let exactlyOneLess = volWindow + historyWindow - 1

        let rets = [Double](repeating: 0.01, count: exactlyOneLess - 1)
        let c146 = closes(fromReturns: rets)
        #expect(c146.count == exactlyOneLess)
        #expect(VS.volStability(closes: c146) == nil)

        #expect(VS.volStability(closes: []) == nil)

        let c100 = closes(fromReturns: [Double](repeating: 0.005, count: 99))
        #expect(VS.volStability(closes: c100) == nil)
    }

    @Test func invalidWindowsAreSkippedAndTheMinValidWindowFloorApplies() throws {

        var c = flatVolCloses(magnitude: 0.01, bars: 200)
        let fill = c[90]
        for i in 90...110 { c[i] = fill }
        let skipped = try #require(VS.volStability(closes: c))
        #expect(skipped.sizingReliability > 0 && skipped.sizingReliability <= 1)

        var c2 = flatVolCloses(magnitude: 0.01, bars: 200)
        let fill2 = c2[80]
        for i in 80...200 { c2[i] = fill2 }
        #expect(VS.volStability(closes: c2) == nil)
    }

    // MARK: - Test 4: sizingReliability ∈ [0,1] and monotone non-increasing across a CoV sweep

    @Test func sizingReliabilityInRangeAndMonotoneNonIncreasingAcrossCoVSweep() {

        let violentMags: [Double] = [0.005, 0.012, 0.025, 0.04, 0.06]
        let calmMag = 0.002

        var results: [(cov: Double, reliability: Double)] = []
        for vmag in violentMags {
            let c = alternatingVolCloses(calmMag: calmMag, violentMag: vmag, blockLen: 25, cycles: 3, totalBars: 210)
            guard let vs = VS.volStability(closes: c) else { continue }
            results.append((vs.coeffOfVariation, vs.sizingReliability))
        }

        #expect(results.count >= 3)

        for r in results {

            #expect(r.reliability >= 0.0 - 1e-12)
            #expect(r.reliability <= 1.0 + 1e-12)

            let expected = 1.0 / (1.0 + r.cov)
            #expect(abs(r.reliability - expected) < 1e-9)
        }

        let sorted = results.sorted { $0.cov < $1.cov }
        for i in 1..<sorted.count {

            #expect(sorted[i - 1].reliability >= sorted[i].reliability - 1e-12)
        }
    }

    // MARK: - Test 5: caveat and note are non-empty

    @Test func caveatAndNoteNonEmpty() throws {
        let c = flatVolCloses(magnitude: 0.01, bars: 165)
        let result = try #require(VS.volStability(closes: c))

        #expect(!result.caveat.isEmpty)
        #expect(!result.note.isEmpty)

        let validBands: [VolStability.Band] = [.steady, .choppy, .erratic]
        #expect(validBands.contains(result.band))
    }

    // MARK: - Test 6 (invariant): band thresholds are consistent with CoV

    @Test func bandThresholdsAreConsistentWithCoV() throws {

        let steadyCloses = flatVolCloses(magnitude: 0.01, bars: 200)
        let s = try #require(VS.volStability(closes: steadyCloses))
        #expect(s.coeffOfVariation < 0.15)
        #expect(s.band == .steady)

        let erraticCloses = alternatingVolCloses(calmMag: 0.002, violentMag: 0.05, blockLen: 25, cycles: 3, totalBars: 200)
        let e = try #require(VS.volStability(closes: erraticCloses))
        #expect(e.coeffOfVariation >= 0.35)
        #expect(e.band == .erratic)
    }
}
