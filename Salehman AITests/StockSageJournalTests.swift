import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Trade journal P&L / R math (pure)

struct StockSageJournalTests {

    private func t(_ side: TradeRecord.Side, entry: Double, stop: Double, shares: Double,
                   exit: Double? = nil) -> TradeRecord {
        tSym("X", side, entry: entry, stop: stop, shares: shares, exit: exit)
    }

    private func tSym(_ symbol: String, _ side: TradeRecord.Side, entry: Double, stop: Double,
                      shares: Double, exit: Double? = nil) -> TradeRecord {
        TradeRecord(symbol: symbol, side: side, entry: entry, stop: stop, target: nil,
                    shares: shares, openedAt: Date(timeIntervalSince1970: 0),
                    exitPrice: exit, closedAt: exit == nil ? nil : Date(timeIntervalSince1970: 100))
    }

    @Test func openActionsGivesSideAwareLiveVerdicts() {
        func open(_ side: TradeRecord.Side, _ stop: Double, _ target: Double?) -> TradeRecord {
            TradeRecord(symbol: "X", side: side, entry: 100, stop: stop, target: target, shares: 10,
                        openedAt: Date(timeIntervalSince1970: 0))
        }
        func at(_ p: Double) -> (String) -> Double? { { _ in p } }
        let long = open(.long, 90, 130)
        #expect(StockSageJournal.openActions([long], mark: at(89)).first?.kind == .stopHit)
        #expect(StockSageJournal.openActions([long], mark: at(130)).first?.kind == .targetHit)
        #expect(StockSageJournal.openActions([long], mark: at(92.5)).first?.kind == .nearStop)
        #expect(StockSageJournal.openActions([long], mark: at(120)).first?.kind == .inProfit)

        let short = open(.short, 110, 80)
        #expect(StockSageJournal.openActions([short], mark: at(111)).first?.kind == .stopHit)
        #expect(StockSageJournal.openActions([short], mark: at(79)).first?.kind == .targetHit)

        #expect(StockSageJournal.openActions([short], mark: at(90)).first?.kind == .inProfit)
        #expect(StockSageJournal.openActions([short], mark: at(107.5)).first?.kind == .nearStop)

        #expect(StockSageJournal.openActions([long], mark: { _ in nil }).isEmpty)

        let y = TradeRecord(symbol: "Y", side: .long, entry: 100, stop: 90, target: 130, shares: 10,
                            openedAt: Date(timeIntervalSince1970: 0))
        let two = StockSageJournal.openActions([long, y], mark: { $0 == "X" ? 120 : 89 })
        #expect(two.first?.symbol == "Y" && two.first?.kind == .stopHit)
    }

    @Test func perBucketReliabilityGatesSmallSamples() {

        #expect(!StockSageJournal.bucketReliability(closedWithR: 4).isReliable)
        #expect(StockSageJournal.bucketReliability(closedWithR: 5).isReliable)
        let thin = StockSageJournal.bucketReliability(closedWithR: 4)
        #expect(thin.tooFewLabel.contains("n=4") && thin.tooFewLabel.contains("need 5"))

        let thinSector = SectorPnL(sector: "Tech", trades: 2, wins: 2, totalR: 4, winRate: 1, closedWithR: 2)
        let fullSide = SidePnL(side: .long, trades: 8, wins: 5, totalR: 3, avgR: 0.4, winRate: 0.625, closedWithR: 6)
        let thinRSide = SidePnL(side: .long, trades: 8, wins: 5, totalR: 1, avgR: 0.5, winRate: 0.625, closedWithR: 2)
        #expect(!StockSageJournal.reliability(thinSector).isReliable)
        #expect(StockSageJournal.reliability(fullSide).isReliable)
        #expect(!StockSageJournal.reliability(thinRSide).isReliable)

        #expect(StockSageJournal.attributionCaveat.lowercased().contains("not predictive"))
    }

    @Test func longProfitAndRMultiple() {
        let trade = t(.long, entry: 100, stop: 90, shares: 10)
        #expect(trade.profit(at: 120) == 200)
        #expect(trade.rMultiple(at: 120) == 2.0)
        #expect(trade.rMultiple(at: 90) == -1.0)
    }

    @Test func shortProfitAndRMultiple() {
        let trade = t(.short, entry: 100, stop: 110, shares: 5)
        #expect(trade.profit(at: 80) == 100)
        #expect(trade.rMultiple(at: 80) == 2.0)
        #expect(trade.rMultiple(at: 110) == -1.0)
    }

    @Test func zeroRiskRIsUndefinedNotInfinite() {
        #expect(t(.long, entry: 100, stop: 100, shares: 1).rMultiple(at: 120) == nil)
    }

    @Test func realizedUsesExitPrice() {
        let win = t(.long, entry: 50, stop: 45, shares: 4, exit: 60)
        #expect(win.realizedProfit == 40)
        #expect(win.realizedR == 2.0)
        #expect(win.isOpen == false)
        #expect(t(.long, entry: 50, stop: 45, shares: 4).realizedProfit == nil)
    }

    @Test func edgeDecomposesWinsAndLosses() {
        let trades = [
            t(.long, entry: 100, stop: 90, shares: 1, exit: 120),
            t(.long, entry: 100, stop: 90, shares: 1, exit: 110),
            t(.long, entry: 100, stop: 90, shares: 1, exit: 90),
            t(.long, entry: 100, stop: 90, shares: 1),
        ]
        let e = StockSageJournal.edge(trades)
        #expect(e.closedWithR == 3)
        #expect(abs(e.avgWinR - 1.5) < 1e-9)
        #expect(abs(e.avgLossR - 1.0) < 1e-9)
        #expect(abs(e.payoffRatio - 1.5) < 1e-9)
        #expect(abs(e.expectancyR - (2.0 + 1.0 - 1.0) / 3) < 1e-9)

        #expect(abs(e.expectancyR - StockSageJournal.stats(trades).avgR) < 1e-9)
    }

    private func closedAt(_ symbol: String, exit: Double, at time: Double) -> TradeRecord {
        TradeRecord(symbol: symbol, side: .long, entry: 100, stop: 90, target: nil, shares: 1,
                    openedAt: Date(timeIntervalSince1970: time - 50),
                    exitPrice: exit, closedAt: Date(timeIntervalSince1970: time))
    }

    private func closedR(_ r: Double) -> TradeRecord {
        tSym("X", .long, entry: 100, stop: 90, shares: 1, exit: 100 + r * 10)
    }

    private func held(_ exit: Double, days: Double) -> TradeRecord {
        TradeRecord(symbol: "X", side: .long, entry: 100, stop: 90, target: nil, shares: 1,
                    openedAt: Date(timeIntervalSince1970: 0),
                    exitPrice: exit, closedAt: Date(timeIntervalSince1970: days * 86_400))
    }

    @Test func holdingPeriodFlagsRidingLosers() {

        let h = StockSageJournal.holdingPeriod([held(120, days: 10), held(120, days: 14), held(90, days: 31)])!
        #expect(abs(h.avgWinDays - 12) < 1e-9)
        #expect(abs(h.avgLossDays - 31) < 1e-9)
        #expect(h.winCount == 2 && h.lossCount == 1)
        #expect(h.ridingLosers)
        #expect(h.note.contains("ride non-winners"))
    }

    @Test func holdingPeriodGoodDisciplineAndEmpty() {

        let h = StockSageJournal.holdingPeriod([held(120, days: 20), held(90, days: 3)])!
        #expect(!h.ridingLosers)
        #expect(h.note.contains("cut non-winners fast"))
        #expect(StockSageJournal.holdingPeriod([]) == nil)
    }

    @Test func holdingPeriodCountsBreakevenAsNonWinner() {

        let h = StockSageJournal.holdingPeriod([held(120, days: 5), held(100, days: 40)])!
        #expect(h.winCount == 1)
        #expect(h.lossCount == 1)
        #expect(abs(h.avgLossDays - 40) < 1e-9)
        #expect(h.note.contains("non-winners"))
    }

    @Test func expectancyConfidenceBand() {

        let c = StockSageJournal.expectancyConfidence([closedR(3), closedR(1)])!
        #expect(abs(c.expectancyR - 2.0) < 1e-9)
        #expect(abs(c.stdErrR - 1.0) < 1e-9)
        #expect(c.n == 2)
        #expect(c.isSignificant)
    }

    private func seq(_ rs: [Double]) -> [TradeRecord] {
        rs.enumerated().map { i, r in
            TradeRecord(symbol: "X", side: .long, entry: 100, stop: 90, target: nil, shares: 1,
                        openedAt: Date(timeIntervalSince1970: Double(i) * 100),
                        exitPrice: 100 + r * 10, closedAt: Date(timeIntervalSince1970: Double(i) * 100 + 50))
        }
    }

    @Test func projectGrowthCompoundsExpectancyForward() {

        #expect(abs(StockSageJournal.projectGrowth(expectancyR: 1.0, trades: 2, fraction: 0.10)!.multiple - 1.21) < 1e-9)
        #expect(abs(StockSageJournal.projectGrowth(expectancyR: 1.0, trades: 3, fraction: 0.10)!.multiple - 1.331) < 1e-9)

        #expect(abs(StockSageJournal.projectGrowth(expectancyR: -1.0, trades: 2, fraction: 0.10)!.multiple - 0.81) < 1e-9)

        #expect(StockSageJournal.projectGrowth(expectancyR: 1, trades: 0) == nil)
        #expect(StockSageJournal.projectGrowth(expectancyR: -200, trades: 2, fraction: 0.01) == nil)
    }

    @Test func projectGrowthNearWipeoutStaysFiniteAndGuardsZeroStep() {

        #expect(abs(StockSageJournal.projectGrowth(expectancyR: -99, trades: 2, fraction: 0.01)!.multiple - 0.0001) < 1e-12)

        #expect(StockSageJournal.projectGrowth(expectancyR: -100, trades: 2, fraction: 0.01) == nil)
    }

    @Test func compoundingCurveSingleTrade() {
        let c = StockSageJournal.compoundingCurve(seq([2]), fraction: 0.01)!
        #expect(c.multiples.count == 1)
        #expect(abs(c.finalMultiple - 1.02) < 1e-9)
    }

    @Test func compoundingCurveCompoundsLoggedR() {

        let c = StockSageJournal.compoundingCurve(seq([2, -1, 1]), fraction: 0.01)!
        #expect(c.multiples.count == 3)
        #expect(abs(c.multiples[0] - 1.02) < 1e-9)
        #expect(abs(c.multiples[1] - 1.0098) < 1e-9)
        #expect(abs(c.finalMultiple - 1.019898) < 1e-9)
        #expect(StockSageJournal.compoundingCurve([]) == nil)
    }

    @Test func yearlyPnLRollsUpDollarsAndR() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        func tr(_ entry: Double, _ exit: Double, _ shares: Double, year: Int) -> TradeRecord {
            let d = cal.date(from: DateComponents(year: year, month: 6, day: 15))!
            return TradeRecord(symbol: "X", side: .long, entry: entry, stop: 90, target: nil, shares: shares,
                               openedAt: d.addingTimeInterval(-86_400), exitPrice: exit, closedAt: d)
        }

        let y = StockSageJournal.yearlyPnL([tr(100, 110, 10, year: 2025),
                                            tr(100, 95, 10, year: 2025),
                                            tr(100, 120, 5, year: 2026)])
        #expect(y.map(\.year) == ["2026", "2025"])
        let y25 = y.first { $0.year == "2025" }!
        #expect(y25.trades == 2 && y25.wins == 1)
        #expect(abs(y25.realizedDollars - 50) < 1e-9)
        #expect(abs(y25.totalR - 0.5) < 1e-9)
        #expect(abs(y25.winRate - 0.5) < 1e-9)
        let y26 = y.first { $0.year == "2026" }!
        #expect(abs(y26.realizedDollars - 100) < 1e-9)
        #expect(abs(y26.totalR - 2) < 1e-9)
        #expect(y26.winRate == 1.0)
        #expect(StockSageJournal.yearlyPnL([]).isEmpty)

        #expect(y25.profitSymbol == "X")
        #expect(y26.profitSymbol == "X")
    }

    @Test func yearlyPnLProfitSymbolIsNilWhenAYearMixesCurrencies() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        func tr(_ symbol: String, _ entry: Double, _ exit: Double, year: Int) -> TradeRecord {
            let d = cal.date(from: DateComponents(year: year, month: 6, day: 15))!
            return TradeRecord(symbol: symbol, side: .long, entry: entry, stop: 90, target: nil, shares: 1,
                               openedAt: d.addingTimeInterval(-86_400), exitPrice: exit, closedAt: d)
        }
        let y = StockSageJournal.yearlyPnL([
            tr("AAPL", 100, 150, year: 2025),
            tr("2222.SR", 100, 130, year: 2025),
            tr("2222.SR", 100, 120, year: 2026),
        ])
        let y25 = y.first { $0.year == "2025" }!
        #expect(y25.profitSymbol == nil)
        #expect(abs(y25.realizedDollars - 80) < 1e-9)
        let y26 = y.first { $0.year == "2026" }!
        #expect(y26.profitSymbol == "2222.SR")
    }

    private func closedInMonth(_ y: Int, _ m: Int, exit: Double) -> TradeRecord {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let d = cal.date(from: DateComponents(year: y, month: m, day: 15))!
        return TradeRecord(symbol: "X", side: .long, entry: 100, stop: 90, target: nil, shares: 1,
                           openedAt: d.addingTimeInterval(-86_400), exitPrice: exit, closedAt: d)
    }

    @Test func systemHealthDecisionTable() {
        typealias H = StockSageJournal

        #expect(H.classifyHealth(profitFactor: 0.8, expectancyR: -0.2, significant: true, n: 50, maxDrawdownR: 3).verdict == .negative)
        #expect(H.classifyHealth(profitFactor: 1.2, expectancyR: -0.1, significant: true, n: 50, maxDrawdownR: 3).verdict == .negative)

        #expect(H.classifyHealth(profitFactor: 2, expectancyR: 0.5, significant: false, n: 50, maxDrawdownR: 2).verdict == .unproven)
        #expect(H.classifyHealth(profitFactor: 2, expectancyR: 0.5, significant: true, n: 10, maxDrawdownR: 2).verdict == .unproven)

        #expect(H.classifyHealth(profitFactor: 1.8, expectancyR: 0.4, significant: true, n: 50, maxDrawdownR: 3).verdict == .strong)
        #expect(H.classifyHealth(profitFactor: nil, expectancyR: 1.0, significant: true, n: 30, maxDrawdownR: 0).verdict == .strong)

        #expect(H.classifyHealth(profitFactor: 1.2, expectancyR: 0.2, significant: true, n: 50, maxDrawdownR: 3).verdict == .developing)
        #expect(H.classifyHealth(profitFactor: 2.0, expectancyR: 0.5, significant: true, n: 50, maxDrawdownR: 12).verdict == .developing)
    }

    @Test func systemHealthWiringAndEmpty() {

        let strong = StockSageJournal.systemHealth(Array(repeating: closedR(1), count: 20))!
        #expect(strong.verdict == .strong)
        #expect(StockSageJournal.systemHealth([]) == nil)
    }

    @Test func bySideSplitsLongAndShort() {
        let trades = [
            tSym("A", .long, entry: 100, stop: 90, shares: 1, exit: 120),
            tSym("B", .long, entry: 100, stop: 90, shares: 1, exit: 90),
            tSym("C", .short, entry: 100, stop: 110, shares: 1, exit: 70),
        ]
        let s = StockSageJournal.bySide(trades)
        #expect(s.count == 2)
        let long = s.first { $0.side == .long }!
        #expect(long.trades == 2 && long.wins == 1)
        #expect(abs(long.totalR - 1.0) < 1e-9 && abs(long.avgR - 0.5) < 1e-9 && abs(long.winRate - 0.5) < 1e-9)
        let short = s.first { $0.side == .short }!
        #expect(short.trades == 1 && short.wins == 1)
        #expect(abs(short.totalR - 3.0) < 1e-9 && short.winRate == 1.0)
        #expect(StockSageJournal.bySide([]).isEmpty)
    }

    @Test func monthlyPnLGroupsByCloseMonthNewestFirst() {

        let trades = [closedInMonth(2026, 6, exit: 120), closedInMonth(2026, 6, exit: 90),
                      closedInMonth(2026, 5, exit: 130)]
        let m = StockSageJournal.monthlyPnL(trades)
        #expect(m.count == 2)
        #expect(m[0].month == "2026-06" && m[0].trades == 2 && abs(m[0].totalR - 1.0) < 1e-9)
        #expect(m[1].month == "2026-05" && m[1].trades == 1 && abs(m[1].totalR - 3.0) < 1e-9)
        #expect(StockSageJournal.monthlyPnL([]).isEmpty)
    }

    @Test func kellyInputsFromJournalNeedSampleAndBothSides() {

        let trades = Array(repeating: closedR(2), count: 6) + Array(repeating: closedR(-1), count: 4)
        let k = StockSageJournal.kellyInputs(trades)!
        #expect(abs(k.winRate - 0.6) < 1e-9)
        #expect(abs(k.payoffRatio - 2.0) < 1e-9)
        #expect(k.n == 10)

        #expect(StockSageJournal.kellyInputs(Array(repeating: closedR(2), count: 5) + Array(repeating: closedR(-1), count: 3)) == nil)

        #expect(StockSageJournal.kellyInputs(Array(repeating: closedR(2), count: 12)) == nil)
    }

    @Test func expectancyTrendDirection() {

        let up = StockSageJournal.expectancyTrend(seq([0, 0, 0, 1, 1, 1]))!
        #expect(up.direction == .improving)
        #expect(abs(up.earlyR) < 1e-9 && abs(up.recentR - 1) < 1e-9 && abs(up.delta - 1) < 1e-9)
        #expect(StockSageJournal.expectancyTrend(seq([2, 2, 2, 0, 0, 0]))!.direction == .fading)
        #expect(StockSageJournal.expectancyTrend(seq([1, 1, 1, 1, 1, 1]))!.direction == .flat)
        #expect(StockSageJournal.expectancyTrend(seq([1, 1, 1, 1, 1])) == nil)
    }

    @Test func equityRiskRunAndDrawdown() {

        let r = StockSageJournal.equityRisk(seq([3, -1, -1, -1, 1]))!
        #expect(r.maxConsecutiveLosses == 3)
        #expect(abs(r.maxDrawdownR - 3.0) < 1e-9)
        #expect(StockSageJournal.equityRisk([]) == nil)
    }

    @Test func rDistributionPartitionsEachTradeOnce() {

        let trades = [-2.0, -1, -0.5, 0, 0.5, 1, 1.5, 2, 3].map { closedR($0) }
        let d = StockSageJournal.rDistribution(trades)!
        #expect(d.total == 9)
        #expect(d.bins.map(\.count) == [2, 2, 2, 2, 1])
        #expect(d.bins.map(\.count).reduce(0, +) == d.total)
        #expect(d.bins.map(\.label) == ["≤−1R", "−1..0R", "0..1R", "1..2R", ">2R"])
        #expect(StockSageJournal.rDistribution([]) == nil)
    }

    // MARK: - HARDENING_BACKLOG #26: skew/kurtosis (fragile vs robust shape)

    @Test func rDistributionSkewAndKurtosisMatchTheClosedFormMoments() {

        let trades = [-2.0, -1, -0.5, 0, 0.5, 1, 1.5, 2, 3].map { closedR($0) }
        let d = StockSageJournal.rDistribution(trades)!
        #expect(abs(d.skewness - 0.0) < 1e-9)
        #expect(abs(d.kurtosis - 2.1390532544378704) < 1e-9)
    }

    @Test func allEqualRealizedRGuardsToSkew0Kurt3NotNaN() {

        let trades = [1.0, 1.0, 1.0, 1.0].map { closedR($0) }
        let d = StockSageJournal.rDistribution(trades)!
        #expect(d.skewness == 0)
        #expect(d.kurtosis == 3)
    }

    @Test func leftTailedLossesProduceNegativeSkewRightTailedWinsPositive() {

        let leftTailed = [0.5, 0.5, 0.5, 0.5, -3.0].map { closedR($0) }
        let dLeft = StockSageJournal.rDistribution(leftTailed)!
        #expect(dLeft.skewness < -0.2)
        #expect(dLeft.shapeNote.localizedCaseInsensitiveContains("fragile"))

        let rightTailed = [-0.5, -0.5, -0.5, -0.5, 3.0].map { closedR($0) }
        let dRight = StockSageJournal.rDistribution(rightTailed)!
        #expect(dRight.skewness > 0.2)
        #expect(dRight.shapeNote.localizedCaseInsensitiveContains("robust"))
    }

    @Test func tradesToSignificanceEstimate() {

        let r = StockSageJournal.tradesToSignificance([closedR(4), closedR(-2), closedR(4), closedR(-2)])!
        #expect(r.needed == 48)
        #expect(r.more == 44)

        #expect(StockSageJournal.tradesToSignificance([closedR(1), closedR(-1)]) == nil)

        #expect(StockSageJournal.tradesToSignificance([closedR(2)]) == nil)
    }

    @Test func nearZeroMeanHighVarianceSampleReturnsNilRatherThanTrapping() {

        let trades = [closedR(1000), closedR(-1000 + 3e-9)]
        #expect(StockSageJournal.tradesToSignificance(trades) == nil)
    }

    @Test func noisyZeroMeanSampleIsNotSignificant() {

        let c = StockSageJournal.expectancyConfidence([closedR(1), closedR(1), closedR(-1), closedR(-1)])!
        #expect(abs(c.expectancyR) < 1e-9)
        #expect(abs(c.stdErrR - (4.0 / 3).squareRoot() / 2) < 1e-9)
        #expect(!c.isSignificant)
        #expect(StockSageJournal.expectancyConfidence([closedR(1)]) == nil)
    }

    @Test func streakFindsBestWorstAndCurrentRun() {

        let trades = [
            closedAt("AAPL", exit: 120, at: 100),
            closedAt("MSFT", exit: 110, at: 200),
            closedAt("JPM", exit: 90, at: 300),
            closedAt("XOM", exit: 95, at: 400),
        ]
        let s = StockSageJournal.streak(trades)!
        #expect(abs(s.bestR - 2.0) < 1e-9 && s.bestSymbol == "AAPL")
        #expect(abs(s.worstR - (-1.0)) < 1e-9 && s.worstSymbol == "JPM")
        #expect(s.streakCount == 2 && s.streakIsWin == false)
    }

    @Test func streakCountsAWinningRun() {
        let trades = [closedAt("A", exit: 90, at: 100),
                      closedAt("B", exit: 120, at: 200),
                      closedAt("C", exit: 110, at: 300)]
        let s = StockSageJournal.streak(trades)!
        #expect(s.streakCount == 2 && s.streakIsWin == true)
        #expect(StockSageJournal.streak([]) == nil)
    }

    @Test func bySectorGroupsAndSortsByTotalR() {
        let trades = [
            tSym("AAPL", .long, entry: 100, stop: 90, shares: 1, exit: 120),
            tSym("AAPL", .long, entry: 100, stop: 90, shares: 1, exit: 90),
            tSym("JPM", .long, entry: 100, stop: 90, shares: 1, exit: 130),
            tSym("MSFT", .long, entry: 100, stop: 90, shares: 1),
        ]
        let s = StockSageJournal.bySector(trades)
        #expect(s.count == 2)
        #expect(s.first?.sector == "Financials")
        #expect(s.first?.totalR == 3 && s.first?.trades == 1 && s.first?.wins == 1)
        let tech = s.first { $0.sector == "Technology" }!
        #expect(tech.trades == 2 && tech.wins == 1)
        #expect(abs(tech.totalR - 1.0) < 1e-9)
        #expect(abs(tech.winRate - 0.5) < 1e-9)
        #expect(StockSageJournal.bySector([]).isEmpty)
    }

    @Test func profitFactorIsGrossWinOverGrossLoss() {
        let trades = [
            t(.long, entry: 100, stop: 90, shares: 1, exit: 120),
            t(.long, entry: 100, stop: 90, shares: 1, exit: 110),
            t(.long, entry: 100, stop: 90, shares: 1, exit: 90),
        ]
        #expect(abs(StockSageJournal.edge(trades).profitFactor! - 3.0) < 1e-9)

        #expect(StockSageJournal.edge([t(.long, entry: 100, stop: 90, shares: 1, exit: 120)]).profitFactor == nil)
    }

    @Test func edgeWithNoLossesHasZeroPayoffNotInfinity() {
        let onlyWins = [t(.long, entry: 100, stop: 90, shares: 1, exit: 120)]
        let e = StockSageJournal.edge(onlyWins)
        #expect(e.payoffRatio == 0)
        #expect(StockSageJournal.edge([]).closedWithR == 0)
    }

    @Test func statsOverClosedTradesOnly() {
        let trades = [
            t(.long, entry: 100, stop: 90, shares: 1, exit: 120),
            t(.long, entry: 100, stop: 90, shares: 1, exit: 90),
            t(.long, entry: 100, stop: 90, shares: 1),
        ]
        let s = StockSageJournal.stats(trades)
        #expect(s.closed == 2)
        #expect(s.wins == 1)
        #expect(s.winRate == 0.5)
        #expect(s.totalR == 1.0)
        #expect(s.avgR == 0.5)
        #expect(StockSageJournal.stats([]).closed == 0)
    }

    @Test func statsProfitCurrencyIsSingleCodeOrNilWhenMixed() {

        let usd = StockSageJournal.stats([tSym("AAPL", .long, entry: 100, stop: 90, shares: 1, exit: 150)])
        #expect(usd.totalProfit == 50)
        #expect(usd.profitCurrency == "USD")
        #expect(usd.profitSymbol == "AAPL")

        let sar = StockSageJournal.stats([tSym("2222.SR", .long, entry: 100, stop: 90, shares: 1, exit: 130)])
        #expect(sar.totalProfit == 30)
        #expect(sar.profitCurrency == "SAR")
        #expect(sar.profitSymbol == "2222.SR")

        let gbp = StockSageJournal.stats([tSym("SHEL.L", .long, entry: 500, stop: 400, shares: 1, exit: 900)])
        #expect(gbp.totalProfit == 400)
        #expect(gbp.profitCurrency == "GBP")
        #expect(gbp.profitSymbol == "SHEL.L")

        let mixed = StockSageJournal.stats([
            tSym("AAPL", .long, entry: 100, stop: 90, shares: 1, exit: 150),
            tSym("2222.SR", .long, entry: 100, stop: 90, shares: 1, exit: 130),
        ])
        #expect(mixed.totalProfit == 80)
        #expect(mixed.profitCurrency == nil)
        #expect(mixed.profitSymbol == nil)

        #expect(StockSageJournal.stats([]).profitCurrency == nil)
        #expect(StockSageJournal.stats([]).profitSymbol == nil)
    }

    @Test func realizedProfitRendersInBookCurrencyWithPenceNormalized() {
        #expect(StockSageCurrency.signedAmount(50, symbol: "AAPL") == "+50.00")
        #expect(StockSageCurrency.signedAmount(30, symbol: "2222.SR") == "+30.00 SAR")
        #expect(StockSageCurrency.signedAmount(400, symbol: "SHEL.L") == "+4.00 GBP")
    }

    @Test func closeFormPreviewShowsCurrencyCorrectPnLAndR() {
        let t = TradeRecord(symbol: "2222.SR", side: .long, entry: 30, stop: 28, target: nil,
                            shares: 100, openedAt: Date(timeIntervalSince1970: 0))
        #expect(t.profit(at: 33) == 300)
        #expect(abs(t.rMultiple(at: 33)! - 1.5) < 1e-9)
        #expect(StockSageCurrency.signedAmount(t.profit(at: 33), symbol: t.symbol) == "+300.00 SAR")

        #expect(StockSageCurrency.signedAmount(t.profit(at: 27), symbol: t.symbol) == "-300.00 SAR")
        #expect(abs(t.rMultiple(at: 27)! + 1.5) < 1e-9)
    }

    @Test func streakSingleWinTradeIsStreakOfOne() {
        let single = [TradeRecord(symbol: "AAPL", side: .long, entry: 100, stop: 90, target: nil, shares: 1,
                                 openedAt: Date(timeIntervalSince1970: 0),
                                 exitPrice: 120, closedAt: Date(timeIntervalSince1970: 100))]
        let s = StockSageJournal.streak(single)!
        #expect(s.streakCount == 1)
        #expect(s.streakIsWin == true)
        #expect(abs(s.bestR - 2.0) < 1e-9 && s.bestSymbol == "AAPL")
    }

    @Test func streakNoStreakWhenAllBreakeven() {
        let breakeven = (0..<3).map { i in
            TradeRecord(symbol: "X", side: .long, entry: 100, stop: 90, target: nil, shares: 1,
                        openedAt: Date(timeIntervalSince1970: Double(i) * 100),
                        exitPrice: 100, closedAt: Date(timeIntervalSince1970: Double(i) * 100 + 50))
        }
        let s = StockSageJournal.streak(breakeven)!
        #expect(s.streakCount == 0)
    }

    @Test func equityRiskAllWinnersZeroDrawdown() {
        let winners = [1.5, 2.0, 1.0].enumerated().map { i, r in
            TradeRecord(symbol: "X", side: .long, entry: 100, stop: 90, target: nil, shares: 1,
                        openedAt: Date(timeIntervalSince1970: Double(i) * 100),
                        exitPrice: 100 + r * 10, closedAt: Date(timeIntervalSince1970: Double(i) * 100 + 50))
        }
        let risk = StockSageJournal.equityRisk(winners)!
        #expect(risk.maxConsecutiveLosses == 0)
        #expect(abs(risk.maxDrawdownR) < 1e-9)
    }

    @Test func expectancyTrendDeltaAtBandExactlyIsFlat() {
        let flat = (0..<6).map { i -> TradeRecord in
            let r = i < 3 ? 0.0 : 0.3
            return TradeRecord(symbol: "X", side: .long, entry: 100, stop: 90, target: nil, shares: 1,
                              openedAt: Date(timeIntervalSince1970: Double(i) * 100),
                              exitPrice: 100 + r * 10, closedAt: Date(timeIntervalSince1970: Double(i) * 100 + 50))
        }
        let t = StockSageJournal.expectancyTrend(flat, band: 0.3)!
        #expect(t.direction == .flat)
    }

    @Test func classifyHealthPFBoundaryIsInclusive() {
        let atBound = StockSageJournal.classifyHealth(profitFactor: 1.5, expectancyR: 0.5, significant: true,
                                                      n: 30, maxDrawdownR: 3.0, minTrades: 20, deepDrawdownR: 8.0)
        #expect(atBound.verdict == .strong)
        let justBelow = StockSageJournal.classifyHealth(profitFactor: 1.49, expectancyR: 0.5, significant: true,
                                                        n: 30, maxDrawdownR: 3.0, minTrades: 20, deepDrawdownR: 8.0)
        #expect(justBelow.verdict == .developing)
    }

    // MARK: - history(for:in:) — "your history with this name" (2026-07-07, gap #2)

    @Test func historyAggregatesCountAndTotalR() {
        let trades = [
            tSym("AAPL", .long, entry: 190, stop: 185, shares: 10, exit: 194),
            tSym("AAPL", .long, entry: 190, stop: 185, shares: 10, exit: 188.5),
        ]
        let h = StockSageJournal.history(for: "AAPL", in: trades)!
        #expect(h.count == 2)
        #expect(abs(h.totalR - 0.5) < 1e-9)
        #expect(h.rDefinedCount == 2)
    }

    @Test func historyExcludesOpenTrades() {
        let open = TradeRecord(symbol: "AAPL", side: .long, entry: 190, stop: 185, target: nil,
                               shares: 10, openedAt: Date(timeIntervalSince1970: 0))
        let closed = tSym("AAPL", .long, entry: 190, stop: 185, shares: 10, exit: 194)
        let h = StockSageJournal.history(for: "AAPL", in: [open, closed])!
        #expect(h.count == 1)
        #expect(abs(h.totalR - 0.8) < 1e-9)
    }

    @Test func historyCountsClosedTradesWithUndefinedR() {
        let withR1 = tSym("AAPL", .long, entry: 190, stop: 185, shares: 10, exit: 194)
        let withR2 = tSym("AAPL", .long, entry: 190, stop: 185, shares: 10, exit: 188.5)

        let undefinedR = TradeRecord(symbol: "AAPL", side: .long, entry: 190, stop: 185, target: nil,
                                      shares: 10, openedAt: Date(timeIntervalSince1970: 0),
                                      exitPrice: nil, closedAt: Date(timeIntervalSince1970: 100))
        let h = StockSageJournal.history(for: "AAPL", in: [withR1, withR2, undefinedR])!
        #expect(h.count == 3)
        #expect(h.rDefinedCount == 2)
        #expect(abs(h.totalR - 0.5) < 1e-9)
    }

    @Test func historyIsNilOnZeroClosedTrades() {
        #expect(StockSageJournal.history(for: "AAPL", in: []) == nil)
        let onlyOpen = TradeRecord(symbol: "AAPL", side: .long, entry: 100, stop: 90, target: nil,
                                   shares: 1, openedAt: Date(timeIntervalSince1970: 0))
        #expect(StockSageJournal.history(for: "AAPL", in: [onlyOpen]) == nil)

        let msft = tSym("MSFT", .long, entry: 100, stop: 90, shares: 1, exit: 110)
        #expect(StockSageJournal.history(for: "AAPL", in: [msft]) == nil)
    }

    @Test func historyIsCaseInsensitive() {
        let trades = [tSym("AAPL", .long, entry: 190, stop: 185, shares: 10, exit: 194)]
        #expect(StockSageJournal.history(for: "aapl", in: trades)?.count == 1)
        #expect(StockSageJournal.history(for: "AaPl", in: trades)?.count == 1)
    }

    @Test func historyBySymbolMatchesHistoryForEverySymbol() {
        let open = TradeRecord(symbol: "TSLA", side: .long, entry: 200, stop: 190, target: nil,
                               shares: 5, openedAt: Date(timeIntervalSince1970: 0))
        let trades = [
            tSym("AAPL", .long, entry: 190, stop: 185, shares: 10, exit: 194),
            tSym("AAPL", .long, entry: 190, stop: 185, shares: 10, exit: 188.5),
            tSym("MSFT", .long, entry: 100, stop: 90, shares: 1, exit: 110),
            open,
        ]
        let dict = StockSageJournal.historyBySymbol(in: trades)
        for sym in ["AAPL", "MSFT", "TSLA"] {
            let expected = StockSageJournal.history(for: sym, in: trades)
            let actual = dict[sym]
            #expect(actual?.count == expected?.count)
            #expect(actual == nil ? expected == nil : abs((actual!.totalR) - (expected!.totalR)) < 1e-9)
            #expect(actual?.rDefinedCount == expected?.rDefinedCount)
        }

        #expect(dict["TSLA"] == nil)
        #expect(dict.count == 2)
    }
}

@MainActor
struct StockSageJournalStoreQASeedTests {

    @Test func qaSeedReplacesInMemoryWithoutTouchingUserDefaults() {
        let store = StockSageJournalStore.shared
        let saved = store.trades
        let key = StudyFixtureKeys.journal
        let beforeBytes = UserDefaults.standard.data(forKey: key)
        defer { store.qaSeed(saved) }

        let fake = [
            TradeRecord(symbol: "AAPL", side: .long, entry: 190, stop: 185, target: 200, shares: 10,
                       openedAt: Date(timeIntervalSince1970: 0), exitPrice: 194,
                       closedAt: Date(timeIntervalSince1970: 100)),
            TradeRecord(symbol: "AAPL", side: .long, entry: 190, stop: 185, target: 200, shares: 10,
                       openedAt: Date(timeIntervalSince1970: 200), exitPrice: 188.5,
                       closedAt: Date(timeIntervalSince1970: 300)),
        ]
        store.qaSeed(fake)

        #expect(store.trades.count == 2)
        #expect(store.trades == fake)

        let afterBytes = UserDefaults.standard.data(forKey: key)
        #expect(afterBytes == beforeBytes)
    }

    @Test func qaSeedRestoreRecoversExactOriginalTrades() {
        let store = StockSageJournalStore.shared
        let saved = store.trades
        store.qaSeed([tSymTopLevel("AAPL", .long, entry: 100, stop: 90, shares: 1, exit: 110)])
        #expect(store.trades.count == 1)
        store.qaSeed(saved)
        #expect(store.trades == saved)
    }

    @Test func twoFakeTradesStayUnderCalibrationMinSamplesFloor() {
        let fake = [
            TradeRecord(symbol: "AAPL", side: .long, entry: 190, stop: 185, target: 200, shares: 10,
                       openedAt: Date(timeIntervalSince1970: 0), exitPrice: 194,
                       closedAt: Date(timeIntervalSince1970: 100), conviction: 0.6),
            TradeRecord(symbol: "AAPL", side: .long, entry: 190, stop: 185, target: 200, shares: 10,
                       openedAt: Date(timeIntervalSince1970: 200), exitPrice: 188.5,
                       closedAt: Date(timeIntervalSince1970: 300), conviction: 0.6),
        ]
        #expect(StockSageConvictionCalibration.fit(fromJournal: fake) == nil)
    }

    private func tSymTopLevel(_ symbol: String, _ side: TradeRecord.Side, entry: Double, stop: Double,
                              shares: Double, exit: Double? = nil) -> TradeRecord {
        TradeRecord(symbol: symbol, side: side, entry: entry, stop: stop, target: nil,
                    shares: shares, openedAt: Date(timeIntervalSince1970: 0),
                    exitPrice: exit, closedAt: exit == nil ? nil : Date(timeIntervalSince1970: 100))
    }

    // MARK: JournalStore save() cross-process reconciliation (2026-07-09 — the paper store's

    private func isolatedJournal() -> (a: StockSageJournalStore, defaults: UserDefaults, suite: String) {
        let suite = "journal.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        return (StockSageJournalStore(defaults: defaults, key: StudyFixtureKeys.journal), defaults, suite)
    }

    private func journalTrade(_ symbol: String, day: Int) -> TradeRecord {
        TradeRecord(symbol: symbol, side: .long, entry: 100, stop: 90, target: 120, shares: 1,
                    openedAt: Date(timeIntervalSince1970: Double(day) * 86_400))
    }

    @Test func journalStaleProcessSaveCannotResurrectAClosedTrade() {
        let (a, defaults, suite) = isolatedJournal()
        defer { defaults.removePersistentDomain(forName: suite) }
        let t = journalTrade("AAA", day: 0)
        a.add(t)
        let b = StockSageJournalStore(defaults: defaults, key: StudyFixtureKeys.journal)
        #expect(b.trades.first?.isOpen == true)
        a.close(t.id, exitPrice: 118, at: Date(timeIntervalSince1970: 5 * 86_400))
        b.add(journalTrade("BBB", day: 1))
        let final = StockSageJournalStore(defaults: defaults, key: StudyFixtureKeys.journal)
        let aaa = final.trades.first { $0.symbol == "AAA" }
        #expect(aaa?.isOpen == false)
        #expect(aaa?.exitPrice == 118)
        #expect(final.trades.contains { $0.symbol == "BBB" })
    }

    @Test func journalForeignAddsSurviveAStaleSave() {
        let (a, defaults, suite) = isolatedJournal()
        defer { defaults.removePersistentDomain(forName: suite) }
        let b = StockSageJournalStore(defaults: defaults, key: StudyFixtureKeys.journal)
        a.add(journalTrade("AAA", day: 0))
        b.add(journalTrade("BBB", day: 1))
        let final = StockSageJournalStore(defaults: defaults, key: StudyFixtureKeys.journal)
        #expect(Set(final.trades.map(\.symbol)) == ["AAA", "BBB"])
    }

    @Test func journalRemoveStillDeletesDespiteTheReconcilingSave() {
        let (a, defaults, suite) = isolatedJournal()
        defer { defaults.removePersistentDomain(forName: suite) }
        let t = journalTrade("AAA", day: 0)
        a.add(t)
        a.remove(t.id)
        #expect(StockSageJournalStore(defaults: defaults, key: StudyFixtureKeys.journal).trades.isEmpty)
    }
}
