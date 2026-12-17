import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Drawdown survival / risk-of-ruin (pure)

struct StockSageRiskOfRuinTests {

    @Test func compoundsLossesDown() {

        let mild = StockSageRiskOfRuin.scenario(losses: 5, fraction: 0.01)!
        #expect(abs(mild.survivalMultiple - 0.9509900499) < 1e-9)
        #expect(abs(mild.drawdownPct - 0.0490099501) < 1e-9)
        #expect(!mild.isSteep)

        let steep = StockSageRiskOfRuin.scenario(losses: 3, fraction: 0.10)!
        #expect(abs(steep.survivalMultiple - 0.729) < 1e-9)
        #expect(abs(steep.drawdownPct - 0.271) < 1e-9)
        #expect(steep.isSteep)
    }

    @Test func guardsBadInputs() {
        #expect(StockSageRiskOfRuin.scenario(losses: 0, fraction: 0.01) == nil)
        #expect(StockSageRiskOfRuin.scenario(losses: 3, fraction: 1.0) == nil)
        #expect(StockSageRiskOfRuin.scenario(losses: 3, fraction: 0.0) == nil)
    }

    @Test func drawdownPctIsFractionScaleNotPercent() {

        let nearWipe = StockSageRiskOfRuin.scenario(losses: 1, fraction: 0.95)!
        #expect(abs(nearWipe.drawdownPct - 0.95) < 1e-9)
        #expect(nearWipe.drawdownPct < 1.0)
        #expect(abs(nearWipe.drawdownPct * 100 - 95.0) < 1e-9)
    }
}
