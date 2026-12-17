import Testing
import Foundation
@testable import Salehman_AI

// MARK: - StockSageBacktestParityTests

private let _parityEPS: Double = 1e-6

private func _nearestPriorBenchmarkCloses(symbolDates: [Date],
                                           benchDates: [Date],
                                           benchCloses: [Double]) -> [Double]? {
    guard let symbolLastDate = symbolDates.last else { return nil }
    var bj = -1
    for j in 0..<benchDates.count {
        if benchDates[j] <= symbolLastDate { bj = j } else { break }
    }
    guard bj >= 0 else { return nil }
    return Array(benchCloses[0...bj])
}

private func _optNearlyEqual(_ a: Double?, _ b: Double?) -> Bool {
    switch (a, b) {
    case (.none, .none): return true
    case (.some(let x), .some(let y)): return abs(x - y) < _parityEPS
    default: return false
    }
}

struct StockSageBacktestParityTests {

    // MARK: 1 — PARITY: buildIdeas path == runTrades path at the final bar

    @Test func parityBuildIdeasMatchesRunTradesAtFinalBar() {
        let bars = 130
        let h = SageFix.history(.cleanUptrend, bars: bars)

        let g = SageFix.history(.approaching52wHigh, bars: bars)

        let pathA = StockSageAdvisor.advise(history: h, benchmark: g)

        let n = h.closes.count

        let volB: [Double]? = (h.volumes.count == n) ? h.volumes : nil

        let benchB: [Double]? = _nearestPriorBenchmarkCloses(symbolDates: h.dates,
                                                              benchDates: g.dates,
                                                              benchCloses: g.closes)
        let pathB = StockSageAdvisor.advise(closes: h.closes,
                                             highs: h.highs,
                                             lows: h.lows,
                                             volumes: volB,
                                             benchmarkCloses: benchB)

        #expect(pathA.action == pathB.action,
                "PARITY FAIL: action \(pathA.action.rawValue) != \(pathB.action.rawValue) — buildIdeas/runTrades diverged")
        #expect(abs(pathA.conviction - pathB.conviction) < _parityEPS,
                "PARITY FAIL: conviction \(pathA.conviction) != \(pathB.conviction) — check volumes/benchmark alignment in runTrades")
        #expect(abs(pathA.suggestedWeight - pathB.suggestedWeight) < _parityEPS,
                "PARITY FAIL: suggestedWeight \(pathA.suggestedWeight) != \(pathB.suggestedWeight)")
        #expect(_optNearlyEqual(pathA.stopPrice, pathB.stopPrice) == true,
                "PARITY FAIL: stopPrice \(String(describing: pathA.stopPrice)) != \(String(describing: pathB.stopPrice))")
        #expect(_optNearlyEqual(pathA.targetPrice, pathB.targetPrice) == true,
                "PARITY FAIL: targetPrice \(String(describing: pathA.targetPrice)) != \(String(describing: pathB.targetPrice))")

        let isBuy = pathA.action == .buy || pathA.action == .strongBuy
        #expect(isBuy,
                "Fixture sanity: cleanUptrend(130) must produce a buy-family action (stop/target non-nil guard)")
        #expect(pathA.stopPrice != nil,
                "Fixture sanity: buy-family on cleanUptrend(130) must have a non-nil stopPrice")
        #expect(pathA.targetPrice != nil,
                "Fixture sanity: buy-family on cleanUptrend(130) must have a non-nil targetPrice")

        #expect(benchB?.count == g.closes.count,
                "Alignment sanity: equal last dates ⇒ nearestPrior returns full g.closes (bj = n-1)")
        #expect(benchB != nil, "Alignment sanity: benchmark prefix must be non-nil")
        _ = n
    }

    // MARK: 2 — NEGATIVE CONTROL A: volume input is INERT (term removed 2026-06-27)

    @Test func negativeControl_volumeInputIsInert() {
        let bars = 130

        let h = SageFix.history(.cleanUptrend, bars: bars)
        let c  = h.closes
        let hi = h.highs
        let lo = h.lows

        var thinVolumes = Array(repeating: 1_000_000.0, count: bars)
        thinVolumes[bars - 1] = 1.0
        thinVolumes[bars - 2] = 1.0
        thinVolumes[bars - 3] = 1.0

        let withThinVol = StockSageAdvisor.advise(closes: c, highs: hi, lows: lo,
                                                  volumes: thinVolumes, benchmarkCloses: nil)
        let withFullVol = StockSageAdvisor.advise(closes: c, highs: hi, lows: lo,
                                                  volumes: h.volumes, benchmarkCloses: nil)

        #expect(abs(withThinVol.conviction - withFullVol.conviction) < _parityEPS,
                "VOLUME INERT: thin-recent vs full volumes must produce identical conviction — volume term was removed (parsimony cut 2026-06-27); if this fails, the term was re-added")
    }

    // MARK: 3 — NEGATIVE CONTROL B: RS/benchmark term gated by flag (default-off)

    @Test func negativeControl_benchmarkTermIsLive() {
        let bars = 130
        let h = SageFix.history(.cleanUptrend, bars: bars)
        let g = SageFix.history(.approaching52wHigh, bars: bars)

        let offWithBench = StockSageAdvisor.advise(closes: h.closes, highs: h.highs, lows: h.lows,
                                                   volumes: h.volumes, benchmarkCloses: g.closes)
        let offNoBench   = StockSageAdvisor.advise(closes: h.closes, highs: h.highs, lows: h.lows,
                                                   volumes: h.volumes, benchmarkCloses: nil)
        #expect(abs(offWithBench.conviction - offNoBench.conviction) < _parityEPS,
                "RS INERT WHEN OFF: with-benchmark vs no-benchmark must match while relativeStrengthEnabled=false (parsimony cut 2026-06-27); if this differs, the RS block leaked past its flag")

        StockSageAdvisor.relativeStrengthEnabled = true
        defer { StockSageAdvisor.relativeStrengthEnabled = false }
        let onWithBench = StockSageAdvisor.advise(closes: h.closes, highs: h.highs, lows: h.lows,
                                                  volumes: h.volumes, benchmarkCloses: g.closes)
        let onNoBench   = StockSageAdvisor.advise(closes: h.closes, highs: h.highs, lows: h.lows,
                                                  volumes: h.volumes, benchmarkCloses: nil)
        #expect(abs(onWithBench.conviction - onNoBench.conviction) > 1e-9,
                "RS FUNCTIONAL WHEN ON: with relativeStrengthEnabled=true, with-benchmark vs no-benchmark must differ at 130 bars — the preserved RS term must still fire when re-enabled")

        let rsCheck = StockSageIndicators.relativeStrength(symbolCloses: h.closes,
                                                           benchmarkCloses: g.closes)
        #expect(rsCheck != nil,
                "RS sanity: 130-bar fixture must produce a non-nil RS (closes.count 130 > period 126)")
    }
}
