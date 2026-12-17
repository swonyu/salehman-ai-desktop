import Testing
import Foundation
@testable import Salehman_AI

// MARK: - QA fixture-ideas contract test

struct StockSageQAFixtureIdeasTests {
    @Test func qaFixturesProduceExpectedActionsPerCard() async {
        let ideas = await StockSageStore.buildIdeas(defs: StockSageStore.qaFixtureDefs(),
                                                    histories: StockSageStore.qaFixtureHistories())
        #expect(ideas.count == 5)

        func idea(_ symbol: String) -> StockSageIdea? {
            ideas.first { $0.symbol == symbol }
        }

        let nvda = idea("NVDA")
        #expect(nvda?.advice.action == .strongBuy)

        let aapl = idea("AAPL")
        #expect(aapl?.advice.action == .buy)

        let sr1120 = idea("1120.SR")
        #expect(sr1120?.advice.action == .sell || sr1120?.advice.action == .reduce)
        if let stop = sr1120?.advice.stopPrice, let price = sr1120?.price {
            #expect(stop > price)
        }

        let btc = idea("BTC-USD")
        #expect(btc?.advice.action == .strongBuy)

        let sr7010 = idea("7010.SR")
        #expect(sr7010?.advice.rationale.contains { $0.contains("⚠") } == true)
    }

    @Test func qaFixtureIdeasCarryATodayPriceAsOfSoTheBoardIsNotStale() async {
        let ideas = await StockSageStore.buildIdeas(defs: StockSageStore.qaFixtureDefs(),
                                                    histories: StockSageStore.qaFixtureHistories())
        #expect(ideas.count == 5)
        let todayKey = StockSageScanChunking.utcDayKey(Date())
        for idea in ideas {
            guard let asOf = idea.priceAsOf else {
                Issue.record("\(idea.symbol) has nil priceAsOf — fixture history dropped its dates")
                continue
            }
            #expect(StockSageScanChunking.utcDayKey(asOf) == todayKey)

            #expect(MarketsView.cardIsStale(generatedAt: idea.generatedAt, now: Date(),
                                            priceAsOf: idea.priceAsOf) == false)
        }
    }
}
