import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Liquidity profile (pure)

struct StockSageLiquidityTests {

    typealias LQ = StockSageLiquidity

    @Test func tierBands() {
        #expect(LQ.tier(500_000) == .thin)
        #expect(LQ.tier(10_000_000) == .moderate)
        #expect(LQ.tier(200_000_000) == .deep)
    }

    @Test func thinNameIsFlagged() {

        let p = LQ.profile(closes: Array(repeating: 10, count: 30), volumes: Array(repeating: 50_000, count: 30))!
        #expect(p.tier == .thin)
        #expect(abs(p.avgDollarVolume - 500_000) < 1e-6)
        #expect(p.note.contains("Thin"))
    }

    @Test func deepNameIsCalm() {

        let p = LQ.profile(closes: Array(repeating: 100, count: 30), volumes: Array(repeating: 10_000_000, count: 30))!
        #expect(p.tier == .deep)
    }

    @Test func zeroVolumeReturnsNil() {

        #expect(LQ.profile(closes: Array(repeating: 1.1, count: 30), volumes: Array(repeating: 0, count: 30)) == nil)
        #expect(LQ.profile(closes: [], volumes: []) == nil)
    }

    @Test func averagesOnlyOverTheWindowAndUsableBars() {

        var closes = Array(repeating: 20.0, count: 40)
        var vols = Array(repeating: 100_000.0, count: 40)
        closes[39] = 20; vols[39] = 0
        let p = LQ.profile(closes: closes, volumes: vols, window: 30)!
        #expect(abs(p.avgDollarVolume - 2_000_000) < 1e-6)
    }

    @Test func onlyUSDPricedSymbolsGetADollarProfile() {
        #expect(LQ.isUSDPriced("AAPL"))
        #expect(LQ.isUSDPriced("BTC-USD"))
        #expect(!LQ.isUSDPriced("2222.SR"))
        #expect(!LQ.isUSDPriced("7203.T"))
        #expect(!LQ.isUSDPriced("VOD.L"))
        #expect(!LQ.isUSDPriced("EURUSD=X"))
        #expect(!LQ.isUSDPriced("^GSPC"))
    }

    @Test func humanDollarsFormatsScale() {
        #expect(LQ.humanDollars(2_300_000_000) == "$2.3B")
        #expect(LQ.humanDollars(45_000_000) == "$45M")
        #expect(LQ.humanDollars(800_000) == "$800K")

        #expect(LQ.humanDollars(999_950) == "$1.0M")
        #expect(LQ.humanDollars(999_500_000) == "$1.0B")
        #expect(LQ.humanDollars(999_499_999) == "$999M")
    }
}
