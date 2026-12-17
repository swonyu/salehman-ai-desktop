import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Conviction → win-probability calibration (pure)

struct StockSageConvictionCalibrationTests {
    typealias Cal = StockSageConvictionCalibration

    @Test func fitReturnsNilBelowMinSamples() {
        let few = (0..<10).map { (conviction: Double($0) / 10, won: $0.isMultiple(of: 2)) }
        #expect(Cal.fit(few, minSamples: 30) == nil)
    }

    @Test func wilsonLowerBoundIsConservativeAndBounded() {

        let lb = Cal.wilsonLowerBound(wins: 8, n: 10, z: 1.0)
        #expect(lb < 0.8)
        #expect(lb > 0)
        #expect(Cal.wilsonLowerBound(wins: 0, n: 0) == 0)
        #expect(Cal.wilsonLowerBound(wins: 10, n: 10) < 1.0)

        #expect(Cal.wilsonLowerBound(wins: 80, n: 100) > Cal.wilsonLowerBound(wins: 8, n: 10))
    }

    @Test func poolAdjacentViolatorsProducesMonotoneResult() {
        let out = Cal.poolAdjacentViolators([0.6, 0.3, 0.5], weights: [1, 1, 1])
        #expect(out.count == 3)
        for i in 1..<out.count { #expect(out[i] >= out[i - 1] - 1e-9) }

        #expect(abs(out[0] - 0.45) < 1e-9)
        #expect(abs(out[1] - 0.45) < 1e-9)

        #expect(Cal.poolAdjacentViolators([0.1, 0.2, 0.9], weights: [1, 1, 1]) == [0.1, 0.2, 0.9])
    }

    @Test func higherConvictionCalibratesToHigherWinProb() {

        var outcomes: [(conviction: Double, won: Bool)] = []
        for i in 0..<20 { outcomes.append((conviction: 0.1, won: i < 4)) }
        for i in 0..<20 { outcomes.append((conviction: 0.9, won: i < 16)) }
        let cal = Cal.fit(outcomes, minSamples: 30)
        #expect(cal != nil)
        guard let cal else { return }
        #expect(cal.sampleSize == 40)
        #expect(cal.winProb(0.9) > cal.winProb(0.1))
        #expect(cal.winProb(0.9) < 0.8)

        for i in 1..<cal.bins.count { #expect(cal.bins[i].winProb >= cal.bins[i - 1].winProb - 1e-9) }
    }

    @Test func isotonicFixesAnInvertedSample() {

        var outcomes: [(conviction: Double, won: Bool)] = []
        for i in 0..<15 { outcomes.append((conviction: 0.1, won: i < 12)) }
        for i in 0..<15 { outcomes.append((conviction: 0.9, won: i < 6)) }
        let cal = Cal.fit(outcomes, minSamples: 20)
        #expect(cal != nil)
        guard let cal else { return }
        #expect(cal.winProb(0.9) >= cal.winProb(0.1) - 1e-9)
    }

    @Test func winProbClampsAndLooksUpBand() {
        let outcomes = (0..<40).map { (conviction: Double($0 % 10) / 10, won: ($0 % 10) >= 5) }
        guard let cal = Cal.fit(outcomes, minSamples: 30) else { Issue.record("expected a fit"); return }
        #expect(cal.winProb(-5) == cal.winProb(0))
        #expect(cal.winProb(5) == cal.winProb(1))
    }

    @Test func fitFromBacktestUsesPositiveRAsWin() {

        var trades: [BacktestTrade] = []
        for _ in 0..<20 { trades.append(BacktestTrade(entryIndex: 0, exitIndex: 1, entry: 100, exit: 110,
                                                      r: 2.0, outcome: .target, conviction: 0.9)) }
        for _ in 0..<20 { trades.append(BacktestTrade(entryIndex: 0, exitIndex: 1, entry: 100, exit: 95,
                                                      r: -1.0, outcome: .stop, conviction: 0.1)) }
        let cal = Cal.fit(fromBacktest: trades, minSamples: 30)
        #expect(cal != nil)
        #expect((cal?.winProb(0.9) ?? 0) > (cal?.winProb(0.1) ?? 1))
    }

    @Test func fitFromBacktestWithDatesSortsChronologicallyBeforeFitting() {

        func trade(_ day: Int, conv: Double, r: Double) -> BacktestTrade {
            BacktestTrade(entryIndex: day, exitIndex: day + 1, entry: 100,
                         exit: r > 0 ? 110 : 95, r: r, outcome: r > 0 ? .target : .stop, conviction: conv)
        }
        func date(_ day: Int) -> Date { Date(timeIntervalSince1970: Double(day) * 86_400) }

        var symbolA: [(BacktestTrade, Date)] = []
        var symbolB: [(BacktestTrade, Date)] = []
        for day in 0..<20 {
            let conv = Double(day) / 20
            let won = day >= 10
            symbolA.append((trade(day, conv: conv, r: won ? 2.0 : -1.0), date(day)))
            symbolB.append((trade(day, conv: conv, r: won ? 2.0 : -1.0), date(day)))
        }

        let grouped = symbolA + symbolB
        let groupedTrades = grouped.map(\.0)
        let groupedDates = grouped.map(\.1)

        let preSorted = grouped.sorted { $0.1 < $1.1 }.map(\.0)
        let withDates = Cal.fit(fromBacktest: groupedTrades, dates: groupedDates, minSamples: 30)
        let withPreSortedInput = Cal.fit(fromBacktest: preSorted, minSamples: 30)
        #expect(withDates != nil && withPreSortedInput != nil)
        #expect(withDates?.sampleSize == withPreSortedInput?.sampleSize)
        for c in stride(from: 0.0, through: 1.0, by: 0.1) {
            #expect(abs((withDates?.winProb(c) ?? -1) - (withPreSortedInput?.winProb(c) ?? -2)) < 1e-9)
        }
    }

    @Test func fitFromBacktestMismatchedDatesCountFallsBackToInputOrder() {
        var trades: [BacktestTrade] = []
        for _ in 0..<20 { trades.append(BacktestTrade(entryIndex: 0, exitIndex: 1, entry: 100, exit: 110,
                                                      r: 2.0, outcome: .target, conviction: 0.9)) }
        for _ in 0..<20 { trades.append(BacktestTrade(entryIndex: 0, exitIndex: 1, entry: 100, exit: 95,
                                                      r: -1.0, outcome: .stop, conviction: 0.1)) }

        let mismatched = Cal.fit(fromBacktest: trades, dates: [Date()], minSamples: 30)
        let omitted = Cal.fit(fromBacktest: trades, minSamples: 30)
        #expect(mismatched?.sampleSize == omitted?.sampleSize)
    }

    @Test func fitFromJournalUsesClosedTradesWithConviction() {
        func rec(_ conv: Double?, exit: Double?) -> TradeRecord {
            TradeRecord(symbol: "X", side: .long, entry: 100, stop: 90, target: 130, shares: 1,
                        openedAt: Date(timeIntervalSince1970: 0),
                        exitPrice: exit, closedAt: exit == nil ? nil : Date(timeIntervalSince1970: 86_400),
                        conviction: conv)
        }
        var trades: [TradeRecord] = []
        for i in 0..<20 { trades.append(rec(0.9, exit: i < 16 ? 110 : 95)) }
        for i in 0..<20 { trades.append(rec(0.1, exit: i < 4 ? 110 : 95)) }
        trades.append(rec(0.9, exit: nil))
        trades.append(rec(nil, exit: 110))
        let cal = StockSageConvictionCalibration.fit(fromJournal: trades, minSamples: 30)
        #expect(cal != nil)
        #expect(cal?.sampleSize == 40)
        #expect((cal?.winProb(0.9) ?? 0) > (cal?.winProb(0.1) ?? 1))
    }

    @Test func chronologicalSplitIsTimeOrderedAndEmbargoed() {
        func rec(_ day: Int) -> TradeRecord {
            TradeRecord(symbol: "X", side: .long, entry: 100, stop: 90, target: 130, shares: 1,
                        openedAt: Date(timeIntervalSince1970: Double(day) * 86_400),
                        exitPrice: 110, closedAt: Date(timeIntervalSince1970: Double(day) * 86_400 + 3600),
                        conviction: Double(day) / 10)
        }
        let trades = (0..<10).map(rec)
        let s = StockSageConvictionCalibration.chronologicalSplit(trades, testFraction: 0.3, embargo: 1)
        #expect(s.test.count == 3)
        #expect(s.train.count == 6)

        #expect(s.train.allSatisfy { tr in s.test.allSatisfy { tr.openedAt < $0.openedAt } })
        #expect(!s.train.contains { $0.openedAt == s.test.first!.openedAt })

        #expect(StockSageConvictionCalibration.chronologicalSplit(Array(trades.prefix(2))).test.isEmpty)
    }

    @Test func validateOutOfSampleBeatsBaselineOnSeparableJournal() {
        func rec(_ day: Int, conv: Double, win: Bool) -> TradeRecord {
            TradeRecord(symbol: "X", side: .long, entry: 100, stop: 90, target: 130, shares: 1,
                        openedAt: Date(timeIntervalSince1970: Double(day) * 86_400),
                        exitPrice: win ? 110 : 95,
                        closedAt: Date(timeIntervalSince1970: Double(day) * 86_400 + 3600),
                        conviction: conv)
        }

        let trades = (0..<50).map { i -> TradeRecord in
            let high = i.isMultiple(of: 2)
            return rec(i, conv: high ? 0.9 : 0.1, win: high)
        }
        let chk = StockSageConvictionCalibration.validateOutOfSample(trades, testFraction: 0.3,
                                                                     embargo: 1, minTrainSamples: 20)
        #expect(chk != nil)
        guard let chk else { return }
        #expect(chk.n >= 1)
        #expect(chk.oosBrier >= 0)
        #expect(chk.oosBrier < chk.baselineBrier)
        #expect(chk.addsSkill)

        #expect(StockSageConvictionCalibration.validateOutOfSample(Array(trades.prefix(5))) == nil)
    }

    // MARK: - F35 always-true invariant (assert replaces dead guard, dead width pair removed)

    @Test func selectCalibrationInvariantHoldsAtMinimumSampleCount() {

        var outcomes: [(conviction: Double, won: Bool)] = []
        for i in 0..<44 {
            outcomes.append((conviction: Double(i % 10) / 10.0, won: i.isMultiple(of: 2)))
        }

        let cal = StockSageConvictionCalibration.fit(outcomes, minSamples: 30)
        #expect(cal != nil, "selectCalibration must succeed at n=44 (minimum passing boundary)")
    }

    @Test func expectedValueUsesCalibrationWhenProvided() {

        #expect(abs(StockSageExpectedValue.winProbEstimate(conviction: 0.5) - (0.35 + 0.23 * 0.5)) < 1e-9)

        var outcomes: [(conviction: Double, won: Bool)] = []
        for i in 0..<30 { outcomes.append((conviction: 0.9, won: i < 24)) }
        for i in 0..<10 { outcomes.append((conviction: 0.1, won: i < 1)) }
        guard let cal = StockSageConvictionCalibration.fit(outcomes, minSamples: 30) else {
            Issue.record("expected a fit"); return
        }
        let calibrated = StockSageExpectedValue.winProbEstimate(conviction: 0.9, calibration: cal)
        #expect(calibrated == cal.winProb(0.9))
        #expect(calibrated != 0.35 + 0.23 * 0.9)

        let ev = StockSageExpectedValue.ev(conviction: 0.9, entry: 100, stop: 90, target: 120, calibration: cal)
        #expect(ev?.winProbEstimate == cal.winProb(0.9))
    }
}
