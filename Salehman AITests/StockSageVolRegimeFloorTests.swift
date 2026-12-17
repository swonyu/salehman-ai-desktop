import Testing
import Foundation
@testable import Salehman_AI

// MARK: - F17 — vol-regime 0.25 hard-floor tests

struct StockSageVolRegimeFloorTests {

    typealias VR = StockSageVolRegime

    // MARK: - sizingMultiplier direct floor tests (no close series needed)

    @Test func sizingMultiplierFloorAt0_25WhenAbsoluteBrakeBelow() {
        let medianVol = 0.20
        let currentVol = 1.00
        let pct = 1.0

        let m = VR.sizingMultiplier(percentile: pct, currentVol: currentVol, medianVol: medianVol)

        #expect(m == 0.25,
                "Floor must be exactly 0.25 when raw min(absoluteBrake, percentileBrake) = 0.20")
    }

    @Test func sizingMultiplierFloorAt0_25WithExtremeCurrentVol() {
        let medianVol = 0.20
        let currentVol = 4.00
        let pct = 1.0

        let m = VR.sizingMultiplier(percentile: pct, currentVol: currentVol, medianVol: medianVol)

        #expect(m == 0.25,
                "Floor must be 0.25 even when absoluteBrake is only 0.05")
    }

    @Test func sizingMultiplierAlwaysAtOrAbove0_25AcrossAllRatios() {
        let medianVol = 0.20

        for ratio in [0.5, 1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0] {
            let m = VR.sizingMultiplier(percentile: 1.0, currentVol: medianVol * ratio, medianVol: medianVol)
            #expect(m >= 0.25,
                    "sizingMultiplier must be ≥ 0.25 for all currentVol ratios (ratio=\(ratio), got \(m))")
        }
    }

    /// The floor is tight: with a ratio just ABOVE the critical 4× point the floor fires;
    /// just BELOW (currentVol = medianVol exactly) the multiplier is 1.0 (no brake at median).
    @Test func sizingMultiplierTransitionAroundFloor() {

        let atMedian = VR.sizingMultiplier(percentile: 0.5, currentVol: 0.20, medianVol: 0.20)
        #expect(abs(atMedian - 1.0) < 1e-9,
                "At median, no brake should apply — multiplier should be 1.0")

        let extreme = VR.sizingMultiplier(percentile: 1.0, currentVol: 1.00, medianVol: 0.20)
        #expect(extreme == 0.25, "Floor must be 0.25 at extreme vol ratio")

        #expect(extreme < atMedian,
                "Floor value must be strictly below no-brake value")
    }

    // MARK: - regime() end-to-end floor test (using a constructed close series)

    @Test func regimeReturnsExactly0_25FloorForExtremeCurrentVol() {

        let lowVol = 0.005
        let highVol = 0.030
        var closes = [100.0]
        for i in 0..<272 {
            closes.append(closes.last! * (1 + sin(Double(i)) * lowVol))
        }
        for i in 0..<21 {
            let sign: Double = i % 2 == 0 ? 1 : -1
            closes.append(closes.last! * (1 + sign * highVol))
        }

        assert(closes.count >= 273, "Series too short for VolRegime")

        let result = VR.regime(closes: closes)

        guard let vr = result else {
            Issue.record("regime() returned nil for a \(closes.count)-bar series (expected ≥273 bars)")
            return
        }

        #expect(vr.sizingMultiplier == 0.25,
                "sizingMultiplier must be exactly 0.25 when absoluteBrake falls below the floor; got \(vr.sizingMultiplier)")

        #expect(vr.sizingMultiplier >= 0.25,
                "regime().sizingMultiplier must always be ≥ 0.25")
    }

}
