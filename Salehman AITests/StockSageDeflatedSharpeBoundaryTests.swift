import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Deflated-Sharpe moments() nil-boundary (F05 off-by-one companion)

struct StockSageDeflatedSharpeBoundaryTests {

    typealias DS = StockSageDeflatedSharpe

    @Test func momentsComputeAtExactlyFourPoints() throws {
        let m = try #require(DS.moments([-1, 0, 0, 1]))
        #expect(abs(m.skew) < 1e-9)
        #expect(DS.moments([-1, 0, 1]) == nil)
    }
}
