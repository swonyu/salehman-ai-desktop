import Testing
import Foundation
@testable import Salehman_AI

// MARK: - What-if portfolio impact (pure)

struct StockSageWhatIfTests {

    typealias WI = StockSageWhatIf

    @Test func addingMoreOfTheTopClassCanCrossConcentrated() {

        let holdings = [(symbol: "AAPL", value: 40.0), (symbol: "BTC-USD", value: 60.0)]
        let i = WI.addingHolding(symbol: "ETH-USD", addedValue: 40, to: holdings)
        #expect(i.candidateClass == "Crypto")
        #expect(i.afterTopClass == "Crypto")
        #expect(i.afterTopFraction > 0.70 && i.afterTopFraction < 0.72)
        #expect(i.crossesConcentration)
        #expect(i.isWarning)
        #expect(i.note.contains("CONCENTRATED"))
    }

    @Test func addingADifferentClassReducesConcentration() {

        let holdings = [(symbol: "BTC-USD", value: 80.0), (symbol: "AAPL", value: 20.0)]
        let i = WI.addingHolding(symbol: "MSFT", addedValue: 80, to: holdings)
        #expect(i.beforeTopClass == "Crypto")
        #expect(i.afterTopClass == "Equity")
        #expect(!i.crossesConcentration)
        #expect(i.afterTopFraction < 0.60)
    }

    @Test func proposedAddValueCapsLeveragedNotionalToCash() {

        #expect(WI.proposedAddValue(sizedNotional: 200_000, account: 20_000, bookTotal: 20_000) == 20_000)

        #expect(WI.proposedAddValue(sizedNotional: nil, account: 20_000, bookTotal: 20_000) == 2_000)

        let book = [(symbol: "BTC-USD", value: 18_000.0), (symbol: "AAPL", value: 2_000.0)]
        let add = WI.proposedAddValue(sizedNotional: 200_000, account: 20_000, bookTotal: 20_000)
        let i = WI.addingHolding(symbol: "MSFT", addedValue: add, to: book)
        #expect(!i.crossesConcentration)
    }

    @Test func noteReportsBothLeadersWhenTopClassFlips() {

        let holdings = [(symbol: "EURUSD=X", value: 40.0), (symbol: "AAPL", value: 35.0), (symbol: "BTC-USD", value: 25.0)]
        let i = WI.addingHolding(symbol: "ETH-USD", addedValue: 50, to: holdings)
        #expect(i.candidateClass == "Crypto")
        #expect(i.beforeTopClass == "Forex")
        #expect(i.afterTopClass == "Crypto")
        #expect(i.afterTopFraction == 0.5)
        #expect(!i.crossesConcentration)
        #expect(!i.note.contains("raises Crypto"))
        #expect(!i.note.contains("from ~40%"))
        #expect(i.note == "Top class shifts from Forex (~40%) to Crypto (~50%).")
    }

    @Test func alreadyConcentratedDoesNotReCross() {

        let holdings = [(symbol: "AAPL", value: 100.0)]
        let i = WI.addingHolding(symbol: "MSFT", addedValue: 50, to: holdings)
        #expect(!i.crossesConcentration)
        #expect(i.afterTopFraction == 1.0)
    }
}
