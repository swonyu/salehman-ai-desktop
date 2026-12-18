import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Downside-skew / left-tail read (pure)

struct StockSageReturnShapeTests {

    typealias RS = StockSageReturnShape

    private func closes(fromReturns rets: [Double]) -> [Double] {
        var px = 100.0
        var out = [px]
        for r in rets { px *= (1 + r); out.append(px) }
        return out
    }

    @Test func symmetricReturnsHaveZeroSkewAndNoLeftTail() throws {

        let rets = (0..<40).map { $0 % 2 == 0 ? 0.01 : -0.01 }
        let shape = RS.returnShape(closes: closes(fromReturns: rets))
        let s = try #require(shape)
        #expect(abs(s.skewness) < 0.2)
        #expect(s.isLeftTailed == false)
        #expect(!s.caveat.isEmpty)
    }

    @Test func negativeJumpsAmongSmallPositivesAreLeftTailed() throws {
        var rets = [Double](repeating: 0.002, count: 36)
        rets[7] = -0.12; rets[18] = -0.15; rets[29] = -0.10
        let shape = RS.returnShape(closes: closes(fromReturns: rets))
        let s = try #require(shape)
        #expect(s.skewness < 0)
        #expect(s.isLeftTailed == true)
        #expect(s.downside95 > 0)

        let sorted = rets.sorted()
        let medianDay = sorted[sorted.count / 2]
        #expect(s.downside95 >= abs(medianDay))
        #expect(!s.caveat.isEmpty)
    }

    @Test func strongNegativeSkewWithTinyDownsideIsNotLeftTailed() throws {
        let rets = [Double](repeating: 0.005, count: 37) + [Double](repeating: -0.015, count: 3)
        let s = try #require(RS.returnShape(closes: closes(fromReturns: rets)))
        #expect(s.skewness < -0.5)
        #expect(s.downside95 <= 0.02)
        #expect(abs(s.downside95 - 0.015) < 1e-6)
        #expect(s.isLeftTailed == false)
    }

    @Test func tooFewReturnsReturnsNil() {
        let rets29 = [Double](repeating: 0.001, count: 29)
        #expect(RS.returnShape(closes: closes(fromReturns: rets29)) == nil)
        #expect(RS.returnShape(closes: [100, 101, 102]) == nil)
        #expect(RS.returnShape(closes: []) == nil)
    }

    @Test func returnShapeCountBoundaryStraddlesThirty() {
        var rets29 = [Double](repeating: 0.002, count: 29); rets29[0] = -0.03
        #expect(RS.returnShape(closes: closes(fromReturns: rets29)) == nil)
        var rets30 = [Double](repeating: 0.002, count: 30); rets30[0] = -0.03
        let atMin = RS.returnShape(closes: closes(fromReturns: rets30))
        #expect(atMin != nil)
    }

    @Test func downsideInvariantsHold() throws {
        var rets = [Double](repeating: 0.003, count: 35)
        rets[10] = -0.08; rets[25] = -0.11
        let s = try #require(RS.returnShape(closes: closes(fromReturns: rets)))
        #expect(s.downside95 >= 0)
        #expect(s.worstDay <= -s.downside95 + 1e-12)
    }
}
