import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Multi-currency exposure (pure)

struct StockSageCurrencyTests {
    typealias CC = StockSageCurrency

    private func exp(_ b: CurrencyBreakdown, _ ccy: String) -> CurrencyExposure? {
        b.exposures.first { $0.currency == ccy }
    }

    @Test func majorUnitValueNormalizesLondonPence() {

        #expect(CC.majorUnitValue(symbol: "BP.L", rawValue: 40_000) == 400)
        #expect(CC.majorUnitValue(symbol: "bp.l", rawValue: 40_000) == 400)

        #expect(CC.majorUnitValue(symbol: "NPN.JO", rawValue: 300_000) == 3_000)
        #expect(CC.majorUnitValue(symbol: "npn.jo", rawValue: 300_000) == 3_000)

        #expect(CC.majorUnitValue(symbol: "AAPL", rawValue: 40_000) == 40_000)
        #expect(CC.majorUnitValue(symbol: "SAP.DE", rawValue: 1_000) == 1_000)
    }

    @Test func convertsAndWeightsWithoutFXFlagWhenSpread() {
        let b = CC.breakdown(holdings: [(1000, "USD"), (100, "EUR"), (50, "GBP")],
                             ratesToBase: ["EUR": 1.1, "GBP": 1.25], base: "USD")!
        #expect(abs(b.totalBase - 1172.5) < 1e-9)
        #expect(abs(exp(b, "EUR")!.baseValue - 110) < 1e-9)
        #expect(abs(exp(b, "GBP")!.baseValue - 62.5) < 1e-9)
        #expect(abs(exp(b, "USD")!.weight - 1000.0 / 1172.5) < 1e-9)
        #expect(b.exposures.map(\.currency) == ["USD", "EUR", "GBP"])
        #expect(b.concentration == nil && !b.hasFXRisk)
        #expect(b.unpriced.isEmpty)
    }

    @Test func flagsConcentrationInOneNonBaseCurrency() {
        let b = CC.breakdown(holdings: [(1000, "USD"), (1000, "EUR")],
                             ratesToBase: ["EUR": 1.0], base: "USD")!
        #expect(b.hasFXRisk)
        #expect(b.concentration?.currency == "EUR")
        #expect(abs(b.concentration!.weight - 0.5) < 1e-9)
    }

    @Test func excludesAndNamesUnpricedCurrencies() {
        let b = CC.breakdown(holdings: [(1000, "USD"), (100, "JPY")],
                             ratesToBase: [:], base: "USD")!
        #expect(abs(b.totalBase - 1000) < 1e-9)
        #expect(b.unpriced == ["JPY"])
        #expect(b.exposures.map(\.currency) == ["USD"])
    }

    @Test func currencyForSymbolFromSuffix() {
        #expect(CC.currencyForSymbol("AAPL") == "USD")
        #expect(CC.currencyForSymbol("BTC-USD") == "USD")
        #expect(CC.currencyForSymbol("2222.SR") == "SAR")
        #expect(CC.currencyForSymbol("BP.L") == "GBP")
        #expect(CC.currencyForSymbol("7203.T") == "JPY")
        #expect(CC.currencyForSymbol("FOO.ZZ") == "ZZ")
    }

    @Test func currencyForSymbolMapsDubaiFinancialMarketSuffix() {

        #expect(CC.currencyForSymbol("EMAAR.AE") == "AED")
        #expect(CC.currencyForSymbol("DEWA.AE") == "AED")
        #expect(CC.currencyForSymbol("emaar.ae") == "AED")
    }

    @Test func fxPairMapsToItsNonBaseLeg() {
        #expect(CC.currencyForSymbol("EURUSD=X") == "EUR")
        #expect(CC.currencyForSymbol("USDJPY=X") == "JPY")
        #expect(CC.currencyForSymbol("USDSAR=X") == "SAR")
        #expect(CC.currencyForSymbol("EURGBP=X") == "EUR")
        #expect(CC.currencyForSymbol("BTC-USD") == "USD")
    }

    // MARK: - L10N-01: approxAmount currency-suffix rendering

    @Test func approxAmountKeepsDollarPrefixForUSDSymbols() {
        #expect(CC.approxAmount(188, symbol: "AAPL") == "≈$188")
        #expect(CC.approxAmount(188.4, symbol: "BTC-USD") == "≈$188")
    }

    @Test func approxAmountUsesCurrencyCodeSuffixForNonUSDSymbols() {
        #expect(CC.approxAmount(188, symbol: "1120.SR") == "≈188 SAR")

        #expect(CC.approxAmount(400, symbol: "BP.L") == "≈4 GBP")
        #expect(CC.approxAmount(1000, symbol: "7203.T") == "≈1000 JPY")
    }

    @Test func guardsNothingConvertible() {
        #expect(CC.breakdown(holdings: [], ratesToBase: ["EUR": 1.1], base: "USD") == nil)
        #expect(CC.breakdown(holdings: [(100, "JPY")], ratesToBase: [:], base: "USD") == nil)
    }

    @Test func exposuresTieBreakDeterministicByCurrencyCode() {

        let b = CC.breakdown(holdings: [(1000, "USD"), (500, "GBP"), (500, "EUR")],
                             ratesToBase: ["GBP": 1.0, "EUR": 1.0], base: "USD")!
        #expect(b.exposures.map(\.currency) == ["USD", "EUR", "GBP"])

        let b2 = CC.breakdown(holdings: [(100, "USD"), (500, "GBP"), (500, "EUR")],
                              ratesToBase: ["GBP": 1.0, "EUR": 1.0], base: "USD")!
        #expect(b2.concentration?.currency == "EUR")
    }

    @Test func concentrationJustUnder25PercentNotFlagged() {
        let b = StockSageCurrency.breakdown(
            holdings: [(1000, "USD"), (333.33, "EUR")],
            ratesToBase: ["EUR": 1.0], base: "USD", concentrationThreshold: 0.25)!
        #expect(b.concentration == nil)
        #expect(!b.hasFXRisk)
    }

    // MARK: - ALERT-FMT-1: shared adaptive price formatter (3-tier)

    @Test func adaptivePriceSubDollarTierKeepsDogeStopAndTargetDistinct() {

        #expect(StockSageCurrency.adaptivePrice(0.104) == "0.1040")
        #expect(StockSageCurrency.adaptivePrice(0.099) == "0.0990")

        #expect(String(format: "%.2f", 0.104) == "0.10")
        #expect(String(format: "%.2f", 0.099) == "0.10")
        #expect(StockSageCurrency.adaptivePrice(0.104) != StockSageCurrency.adaptivePrice(0.099))
    }

    @Test func adaptivePriceTierBoundaries() {
        #expect(StockSageCurrency.adaptivePrice(0.0) == "0.00")
        #expect(StockSageCurrency.adaptivePrice(1.0) == "1.00")
        #expect(StockSageCurrency.adaptivePrice(188.4) == "188.40")
        #expect(StockSageCurrency.adaptivePrice(0.9999) == "0.9999")
        #expect(StockSageCurrency.adaptivePrice(0.01) == "0.0100")
        #expect(StockSageCurrency.adaptivePrice(0.0099) == "0.009900")
        #expect(StockSageCurrency.adaptivePrice(-0.104) == "-0.1040")
    }

    // MARK: - Audit 2026-07-12 pass-2 — conversionCurrencyForSymbol (the rate² FX-pair fix)

    @Test func conversionCurrencyKeysOnQuoteLegNotExposureLeg() {

        #expect(StockSageCurrency.currencyForSymbol("EURUSD=X") == "EUR")
        #expect(StockSageCurrency.conversionCurrencyForSymbol("EURUSD=X") == "USD")
        #expect(StockSageCurrency.conversionCurrencyForSymbol("GBPUSD=X") == "USD")

        #expect(StockSageCurrency.conversionCurrencyForSymbol("USDJPY=X") == "JPY")
        #expect(StockSageCurrency.conversionCurrencyForSymbol("USDSAR=X") == "SAR")

        #expect(StockSageCurrency.conversionCurrencyForSymbol("EURGBP=X") == "GBP")

        for sym in ["AAPL", "1120.SR", "VOD.L", "BTC-USD", "^GSPC"] {
            #expect(StockSageCurrency.conversionCurrencyForSymbol(sym) == StockSageCurrency.currencyForSymbol(sym))
        }

        #expect(StockSageCurrency.conversionCurrencyForSymbol("XYZ=X") == "USD")
    }

    @Test func usdQuotedFXPairValuesAtRateOneNotRateSquared() {
        let holding = "EURUSD=X"

        #expect(StockSageCurrency.conversionCurrencyForSymbol(holding) == "USD")

        #expect(StockSageCurrency.currencyForSymbol(holding) != StockSageCurrency.conversionCurrencyForSymbol(holding))
    }

    @Test func signedAmountLabelsNonUSDAndKeepsUSDByteIdentical() {
        #expect(StockSageCurrency.signedAmount(150, symbol: "AAPL") == "+150.00")
        #expect(StockSageCurrency.signedAmount(-27.5, symbol: "AAPL") == "-27.50")
        #expect(StockSageCurrency.signedAmount(150, symbol: "2222.SR") == "+150.00 SAR")
        #expect(StockSageCurrency.signedAmount(-4000, symbol: "SHEL.L") == "-40.00 GBP")
    }
}
