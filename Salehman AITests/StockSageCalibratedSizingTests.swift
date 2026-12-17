import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Calibrated half-Kelly sizing via StockSageAdvisor.suggestedWeight(…)

/// Tests that the calibrated win-prob path in `suggestedWeight` diverges correctly from
/// the conservative linear prior path, that nil-calibration is byte-identical to the prior
/// inline math, and that all sizing clamps hold under both paths.
struct StockSageCalibratedSizingTests {
    typealias Cal = StockSageConvictionCalibration

    private static func highWinCalibration() throws -> Cal {
        let saved = Cal.candidateSelectorEnabled; defer { Cal.candidateSelectorEnabled = saved }
        Cal.candidateSelectorEnabled = false

        let outcomes: [(conviction: Double, won: Bool)] =
            (0..<30).map { i in (conviction: 0.2, won: i < 15) }
          + (0..<30).map { _ in (conviction: 0.8, won: true) }

        return try #require(
            Cal.fit(outcomes, binCount: 5, minSamples: 30, minPerBin: 5, z: 1.0),
            "highWinCalibration: Cal.fit returned nil — adjust synthetic data or minSamples"
        )
    }

    private static let testAction: TradeAdvice.Action = .buy
    private static let testConviction: Double = 0.6
    private static let testPrice: Double = 100.0
    private static let testStop: Double = 92.0
    private static let testTarget: Double = 116.0
    private static let testVol: Double = 0.20

    // MARK: - Win-prob divergence (intermediate quantity, not cap-dominated weight)

    @Test func testCalibratedWinProbExceedsPrior() throws {
        let cal = try Self.highWinCalibration()
        let pPrior = StockSageExpectedValue.winProbEstimate(conviction: Self.testConviction, calibration: nil)
        let pCal   = StockSageExpectedValue.winProbEstimate(conviction: Self.testConviction, calibration: cal)

        #expect(pCal > pPrior, "Calibrated win-prob should exceed prior for high-win upper band")
        #expect(pPrior > 0 && pPrior.isFinite, "Prior win-prob must be positive and finite")
        #expect(pCal > 0 && pCal <= 1.0, "Calibrated win-prob must be in (0, 1]")
    }

    @Test func testNilCalibrationLeavesWeightUnchanged() {

        let expected = 0.125

        let wNil = StockSageAdvisor.suggestedWeight(
            action: Self.testAction, conviction: Self.testConviction,
            price: Self.testPrice, stop: Self.testStop, target: Self.testTarget,
            realizedVol: Self.testVol, calibration: nil)

        #expect(abs(wNil - expected) < 1e-9, "nil-calibration weight must match hand-computed prior value (regression guard)")
    }

    @Test func testWeightClampsHoldUnderCalibration() throws {
        let cal = try Self.highWinCalibration()

        let fatTarget = 1000.0
        let wCal = StockSageAdvisor.suggestedWeight(
            action: .buy, conviction: 0.9,
            price: 100.0, stop: 92.0, target: fatTarget,
            realizedVol: 0.20, calibration: cal)

        #expect(wCal <= StockSageAdvisor.maxWeight + 1e-12, "weight must not exceed maxWeight (0.20)")

        let stopDistPct = abs(100.0 - 92.0) / 100.0

        #expect(wCal * stopDistPct <= StockSageAdvisor.riskPerTrade + 1e-12, "implied risk must not exceed riskPerTrade (1%)")

        let wZero = StockSageAdvisor.suggestedWeight(
            action: .buy, conviction: 0.0,
            price: 100.0, stop: 99.0, target: 100.5,
            realizedVol: nil, calibration: cal)
        #expect(wZero == 0, "low conviction + thin reward:risk → zero weight")
    }

    // MARK: - Neutral actions (hold / avoid) must return zero; sell-family actions must be nonzero

    @Test func testNeutralActionsReturnZeroWeight() throws {
        let cal = try Self.highWinCalibration()

        for action: TradeAdvice.Action in [.hold, .avoid] {
            let w = StockSageAdvisor.suggestedWeight(
                action: action, conviction: 1.0,
                price: 100.0, stop: 90.0, target: 120.0,
                realizedVol: 0.20, calibration: cal)
            #expect(w == 0, "\(action.rawValue) (calibrated) must return zero weight")

            let wNil = StockSageAdvisor.suggestedWeight(
                action: action, conviction: 1.0,
                price: 100.0, stop: 90.0, target: 120.0,
                realizedVol: 0.20, calibration: nil)
            #expect(wNil == 0, "\(action.rawValue) (nil-cal) must also return zero weight")
        }

        for action: TradeAdvice.Action in [.sell, .reduce] {
            let wSell = StockSageAdvisor.suggestedWeight(
                action: action, conviction: 0.8,
                price: 100.0, stop: 110.0, target: 80.0,
                realizedVol: 0.20, calibration: cal)
            #expect(wSell > 0, "\(action.rawValue) with valid short setup should return positive weight under calibration")
            #expect(wSell <= StockSageAdvisor.maxWeight + 1e-12,
                    "\(action.rawValue) calibrated weight must not exceed maxWeight")
        }
    }

    @Test func testVolTargetShrinksCalibratedWeight() throws {
        let cal = try Self.highWinCalibration()
        let wLowVol = StockSageAdvisor.suggestedWeight(
            action: Self.testAction, conviction: Self.testConviction,
            price: Self.testPrice, stop: Self.testStop, target: Self.testTarget,
            realizedVol: 0.20, calibration: cal)
        let wHighVol = StockSageAdvisor.suggestedWeight(
            action: Self.testAction, conviction: Self.testConviction,
            price: Self.testPrice, stop: Self.testStop, target: Self.testTarget,
            realizedVol: 0.70, calibration: cal)

        #expect(wHighVol < wLowVol, "70%-vol weight must be strictly smaller than 20%-vol weight (vol-targeting applies on calibrated path)")
    }
}
