import Testing
import Foundation
@testable import Salehman_AI

// MARK: - StockSage signal engine

struct StockSageSignalEngineTests {

    private func signal(_ prev: Double, _ now: Double) -> StockSageSignal {
        StockSageSignalEngine.generateSignal(symbol: "T", currentPrice: now, previousPrice: prev)
    }

    @Test func strongBuyAboveSixPercentUp() {
        let s = signal(100, 107)
        #expect(s.recommendation == .strongBuy)
        #expect(s.confidence <= 0.92)
    }

    @Test func strongSellAboveSixPercentDown() {
        let s = signal(100, 92)
        #expect(s.recommendation == .strongSell)
    }

    @Test func buyBetweenTwoPointFiveAndSix() {
        #expect(signal(100, 104).recommendation == .buy)
    }

    @Test func sellBetweenNegativeTwoPointFiveAndSix() {
        #expect(signal(100, 96).recommendation == .sell)
    }

    @Test func holdInsideTheQuietBand() {
        #expect(signal(100, 101).recommendation == .hold)
        #expect(signal(100, 99).recommendation == .hold)
    }

    @Test func holdConfidenceIsFlat() {
        #expect(signal(100, 100).confidence == 0.65)
    }

    @Test func invalidPricesHoldHonestlyNotConsolidating() {

        for s in [signal(0, 100), signal(100, 0), signal(-5, 100)] {
            #expect(s.recommendation == .hold)
            #expect(s.confidence == 0.5)
            #expect(s.reason == "No valid price to assess")
        }
    }

    @Test func confidenceCappedAtNinetyTwo() {

        #expect(signal(100, 150).confidence == 0.92)
    }

    @Test func boundaryAtExactlySixPercentIsBuyNotStrong() {

        #expect(signal(100, 106).recommendation == .buy)
    }

    @Test func zeroPreviousPriceDoesNotCrashAndHolds() {

        let s = signal(0, 50)
        #expect(s.recommendation == .hold)
        #expect(s.confidence == 0.5)
    }

    @Test func generateFromSymbolUsesLatestQuote() {
        let sym = StockSageSymbol(symbol: "X", market: "TASI", quotes: [
            StockSageQuote(price: 10, previousPrice: 10),
            StockSageQuote(price: 11, previousPrice: 10),
        ])
        #expect(StockSageSignalEngine.generateSignal(for: sym)?.recommendation == .strongBuy)
    }

    @Test func generateFromSymbolWithNoQuotesIsNil() {
        let sym = StockSageSymbol(symbol: "X", market: "TASI", quotes: [])
        #expect(StockSageSignalEngine.generateSignal(for: sym) == nil)
    }
}

// MARK: - Quote model math

struct StockSageQuoteTests {
    @Test func changePercentComputesCorrectly() {
        #expect(StockSageQuote(price: 110, previousPrice: 100).changePercent == 10)
        #expect(StockSageQuote(price: 90, previousPrice: 100).changePercent == -10)
    }
    @Test func changePercentGuardsZeroPrevious() {
        #expect(StockSageQuote(price: 50, previousPrice: 0).changePercent == 0)
    }
}

// MARK: - Briefing (deterministic / offline path)

struct StockSageBriefingTests {

    @Test func emptySymbolsReportsNothingTracked() {
        #expect(StockSageBriefingService.deterministicSummary(for: []) == "No symbols are being tracked yet.")
    }

    @Test func surfacesStrengthAndWeakness() {
        let symbols = [
            StockSageSymbol(symbol: "UP", market: "TASI", quotes: [
                StockSageQuote(price: 100, previousPrice: 100),
                StockSageQuote(price: 110, previousPrice: 100),
            ]),
            StockSageSymbol(symbol: "DN", market: "TASI", quotes: [
                StockSageQuote(price: 100, previousPrice: 100),
                StockSageQuote(price: 92, previousPrice: 100),
            ]),
        ]
        let summary = StockSageBriefingService.deterministicSummary(for: symbols)
        #expect(summary.contains("UP"))
        #expect(summary.contains("DN"))
        #expect(summary.contains("Strength"))
        #expect(summary.contains("Weakness"))
    }

    @Test func allConsolidatingReportsNoStrongSignals() {
        let flat = [StockSageSymbol(symbol: "FLAT", market: "TASI", quotes: [
            StockSageQuote(price: 100, previousPrice: 100),
            StockSageQuote(price: 100.5, previousPrice: 100),
        ])]
        #expect(StockSageBriefingService.deterministicSummary(for: flat).contains("consolidating"))
    }
}

// MARK: - Live quote feed (pure parsing — no network)

struct StockSageQuoteServiceTests {

    private func parse(_ json: String) -> StockSageQuoteService.LiveQuote? {
        StockSageQuoteService.parseChart(Data(json.utf8))
    }

    @Test func parsesPriceAndPreviousClose() {
        let q = parse(#"{"chart":{"result":[{"meta":{"symbol":"AAPL","regularMarketPrice":227.1,"previousClose":226.0,"chartPreviousClose":226.0}}],"error":null}}"#)
        #expect(q?.symbol == "AAPL")
        #expect(q?.price == 227.1)
        #expect(q?.previousClose == 226.0)
    }

    @Test func fallsBackToChartPreviousCloseForIndices() {

        let q = parse(#"{"chart":{"result":[{"meta":{"symbol":"^GSPC","regularMarketPrice":5500.0,"chartPreviousClose":5450.0}}],"error":null}}"#)
        #expect(q?.symbol == "^GSPC")
        #expect(q?.previousClose == 5450.0)
    }

    @Test func missingPreviousCloseIsTreatedAsFlat() {

        let q = parse(#"{"chart":{"result":[{"meta":{"symbol":"NEW","regularMarketPrice":42.0}}],"error":null}}"#)
        #expect(q?.previousClose == 42.0)
    }

    @Test func errorPayloadYieldsNil() {
        #expect(parse(#"{"chart":{"result":null,"error":{"code":"Not Found","description":"No data found"}}}"#) == nil)
    }

    @Test func zeroOrMissingPriceYieldsNil() {
        #expect(parse(#"{"chart":{"result":[{"meta":{"symbol":"X","regularMarketPrice":0,"previousClose":10}}]}}"#) == nil)
        #expect(parse(#"{"chart":{"result":[{"meta":{"symbol":"X","previousClose":10}}]}}"#) == nil)
    }

    @Test func garbageYieldsNilNotCrash() {
        #expect(parse("not json at all") == nil)
        #expect(parse("{}") == nil)
    }
}

// MARK: - Candle history parsing (feeds the indicators/advisor)

struct StockSageHistoryTests {

    @Test func parsesCandlesAndDropsNullGapBars() {

        let json = #"{"chart":{"result":[{"timestamp":[1700000000,1700086400,1700172800],"indicators":{"quote":[{"open":[10,null,12],"high":[11,null,13],"low":[9,null,11],"close":[10.5,null,12.5],"volume":[1000,null,1200]}]}}],"error":null}}"#
        let h = StockSageQuoteService.parseHistory(Data(json.utf8), symbol: "TEST")
        #expect(h?.count == 2)
        #expect(h?.closes == [10.5, 12.5])
        #expect(h?.highs == [11, 13])
        #expect(h?.symbol == "TEST")
        #expect(h?.latestClose == 12.5)
    }

    @Test func malformedHistoryYieldsNil() {
        #expect(StockSageQuoteService.parseHistory(Data("{}".utf8), symbol: "X") == nil)
        #expect(StockSageQuoteService.parseHistory(Data("garbage".utf8), symbol: "X") == nil)

        let one = #"{"chart":{"result":[{"timestamp":[1],"indicators":{"quote":[{"open":[1],"high":[1],"low":[1],"close":[1],"volume":[1]}]}}]}}"#
        #expect(StockSageQuoteService.parseHistory(Data(one.utf8), symbol: "X") == nil)
    }

    @Test func adviceFromHistoryUsesAtrStop() {

        let closes = (0..<250).map { 50.0 + 0.0153 * pow(Double($0), 2) }
        let history = StockSagePriceHistory(
            symbol: "UP", dates: closes.enumerated().map { Date(timeIntervalSince1970: Double($0.offset) * 86_400) },
            opens: closes, highs: closes.map { $0 + 1 }, lows: closes.map { $0 - 1 },
            closes: closes, volumes: closes.map { _ in 1000 })
        let advice = StockSageAdvisor.advise(history: history)
        #expect(advice.action == .strongBuy)
        #expect(advice.stopPrice != nil)
        #expect(advice.suggestedWeight > 0)
    }
}

// MARK: - Worldwide universe

struct StockSageUniverseTests {

    @Test func spansOnlyTadawulAndNasdaqWithUniqueTickers() {
        let u = StockSageUniverse.worldwide
        #expect(u.count > 800)
        #expect(Set(u.map(\.symbol)).count == u.count)
        #expect(StockSageUniverse.marketCount == 9)
    }

    @Test func leadsWithSaudiAndExcludesEveryOtherExchange() {
        let u = StockSageUniverse.worldwide
        #expect(u.first?.symbol == "2222.SR")
        let tickers = Set(u.map(\.symbol))
        #expect(tickers.contains("AAPL"))
        #expect(tickers.contains("MSFT"))

        for t in ["SHEL.L", "7203.T", "0700.HK", "RELIANCE.NS", "BHP.AX", "JPM", "SPY"] {
            #expect(!tickers.contains(t), "\(t) must be OUT post-restriction")
        }

        for s in tickers {
            #expect(s.uppercased().hasSuffix(".SR") || StockSageUniverse.nasdaqListed.contains(s.uppercased()),
                    "\(s) violates the Tadawul+NASDAQ rule")
        }
    }

    @Test func excludesForexAndCryptoButKeepsSARInfraRate() {
        let tickers = Set(StockSageUniverse.worldwide.map(\.symbol))

        for t in ["EURUSD=X", "USDSAR=X", "BTC-USD", "ETH-USD"] {
            #expect(!tickers.contains(t), "\(t) must be OUT post-restriction")
        }

        #expect(StockSageStore.infraFXSymbols == ["USDSAR=X"])
    }

    @Test func worldwideIsExactlyTheHandDerivedGroupsPlusCatalogExtraSum() {

        let keptSR = 29
        let keptNasdaq = 872
        let expected = keptSR + keptNasdaq
        #expect(expected == 901)
        #expect(StockSageUniverse.worldwide.count == expected)
        #expect(StockSageUniverse.worldwide.count > 800)
    }

    @Test func worldwideHasNoDuplicateSymbolsAfterPromotion() {
        let upper = StockSageUniverse.worldwide.map { $0.symbol.uppercased() }
        #expect(Set(upper).count == upper.count)
    }

    @Test func worldwideFirstElementIsStillAramcoPostPromotion() {
        #expect(StockSageUniverse.worldwide.first?.symbol == "2222.SR")
        #expect(StockSageUniverse.worldwide.count == 901)
    }

    @Test func worldwideEquityCountMatchesTheClassifierRuleAppliedIndependently() {
        let all = StockSageUniverse.worldwide.map(\.symbol)
        var indices = 0, forex = 0, crypto = 0, equities = 0
        for raw in all {
            let s = raw.uppercased()
            if s.hasPrefix("^") { indices += 1 }
            else if s.hasSuffix("=X") { forex += 1 }
            else if s.hasSuffix("-USD") { crypto += 1 }
            else { equities += 1 }
        }

        #expect(indices + forex + crypto + equities == all.count)

        let viaClassifier = StockSageUniverse.worldwide.filter { StockSageAllocation.assetClass($0.symbol) == "Equity" }.count
        #expect(equities == viaClassifier)

        #expect(viaClassifier > 800 && viaClassifier < 950)
    }

    @Test func coreIsTheGroupsDerivedCuratedSubsetOfWorldwide() {
        let core = StockSageUniverse.core
        let worldwide = StockSageUniverse.worldwide

        #expect(!core.isEmpty)
        #expect(core.count < worldwide.count)

        #expect(core.first?.symbol == "2222.SR")

        let worldwideSymbols = Set(worldwide.map { $0.symbol.uppercased() })
        #expect(core.allSatisfy { worldwideSymbols.contains($0.symbol.uppercased()) })

        #expect(!core.contains { $0.symbol == "SNOW" })

        let upper = core.map { $0.symbol.uppercased() }
        #expect(Set(upper).count == upper.count)
    }
}

// MARK: - User watchlist symbol validation (pure)

@MainActor
struct StockSageSymbolValidationTests {

    @Test func normalizesAndUppercases() {
        let r = StockSageStore.validateNewSymbol("  aapl ", alreadyTracked: [])
        #expect(r.symbol == "AAPL")
        #expect(r.error == nil)
    }

    @Test func rejectsEmptyAndMalformed() {
        #expect(StockSageStore.validateNewSymbol("", alreadyTracked: []).symbol == nil)
        #expect(StockSageStore.validateNewSymbol("a b", alreadyTracked: []).symbol == nil)
        #expect(StockSageStore.validateNewSymbol(String(repeating: "X", count: 21), alreadyTracked: []).symbol == nil)
    }

    @Test func rejectsAlreadyTracked() {
        let r = StockSageStore.validateNewSymbol("nvda", alreadyTracked: ["NVDA"])
        #expect(r.symbol == nil)
        #expect(r.error?.contains("already") == true)
    }

    @Test func acceptsSuffixedAndPairSymbols() {
        #expect(StockSageStore.validateNewSymbol("2222.SR", alreadyTracked: []).symbol == "2222.SR")
        #expect(StockSageStore.validateNewSymbol("btc-usd", alreadyTracked: []).symbol == "BTC-USD")
        #expect(StockSageStore.validateNewSymbol("eurusd=x", alreadyTracked: []).symbol == "EURUSD=X")
    }
}

// MARK: - Store (sample seed shape)

@MainActor
struct StockSageStoreTests {

    @Test func sampleSeedIsLabeledAndNonEmpty() {
        let store = StockSageStore.shared
        store.seedSampleData()
        #expect(store.isSampleData)
        #expect(!store.fetchAllSymbols().isEmpty)
    }

    @Test func fetchIsSortedByTicker() {
        let tickers = StockSageStore.shared.fetchAllSymbols().map(\.symbol)
        #expect(tickers == tickers.sorted())
    }

    @Test func replaceAllClearsSampleFlag() {
        let store = StockSageStore.shared
        let original = store.fetchAllSymbols()
        defer { store.replaceAll(original, isSample: true) }

        store.replaceAll([StockSageSymbol(symbol: "LIVE", market: "NYSE",
                                          quotes: [StockSageQuote(price: 1, previousPrice: 1)])],
                         isSample: false)
        #expect(!store.isSampleData)
        #expect(store.symbol(named: "live")?.symbol == "LIVE")
    }

    @Test func earningsProximityRecomputesFromRawDateAcrossDifferentNowValues() {
        let fetchTimeNow = Date(timeIntervalSince1970: 1_700_000_000)
        let earningsDate = fetchTimeNow.addingTimeInterval(8 * 86_400)
        let dates = ["AAPL": earningsDate]

        let atFetch = StockSageStore.deriveEarningsProximity(dates, now: fetchTimeNow)
        #expect(atFetch["AAPL"]?.daysUntil == 8)
        #expect(atFetch["AAPL"]?.severity == .soon)

        let laterNow = fetchTimeNow.addingTimeInterval(6 * 86_400)
        let later = StockSageStore.deriveEarningsProximity(dates, now: laterNow)
        #expect(later["AAPL"]?.daysUntil == 2)
        #expect(later["AAPL"]?.severity == .imminent)
    }

    @Test func riskParityDroppedNamesHoldingsWithNoHistoryOrZeroVol() {
        let positions = [
            PortfolioPosition(symbol: "GOOD", shares: 10, costBasis: 50),
            PortfolioPosition(symbol: "NOHIST", shares: 5, costBasis: 20),
            PortfolioPosition(symbol: "FLAT", shares: 5, costBasis: 20),
        ]
        let goodCloses = (0..<30).map { i -> Double in 100.0 + Double(i) * 0.3 + (i % 2 == 0 ? 1.5 : -1.2) }
        let goodHistory = StockSagePriceHistory(
            symbol: "GOOD",
            dates: goodCloses.enumerated().map { Date(timeIntervalSince1970: Double($0.offset) * 86_400) },
            opens: goodCloses, highs: goodCloses, lows: goodCloses, closes: goodCloses,
            volumes: goodCloses.map { _ in 1000 })
        let flatCloses = Array(repeating: 100.0, count: 30)
        let flatHistory = StockSagePriceHistory(
            symbol: "FLAT",
            dates: flatCloses.enumerated().map { Date(timeIntervalSince1970: Double($0.offset) * 86_400) },
            opens: flatCloses, highs: flatCloses, lows: flatCloses, closes: flatCloses,
            volumes: flatCloses.map { _ in 1000 })
        let histories = ["GOOD": goodHistory, "FLAT": flatHistory]

        let (holdings, dropped) = StockSageStore.splitRiskParityHoldings(positions: positions, histories: histories)
        #expect(holdings.map(\.symbol) == ["GOOD"])
        #expect(Set(dropped) == ["NOHIST", "FLAT"])
    }

    @Test func coverageGuardBailsRegardlessOfSampleDataState() {

        #expect(StockSageStore.coverageGuardShouldBail(coverage: 0.3, hasExistingSymbols: true))

        #expect(!StockSageStore.coverageGuardShouldBail(coverage: 0.8, hasExistingSymbols: true))

        #expect(!StockSageStore.coverageGuardShouldBail(coverage: 0.3, hasExistingSymbols: false))
    }
}
