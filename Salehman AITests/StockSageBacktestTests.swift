import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Walk-forward backtester

struct StockSageBacktestTests {

    private func history(_ closes: [Double]) -> StockSagePriceHistory {
        StockSagePriceHistory(
            symbol: "T",
            dates: closes.enumerated().map { Date(timeIntervalSince1970: Double($0.offset) * 86_400) },
            opens: closes,
            highs: closes.map { $0 + 1 },
            lows: closes.map { $0 - 1 },
            closes: closes,
            volumes: closes.map { _ in 1000 })
    }

    @Test func cleanUptrendProducesWinningTargetTrades() {

        let up = (0..<600).map { 100.0 + Double($0) * 1.0 }
        let r = StockSageBacktester.run(history(up))
        #expect(r.trades > 0)
        #expect(r.winRate == 1.0)
        #expect(r.avgR > 1.9)
        #expect(r.maxDrawdownR == 0)
    }

    @Test func cleanDowntrendTakesNoLongTrades() {
        let down = (1...600).reversed().map(Double.init)
        let r = StockSageBacktester.run(history(down))
        #expect(r.trades == 0)
        #expect(r == .empty)
    }

    @Test func tooLittleHistoryIsEmpty() {
        let r = StockSageBacktester.run(history((1...50).map(Double.init)))
        #expect(r == .empty)
    }

    @Test func significanceFlagNeedsTwentyTrades() {
        #expect(BacktestResult.empty.isSignificant == false)
    }

    /// Regression for the review fix: a bar that GAPS open below the stop must fill
    /// at the gap-open (worse), not magically at the stop — so the loss is < −1R.
    @Test func adverseGapFillIsWorseThanACleanStop() {

        var closes = (0...201).map { 100.0 + Double($0) }
        let crashLevel = 145.0
        closes += Array(repeating: crashLevel, count: 48)
        var opens = closes
        opens[202] = 150
        var highs = closes.map { $0 + 1 }
        var lows  = closes.map { $0 - 1 }
        highs[202] = 151
        lows[202]  = 144
        let h = StockSagePriceHistory(
            symbol: "GAP",
            dates: closes.enumerated().map { Date(timeIntervalSince1970: Double($0.offset) * 86_400) },
            opens: opens, highs: highs, lows: lows, closes: closes, volumes: closes.map { _ in 1000 })
        let r = StockSageBacktester.run(h)
        #expect(r.trades >= 1)
        #expect(r.avgR < -1.0, "gap-open fill must produce a loss worse than -1R (filled below stop)")
    }
}
