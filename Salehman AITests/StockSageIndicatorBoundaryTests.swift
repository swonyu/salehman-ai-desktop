import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Indicator nil-boundary (F05 off-by-one companion)

struct StockSageIndicatorBoundaryTests {

    typealias I = StockSageIndicators

    @Test func macdComputesAtExactly35Bars() {
        let rising35 = (0..<35).map { 100.0 + Double($0) }
        #expect(I.macd(rising35) != nil)
        let rising34 = (0..<34).map { 100.0 + Double($0) }
        #expect(I.macd(rising34) == nil)
    }

    @Test func trendOKComputesAtExactly253Bars() {
        let rising253 = (0..<253).map { 100.0 + Double($0) }
        #expect(I.trendOK(rising253) != nil)
        let rising252 = (0..<252).map { 100.0 + Double($0) }
        #expect(I.trendOK(rising252) == nil)
    }
}
