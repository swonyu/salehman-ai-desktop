import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Position-size calculator (pure)

struct StockSagePositionSizerTests {

    typealias PS = StockSagePositionSizer

    @Test func sizeRejectsNonFiniteInputsInsteadOfCrashing() {

        #expect(PS.size(account: .infinity, riskFraction: 0.01, entry: 100, stop: 90) == nil)
        #expect(PS.size(account: 10_000, riskFraction: .infinity, entry: 100, stop: 90) == nil)
        #expect(PS.size(account: 10_000, riskFraction: 0.01, entry: .infinity, stop: 90) == nil)
        #expect(PS.size(account: .nan, riskFraction: 0.01, entry: 100, stop: 90) == nil)

        #expect(PS.size(account: 9_223_372_036_854_775_808.0, riskFraction: 1, entry: 2, stop: 1) == nil)

        #expect(PS.size(account: 10_000, riskFraction: 0.01, entry: 100, stop: 90)?.shares == 10)
    }

    @Test func summaryLineStatesSharesRiskAndHonestyCaveat() {

        let ps = PS.size(account: 10000, riskFraction: 0.01, entry: 100, stop: 90)!
        #expect(ps.shares == 10)
        #expect(abs(ps.dollarsAtRisk - 100) < 1e-9)
        let line = PS.summaryLine(ps, riskPct: 1)
        #expect(line.contains("10 shares"))
        #expect(line.contains("$100"))
        #expect(line.lowercased().contains("loss"))
    }

    @Test func summaryLineLabelsAtRiskInTheSymbolsOwnCurrency() {
        let ps = PS.size(account: 10000, riskFraction: 0.01, entry: 100, stop: 90)!

        #expect(PS.summaryLine(ps, riskPct: 1).contains("$100"))

        let sr = PS.summaryLine(ps, riskPct: 1, symbol: "2222.SR")
        #expect(sr.contains("SAR"))
        #expect(!sr.contains("$100"))

        #expect(PS.summaryLine(ps, riskPct: 1, symbol: "AAPL").contains("$100"))

        #expect(PS.summaryLine(ps, riskPct: 1, symbol: "VOD.L").contains("GBP"))
    }

    @Test func summaryLinePctOfAcctHonorsFXCorrectedOverride() {
        let ps = PS.size(account: 10000, riskFraction: 0.01, entry: 100, stop: 90)!
        #expect(ps.shares == 10)
        #expect(abs(ps.pctOfAccount - 10) < 1e-9)

        #expect(PS.summaryLine(ps, riskPct: 1).contains("10% of acct"))
        #expect(PS.summaryLine(ps, riskPct: 1, symbol: "AAPL").contains("10% of acct"))

        let corrected = PS.summaryLine(ps, riskPct: 1, symbol: "2222.SR", pctOverride: 2.67)
        #expect(corrected.contains("3% of acct"))
        #expect(!corrected.contains("10% of acct"))
    }

    @Test func summaryLineDisclosesUnfundableAtZeroSharesButFundableJustAboveIt() {
        let unfundable = PS.size(account: 100, riskFraction: 0.01, entry: 100, stop: 98)!
        #expect(unfundable.shares == 0)
        let unfundableLine = PS.summaryLine(unfundable, riskPct: 1)
        #expect(unfundableLine.contains("0 shares"))
        #expect(unfundableLine.contains("Below the 1-share minimum at your account size"))
        #expect(unfundableLine.contains("not fundable as sized"))

        let fundable = PS.size(account: 100, riskFraction: 0.01, entry: 100, stop: 99)!
        #expect(fundable.shares == 1)
        let fundableLine = PS.summaryLine(fundable, riskPct: 1)
        #expect(fundableLine.contains("1 shares"))
        #expect(!fundableLine.contains("1-share minimum"))
        #expect(!fundableLine.contains("not fundable"))
    }

    @Test func sizesToTheRiskBudget() {

        let p = PS.size(account: 10_000, riskFraction: 0.01, entry: 100, stop: 90)!
        #expect(p.shares == 10)
        #expect(abs(p.dollarsAtRisk - 100) < 1e-9)
        #expect(abs(p.notional - 1000) < 1e-9)
        #expect(abs(p.pctOfAccount - 10) < 1e-9)
    }

    @Test func roundsDownNeverOverRisking() {

        let p = PS.size(account: 10_000, riskFraction: 0.01, entry: 50, stop: 38)!
        #expect(p.shares == 8)
        #expect(abs(p.dollarsAtRisk - 96) < 1e-9)
        #expect(p.dollarsAtRisk <= 100)
    }

    @Test func worksForAShort() {

        let p = PS.size(account: 10_000, riskFraction: 0.01, entry: 50, stop: 55)!
        #expect(p.shares == 20)
        #expect(abs(p.dollarsAtRisk - 100) < 1e-9)
    }

    @Test func entryEqualsStopIsNil() {
        #expect(PS.size(account: 10_000, riskFraction: 0.01, entry: 100, stop: 100) == nil)
    }

    @Test func invalidInputsAreNil() {
        #expect(PS.size(account: 0, riskFraction: 0.01, entry: 100, stop: 90) == nil)
        #expect(PS.size(account: 10_000, riskFraction: 0, entry: 100, stop: 90) == nil)
        #expect(PS.size(account: 10_000, riskFraction: 0.01, entry: -1, stop: 90) == nil)
    }

    @Test func fxOverloadSizesTheStatedRiskFractionInTheSymbolsOwnCurrency() {

        let ps = PS.size(accountUSD: 10_000, riskFraction: 0.01, entry: 29.00, stop: 28.50,
                         rawUnitToUSD: 1.0 / 3.75)!
        #expect(ps.shares == 750)
        #expect(abs(ps.dollarsAtRisk - 375) < 1e-9)
        #expect(abs(ps.dollarsAtRisk * (1.0 / 3.75) - 100) < 1e-9)

        #expect(abs(ps.pctOfAccount - 58) < 1e-9)
    }

    @Test func fxOverloadWithRateOneIsByteIdenticalToThePlainSizer() {
        let plain = PS.size(account: 10_000, riskFraction: 0.01, entry: 100, stop: 90)!
        let fx = PS.size(accountUSD: 10_000, riskFraction: 0.01, entry: 100, stop: 90,
                         rawUnitToUSD: 1)!
        #expect(plain == fx)
    }

    @Test func fxOverloadHandlesMinorUnitQuotesGenerically() {

        let ps = PS.size(accountUSD: 10_000, riskFraction: 0.01, entry: 500, stop: 460,
                         rawUnitToUSD: 0.0125)!
        #expect(ps.shares == 200)
        #expect(abs(ps.dollarsAtRisk - 8_000) < 1e-9)
    }

    @Test func fxOverloadRejectsUnusableRatesInsteadOfGuessing() {

        #expect(PS.size(accountUSD: 10_000, riskFraction: 0.01, entry: 29, stop: 28.5, rawUnitToUSD: 0) == nil)
        #expect(PS.size(accountUSD: 10_000, riskFraction: 0.01, entry: 29, stop: 28.5, rawUnitToUSD: -1) == nil)
        #expect(PS.size(accountUSD: 10_000, riskFraction: 0.01, entry: 29, stop: 28.5, rawUnitToUSD: .infinity) == nil)
        #expect(PS.size(accountUSD: 10_000, riskFraction: 0.01, entry: 29, stop: 28.5, rawUnitToUSD: .nan) == nil)
    }

    @Test func mapOverloadResolvesTheSymbolsCurrencyFromTheRateMap() {

        let ps = PS.size(account: 10_000, riskFraction: 0.01, entry: 29.00, stop: 28.50,
                         symbol: "2222.SR", fxRatesToUSD: ["SAR": 1.0 / 3.75])!
        #expect(ps.shares == 750)
        #expect(abs(ps.dollarsAtRisk - 375) < 1e-9)
    }

    @Test func mapOverloadFallsBackToThePlainSizerForUSDEmptyMapAndUntrackedCurrencies() {
        let plain = PS.size(account: 10_000, riskFraction: 0.01, entry: 29.00, stop: 28.50)!

        #expect(PS.size(account: 10_000, riskFraction: 0.01, entry: 29.00, stop: 28.50,
                        symbol: "AAPL", fxRatesToUSD: ["SAR": 1.0 / 3.75]) == plain)

        #expect(PS.size(account: 10_000, riskFraction: 0.01, entry: 29.00, stop: 28.50,
                        symbol: "2222.SR", fxRatesToUSD: [:]) == plain)

        #expect(PS.size(account: 10_000, riskFraction: 0.01, entry: 29.00, stop: 28.50,
                        symbol: "2222.SR", fxRatesToUSD: ["JPY": 0.0065]) == plain)
    }
}
