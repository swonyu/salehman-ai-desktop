import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Numeric input validation (pure)

struct StockSageInputTests {
    typealias I = StockSageInput

    @Test func positiveAmountAcceptsGoodRejectsBad() {
        #expect(I.positiveAmount("10000") == 10000)
        #expect(I.positiveAmount("10,000") == 10000)
        #expect(I.positiveAmount("  1.5 ") == 1.5)
        #expect(I.positiveAmount("0") == nil)
        #expect(I.positiveAmount("-5") == nil)
        #expect(I.positiveAmount("abc") == nil)
        #expect(I.positiveAmount("1.2.3") == nil)
        #expect(I.positiveAmount("") == nil)
    }

    @Test func percentBoundedZeroToMax() {
        #expect(I.percent("1") == 1)
        #expect(I.percent("2.5") == 2.5)
        #expect(I.percent("100") == 100)
        #expect(I.percent("0") == nil)
        #expect(I.percent("150") == nil)
        #expect(I.percent("100.1") == nil)
        #expect(I.percent("25", max: 20) == nil)
        #expect(I.percent("nope") == nil)

        #expect(I.percent("") == nil)
    }

    @Test func percentStripsThousandsSeparatorSameAsPositiveAmount() {

        #expect(I.percent("1,000") == nil)
        #expect(I.percent("1,000", max: 2000) == 1000)
    }

    @Test func nonNegativeAmountAcceptsTypedZeroButNeverDefaultsOne() {

        #expect(I.nonNegativeAmount("0") == 0)
        #expect(I.nonNegativeAmount("184.50") == 184.50)
        #expect(I.nonNegativeAmount("1,234.56") == 1234.56)
        #expect(I.nonNegativeAmount("") == nil)
        #expect(I.nonNegativeAmount("abc") == nil)
        #expect(I.nonNegativeAmount("-5") == nil)
        #expect(I.nonNegativeAmount("inf") == nil)
        #expect(I.nonNegativeAmount("nan") == nil)
    }

    @Test func positiveIntRejectsDecimalsAndNonPositive() {
        #expect(I.positiveInt("5000000") == 5_000_000)
        #expect(I.positiveInt("1,000") == 1000)
        #expect(I.positiveInt("0") == nil)
        #expect(I.positiveInt("-3") == nil)
        #expect(I.positiveInt("3.5") == nil)
        #expect(I.positiveInt("ten") == nil)
    }

    // MARK: - F10: grouping-aware comma policy (Saudi decimal-comma vs US thousands)

    @Test func commaPolicyReadsSaudiDecimalNotTenTimesTheRisk() {

        #expect(I.percent("2,5") == 2.5)
        #expect(I.percent("2,5") != 25)
        #expect(I.percent("12,34") == 12.34)
        #expect(I.percent("2,50") == 2.5)
        #expect(I.positiveAmount("2,5") == 2.5)
        #expect(I.nonNegativeAmount("0,5") == 0.5)
    }

    @Test func commaPolicyPreservesThousandsGrouping() {

        #expect(I.positiveAmount("10,000") == 10000)
        #expect(I.positiveAmount("1,234,567") == 1234567)
        #expect(I.nonNegativeAmount("1,234.56") == 1234.56)
        #expect(I.positiveInt("1,000") == 1000)
    }

    @Test func commaPolicyRejectsAmbiguousRatherThanFabricate() {
        #expect(I.positiveAmount("2,5000") == nil)
        #expect(I.positiveAmount("1.000,50") == nil)
        #expect(I.positiveAmount("1,23,45") == nil)
        #expect(I.positiveAmount("1,2345") == nil)
        #expect(I.percent("2,5", max: 3) == 2.5)
        #expect(I.percent("2,5", max: 2) == nil)
    }

    // MARK: - Non-decimal notations Foundation's Double()/Int() silently accept must be rejected

    @Test func rejectsHexAndOtherNonDecimalNotations() {
        #expect(I.percent("0x64") == nil)
        #expect(I.positiveAmount("0x10") == nil)
        #expect(I.positiveAmount("0x1p4") == nil)
        #expect(I.positiveAmount("0X1F") == nil)
        #expect(I.positiveAmount("0x2710") == nil)
    }

    // MARK: - clean() trims newlines too, not just whitespace (a broker/clipboard paste with a

    @Test func trimsTrailingNewlineNotJustWhitespace() {
        #expect(I.positiveAmount("10000\n") == 10000)
        #expect(I.positiveAmount("10,000\n") == 10000)
        #expect(I.positiveAmount("\n2,5\n") == 2.5)
    }
}
