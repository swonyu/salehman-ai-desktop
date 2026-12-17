import Testing
import Foundation
@testable import Salehman_AI

@MainActor
struct StockSageIdeaProjectionTests {
    typealias P = StockSageIdeaProjection

    private func idea(_ symbol: String, market: String = "M", action: TradeAdvice.Action = .buy,
                      conviction: Double = 0.6, price: Double = 100,
                      stop: Double? = 90, target: Double? = 120) -> StockSageIdea {
        StockSageIdea(symbol: symbol, market: market, price: price,
                      advice: TradeAdvice(action: action, conviction: conviction, regime: .bullTrend,
                                          rationale: [], stopPrice: stop, targetPrice: target,
                                          suggestedWeight: 0.05, caveat: "x"),
                      spark: [])
    }

    private func displayed(_ ideas: [StockSageIdea], sort: P.Sort = .signal, filter: P.Filter = .all,
                           minConv: Double = 0, search: String = "") -> [StockSageIdea] {
        P.displayed(ideas, sort: sort, filter: filter, minConviction: minConv, search: search,
                    regime: nil, earnings: [:], liquidity: [:], seasonality: [:],
                    holds: .defaults, calibration: nil)
    }

    @Test func filterSemanticsPartitionActionsCorrectly() {
        let ideas = [idea("SB", action: .strongBuy), idea("B", action: .buy),
                     idea("H", action: .hold), idea("S", action: .sell), idea("R", action: .reduce)]
        #expect(displayed(ideas, filter: .all).map(\.symbol) == ["SB", "B", "H", "S", "R"])
        #expect(displayed(ideas, filter: .strongBuy).map(\.symbol) == ["SB"])
        #expect(displayed(ideas, filter: .buys).map(\.symbol) == ["SB", "B"])
        #expect(displayed(ideas, filter: .sells).map(\.symbol) == ["S", "R"])
    }

    @Test func minConvictionThresholdStraddlesTheBoundary() {
        let ideas = [idea("LO", conviction: 0.49), idea("AT", conviction: 0.50), idea("HI", conviction: 0.51)]
        #expect(displayed(ideas, minConv: 0.5).map(\.symbol) == ["AT", "HI"])
        #expect(displayed([idea("TINY", conviction: 0.01)], minConv: 0).map(\.symbol) == ["TINY"])
    }

    @Test func searchMatchesSymbolOrMarketCaseInsensitively() {
        let ideas = [idea("AAPL", market: "US Equity"), idea("2222.SR", market: "Tadawul")]
        #expect(displayed(ideas, search: "aapl").map(\.symbol) == ["AAPL"])
        #expect(displayed(ideas, search: "tadawul").map(\.symbol) == ["2222.SR"])
        #expect(displayed(ideas, search: "  AAPL  ").map(\.symbol) == ["AAPL"])
        #expect(displayed(ideas, search: "ZZZ").isEmpty)
        #expect(displayed(ideas, search: "   ").count == 2)
    }

    @Test func rewardRiskSortOrdersByHandDerivedRatios() {
        let a = idea("A", stop: 90, target: 130), b = idea("B", stop: 95, target: 110)
        #expect(displayed([b, a], sort: .rr).map(\.symbol) == ["A", "B"])
        #expect(abs(P.rewardRisk(a) - 3.0) < 1e-12)
        #expect(abs(P.rewardRisk(b) - 2.0) < 1e-12)
        let c = idea("C", stop: 99.9, target: 200)
        #expect(abs(P.rewardRisk(c) - 50) < 1e-12)

        #expect(P.rewardRisk(idea("X", stop: nil, target: 120)) == 0)
        #expect(P.rewardRisk(idea("Y", price: 100, stop: 100, target: 120)) == 0)
    }

    @Test func signalSortPreservesInputOrder() {
        let ideas = [idea("C3", conviction: 0.2), idea("A1", conviction: 0.9), idea("B2", conviction: 0.5)]
        #expect(displayed(ideas, sort: .signal).map(\.symbol) == ["C3", "A1", "B2"])

        #expect(displayed(ideas, sort: .conviction).map(\.symbol) == ["A1", "B2", "C3"])
    }

    @Test func enumRawValuesAndPickerContractAreStable() {
        #expect(P.Sort.conviction.rawValue == "Conviction")
        #expect(P.Sort.conviction.label == "Signal strength")
        #expect(P.Sort.momentumWeighted.rawValue == "Momentum-weighted")
        #expect(!P.Sort.pickerCases.contains(.momentumWeighted))
        #expect(P.Sort.pickerCases.count == P.Sort.allCases.count - 1)
        #expect(P.Filter.all.rawValue == "All" && P.Filter.buys.rawValue == "Buys")
    }
}
