import Testing
import Foundation
@testable import Salehman_AI

// MARK: - F40 — FastLane 1.5x threshold direct fixtures (de-circularization)

struct StockSageFastLaneThresholdTests {

    typealias EV = StockSageExpectedValue

    // MARK: - Helpers

    private func idea(_ symbol: String, conviction: Double,
                      stop: Double, target: Double) -> StockSageIdea {
        StockSageIdea(
            symbol: symbol, market: "M", price: 100,
            advice: TradeAdvice(
                action: .buy, conviction: conviction, regime: .bullTrend,
                rationale: [], stopPrice: stop, targetPrice: target,
                suggestedWeight: 0.05, caveat: "x"),
            spark: [])
    }

    // MARK: - Fixture A: just ABOVE 1.5× → dominant=true

    @Test func cryptoRotationDominantTrueWhenAboveThreshold() {

        let btc = idea("BTC-USD", conviction: 0.7, stop: 95, target: 108.7)

        let aapl = idea("AAPL", conviction: 0.7, stop: 90, target: 130)

        let cryptoVel = EV.velocity(for: btc)
        let equityVel = EV.velocity(for: aapl)

        guard let cv = cryptoVel, let ev = equityVel else {
            Issue.record("velocity() returned nil — check EV > 0 and class defaults")
            return
        }

        #expect(abs(cv - (0.40014 / 3.0)) < 0.001,
                "BTC velocity must ≈ 0.40014/3 = 0.13338; got \(cv)")
        #expect(abs(ev - (1.044 / 12.0)) < 0.001,
                "AAPL velocity must ≈ 1.044/12 = 0.087; got \(ev)")

        #expect(cv > ev * 1.5, "cryptoVel \(cv) must exceed 1.5 × equityVel \(ev) [ratio ≈ 1.533]")
        #expect(EV.cryptoRotationDominant(crypto: [btc], equity: [aapl]),
                "cryptoRotationDominant must be true when ratio ≈ 1.533 > 1.5")
    }

    // MARK: - Fixture B: just BELOW 1.5× → dominant=false

    @Test func cryptoRotationDominantFalseWhenBelowThreshold() {

        let btc = idea("BTC-USD", conviction: 0.7, stop: 95, target: 108.5)

        let aapl = idea("AAPL", conviction: 0.7, stop: 90, target: 130)

        let cryptoVel = EV.velocity(for: btc)
        let equityVel = EV.velocity(for: aapl)

        guard let cv = cryptoVel, let ev = equityVel else {
            Issue.record("velocity() returned nil — check EV > 0 and class defaults")
            return
        }

        #expect(abs(cv - (0.37970 / 3.0)) < 0.001,
                "BTC velocity must ≈ 0.37970/3 = 0.12657; got \(cv)")
        #expect(abs(ev - (1.044 / 12.0)) < 0.001,
                "AAPL velocity must ≈ 1.044/12 = 0.087; got \(ev)")

        #expect(cv <= ev * 1.5, "cryptoVel \(cv) must NOT exceed 1.5 × equityVel \(ev) [ratio ≈ 1.455]")
        #expect(!EV.cryptoRotationDominant(crypto: [btc], equity: [aapl]),
                "cryptoRotationDominant must be false when ratio ≈ 1.455 < 1.5")
    }

    // MARK: - Threshold boundary: negative crypto EV → velocity nil → dominant false

    /// When crypto EV is negative, velocity() returns nil; cryptoSum = 0 → dominant = false.
    /// The strict > condition means even a non-negative cryptoSum that equals equitySum*1.5
    /// is false, but the most reliable boundary test is the nil-velocity (EV < 0) path.
    @Test func cryptoRotationDominantFalseWhenCryptoEVNegative() {

        let btcNegEV = idea("BTC-USD", conviction: 0.7, stop: 97, target: 100.3)
        let aapl = idea("AAPL", conviction: 0.7, stop: 90, target: 130)
        #expect(!EV.cryptoRotationDominant(crypto: [btcNegEV], equity: [aapl]),
                "Must be false when crypto EV is negative (velocity nil → sum 0)")
    }

    // MARK: - Flag flips between above-threshold and below-threshold fixtures

    /// Directly assert the flag is true for the TRUE fixture and false for the FALSE fixture —
    /// confirms the 1.5× threshold is what drives the flip, not a sign error.
    @Test func flagFlipsCorrectlyBetweenAboveAndBelowThreshold() {
        let btcAbove = idea("BTC-USD", conviction: 0.7, stop: 95, target: 108.7)
        let aaplAbove = idea("AAPL", conviction: 0.7, stop: 90, target: 130)

        let btcBelow = idea("BTC-USD", conviction: 0.7, stop: 95, target: 108.5)
        let aaplBelow = idea("AAPL", conviction: 0.7, stop: 90, target: 130)

        let aboveSplit = EV.fastLaneByClass([btcAbove, aaplAbove])
        let belowSplit = EV.fastLaneByClass([btcBelow, aaplBelow])

        #expect(EV.cryptoRotationDominant(crypto: aboveSplit.crypto, equity: aboveSplit.equity),
                "Above-threshold fixture (ratio≈1.533) must produce dominant=true")
        #expect(!EV.cryptoRotationDominant(crypto: belowSplit.crypto, equity: belowSplit.equity),
                "Below-threshold fixture (ratio≈1.455) must produce dominant=false")
    }
}
