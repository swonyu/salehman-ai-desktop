import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Earnings proximity (pure)

struct StockSageEarningsTests {

    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    @Test func severityBands() {
        #expect(StockSageEarnings.severity(daysUntil: 0) == .imminent)
        #expect(StockSageEarnings.severity(daysUntil: 3) == .imminent)
        #expect(StockSageEarnings.severity(daysUntil: 4) == .soon)
        #expect(StockSageEarnings.severity(daysUntil: 10) == .soon)
        #expect(StockSageEarnings.severity(daysUntil: 11) == .clear)
    }

    @Test func proximityCountsDaysAndFloorsThePast() {
        let inTwo = now.addingTimeInterval(2 * 86_400)
        let p = StockSageEarnings.proximity(now: now, earnings: inTwo)
        #expect(p.daysUntil == 2)
        #expect(p.severity == .imminent)
        #expect(p.isWarning)

        #expect(StockSageEarnings.proximity(now: now, earnings: now.addingTimeInterval(7 * 86_400)).severity == .soon)
        #expect(StockSageEarnings.proximity(now: now, earnings: now.addingTimeInterval(30 * 86_400)).severity == .clear)

        let past = StockSageEarnings.proximity(now: now, earnings: now.addingTimeInterval(-5 * 86_400))
        #expect(past.daysUntil == 0)
    }

    @Test func parsesSoonestEarningsEpoch() {
        let soon = 1_700_500_000.0, later = 1_700_900_000.0
        let json = """
        {"quoteSummary":{"result":[{"calendarEvents":{"earnings":{"earningsDate":[
          {"raw":\(later),"fmt":"later"},{"raw":\(soon),"fmt":"soon"}]}}}],"error":null}}
        """
        let date = StockSageEarnings.parseEarningsDate(Data(json.utf8))
        #expect(date == Date(timeIntervalSince1970: soon))
    }

    @Test func malformedOrEmptyBodyParsesToNil() {
        #expect(StockSageEarnings.parseEarningsDate(Data("{}".utf8)) == nil)
        #expect(StockSageEarnings.parseEarningsDate(Data("not json".utf8)) == nil)
        let noDates = """
        {"quoteSummary":{"result":[{"calendarEvents":{"earnings":{"earningsDate":[]}}}]}}
        """
        #expect(StockSageEarnings.parseEarningsDate(Data(noDates.utf8)) == nil)
    }

    // MARK: - F32: session-cache stale-expiry via deriveEarningsProximity

    @Test func deriveEarningsProximityEvictsEntriesMoreThanOneDayInThePast() {

        let pastDate = now.addingTimeInterval(-2 * 86_400)
        let result = StockSageStore.deriveEarningsProximity(["AAPL": pastDate], now: now)
        #expect(result["AAPL"] == nil,
                "A date 2 days in the past must be evicted — got: \(String(describing: result["AAPL"]))")
    }

    @Test func deriveEarningsProximityKeepsFutureDatesUnchanged() {

        let futureDate = now.addingTimeInterval(2 * 86_400)
        let result = StockSageStore.deriveEarningsProximity(["AAPL": futureDate], now: now)
        #expect(result["AAPL"] != nil, "A date 2 days in the future must not be evicted")
        #expect(result["AAPL"]?.daysUntil == 2)
        #expect(result["AAPL"]?.severity == .imminent)
    }

    @Test func deriveEarningsProximityKeepsRecentPastWithin86400() {

        let recentPast = now.addingTimeInterval(-0.5 * 86_400)
        let result = StockSageStore.deriveEarningsProximity(["AAPL": recentPast], now: now)
        #expect(result["AAPL"] != nil, "A date 12h in the past must not be evicted yet")
        #expect(result["AAPL"]?.daysUntil == 0)
        #expect(result["AAPL"]?.severity == .imminent)
    }

    @Test func deriveEarningsProximityEarningsRankPenaltyClearsForExpiredDate() {

        let pastDate = now.addingTimeInterval(-2 * 86_400)
        let earningsMap = StockSageStore.deriveEarningsProximity(["AAPL": pastDate], now: now)
        let advice = TradeAdvice(action: .buy, conviction: 0.8, regime: .bullTrend,
                                 rationale: [], stopPrice: 90, targetPrice: 110,
                                 suggestedWeight: 0.1, caveat: "")
        let fakeIdea = StockSageIdea(symbol: "AAPL", market: "M", price: 100, advice: advice, spark: [])
        let penalty = StockSageExpectedValue.earningsRankPenalty(for: fakeIdea, earnings: earningsMap)
        #expect(penalty == 0,
                "Expired earnings date must produce zero rank penalty — got \(penalty)")
    }

    @Test func deriveEarningsProximityEarningsRankPenaltyFiresForFreshImminentDate() {

        let futureDate = now.addingTimeInterval(2 * 86_400)
        let earningsMap = StockSageStore.deriveEarningsProximity(["AAPL": futureDate], now: now)
        let advice = TradeAdvice(action: .buy, conviction: 0.8, regime: .bullTrend,
                                 rationale: [], stopPrice: 90, targetPrice: 110,
                                 suggestedWeight: 0.1, caveat: "")
        let fakeIdea = StockSageIdea(symbol: "AAPL", market: "M", price: 100, advice: advice, spark: [])
        let penalty = StockSageExpectedValue.earningsRankPenalty(for: fakeIdea, earnings: earningsMap)
        #expect(penalty == 2000,
                "Imminent fresh earnings must produce the -2000 rank penalty — got \(penalty)")
    }
}
