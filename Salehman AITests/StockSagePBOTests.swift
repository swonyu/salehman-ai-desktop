import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Probability of Backtest Overfitting (CSCV, Bailey-Borwein-Lopez de Prado-Zhu 2017)

struct StockSagePBOTests {
    typealias PBO = StockSagePBO

    @Test func tinyWorkedCaseMatchesHandDerivation() throws {
        let config0 = [0.01, 0.02, 0.01, 0.02, 0.01, 0.02, 0.01, 0.02]
        let config1 = [0.05, 0.06, -0.04, -0.05, 0.05, 0.06, -0.04, -0.05]
        let config2 = [0.03, -0.02, 0.02, -0.01, -0.03, 0.04, -0.02, 0.03]
        let r = try #require(PBO.cscv(returns: [config0, config1, config2], blocks: 4))
        #expect(r.pbo == 0.25)
        #expect(abs(r.medianLogit - Foundation.log(3.0)) < 1e-12)
        #expect(r.splits == 6)
        #expect(r.configs == 3)
        #expect(r.blocks == 4)
        #expect(r.blockLength == 2)
    }

    @Test func identicalConfigsYieldCoinFlipNotCertainOverfit() throws {
        let noise = [0.03, -0.02, 0.02, -0.01, -0.03, 0.04, -0.02, 0.03]
        let r = try #require(PBO.cscv(returns: [noise, noise, noise], blocks: 4))
        #expect(r.pbo == 0.5)
        #expect(r.medianLogit == 0.0)
        #expect(r.splits == 6)
    }

    @Test func pureOverfitBoundaryYieldsPBOofOne() throws {
        let a = [0.10, 0.09, -0.10, -0.09]
        let b = [0.01, 0.005, 0.01, 0.005]
        let r = try #require(PBO.cscv(returns: [a, b], blocks: 2))
        #expect(r.pbo == 1.0)
        #expect(abs(r.medianLogit - Foundation.log(0.5)) < 1e-12)
        #expect(r.splits == 2)
    }

    @Test func dominantConfigYieldsPBOofZero() throws {
        let a = [0.05, 0.04, 0.05, 0.06, 0.05, 0.04, 0.06, 0.05]
        let b = [0.02, -0.03, 0.01, -0.02, 0.03, -0.01, -0.02, 0.02]
        let c = [-0.01, -0.02, -0.01, -0.03, -0.02, -0.01, -0.02, -0.01]
        let r = try #require(PBO.cscv(returns: [a, b, c], blocks: 4))
        #expect(r.pbo == 0.0)
        #expect(abs(r.medianLogit - Foundation.log(3.0)) < 1e-12)
        #expect(r.splits == 6)
    }

    @Test func zeroVarianceConfigsNeverProduceNaNOrInf() throws {
        let flat = [0.01, 0.01, 0.01, 0.01, 0.01, 0.01, 0.01, 0.01]
        let r = try #require(PBO.cscv(returns: [flat, flat, flat], blocks: 4))
        #expect(r.pbo == 0.5)
        #expect(r.medianLogit == 0.0)
        #expect(r.pbo.isFinite && r.medianLogit.isFinite)
    }

    @Test func trailingRemainderIsDroppedFromTheEnd() throws {
        let config0 = [0.01, 0.02, 0.01, 0.02, 0.01, 0.02, 0.01, 0.02, 9.9, -9.9]
        let config1 = [0.05, 0.06, -0.04, -0.05, 0.05, 0.06, -0.04, -0.05, 9.9, -9.9]
        let config2 = [0.03, -0.02, 0.02, -0.01, -0.03, 0.04, -0.02, 0.03, 9.9, -9.9]
        let r = try #require(PBO.cscv(returns: [config0, config1, config2], blocks: 4))
        #expect(r.pbo == 0.25)
        #expect(abs(r.medianLogit - Foundation.log(3.0)) < 1e-12)
        #expect(r.blockLength == 2)
    }

    @Test func nilGuardsRefuseUnmeasurableInputs() {
        let row8 = [0.01, 0.02, 0.01, 0.02, 0.01, 0.02, 0.01, 0.02]
        #expect(PBO.cscv(returns: [row8], blocks: 4) == nil)
        #expect(PBO.cscv(returns: [row8, row8], blocks: 3) == nil)
        #expect(PBO.cscv(returns: [row8, row8], blocks: 0) == nil)
        let row6 = [0.01, 0.02, 0.01, 0.02, 0.01, 0.02]
        #expect(PBO.cscv(returns: [row6, row6], blocks: 4) == nil)
        let ragged = [0.01, 0.02, 0.01, 0.02, 0.01, 0.02, 0.01]
        #expect(PBO.cscv(returns: [row8, ragged], blocks: 4) == nil)
        #expect(PBO.cscv(returns: [], blocks: 4) == nil)
    }
}
