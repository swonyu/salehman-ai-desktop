import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Pre-trade gate (pure)

struct StockSageTradeGateTests {
    typealias G = StockSageTradeGate

    @Test func cleanTradeClears() {
        let v = G.evaluate(hasStop: true, rewardToRisk: 2.5, riskFraction: 0.01,
                           maxCorrelation: 0.3, daysToEarnings: 30)
        #expect(v.decision == .clear)
        #expect(v.fails == 0 && v.warns == 0)
    }

    @Test func noStopBlocks() {
        let v = G.evaluate(hasStop: false, rewardToRisk: 3.0, riskFraction: 0.01)
        #expect(v.decision == .blocked)
        #expect(v.fails >= 1)
    }

    @Test func overRiskBlocks() {
        let v = G.evaluate(hasStop: true, rewardToRisk: 3.0, riskFraction: 0.03, maxRiskFraction: 0.02)
        #expect(v.decision == .blocked)
    }

    @Test func negativeSkewBlocksButThinSkewOnlyCautions() {
        #expect(G.evaluate(hasStop: true, rewardToRisk: 0.8, riskFraction: 0.01).decision == .blocked)
        #expect(G.evaluate(hasStop: true, rewardToRisk: 1.5, riskFraction: 0.01).decision == .caution)
        #expect(G.evaluate(hasStop: true, rewardToRisk: 2.0, riskFraction: 0.01).decision == .clear)
    }

    @Test func correlationAndEarningsCaution() {

        #expect(G.evaluate(hasStop: true, rewardToRisk: 2.5, riskFraction: 0.01, maxCorrelation: 0.85).decision == .caution)

        #expect(G.evaluate(hasStop: true, rewardToRisk: 2.5, riskFraction: 0.01, daysToEarnings: 2).decision == .caution)

        #expect(G.evaluate(hasStop: true, rewardToRisk: 2.5, riskFraction: 0.01, daysToEarnings: 20).decision == .clear)
    }

    @Test func failTrumpsWarn() {

        let v = G.evaluate(hasStop: false, rewardToRisk: 1.5, riskFraction: 0.01, maxCorrelation: 0.9)
        #expect(v.decision == .blocked)
        #expect(v.fails >= 1 && v.warns >= 1)
    }

    // MARK: - wave-11 rrIsNet label tests (F16) — hand-derived via derive_wave11f.swift

    @Test func rrIsNetTrueLabelsNetCostCheck() {
        let v = G.evaluate(hasStop: true, rewardToRisk: 2.5, riskFraction: 0.01, rrIsNet: true)
        #expect(v.decision == .clear)
        let rrCheck = v.checks.first { $0.label.contains("reward:risk") }
        #expect(rrCheck != nil)
        if let c = rrCheck {

            #expect(c.label.contains("Net reward:risk (after est. costs) 2.5:1"))
        }
    }

    @Test func rrIsNetFalseDefaultLabelIsGrossPrefix() {
        let v = G.evaluate(hasStop: true, rewardToRisk: 2.5, riskFraction: 0.01, rrIsNet: false)
        #expect(v.decision == .clear)
        let rrCheck = v.checks.first { $0.label.lowercased().contains("reward:risk") }
        #expect(rrCheck != nil)
        if let c = rrCheck {

            #expect(!c.label.hasPrefix("Net"))
            #expect(c.label == "Reward:risk 2.5:1 \u{2014} positive skew")
        }
    }

    @Test func netNegativeRRBlocksWithCostExceedFailLabel() {
        let v = G.evaluate(hasStop: true, rewardToRisk: -0.3, riskFraction: 0.01, rrIsNet: true)
        #expect(v.decision == .blocked)
        let rrCheck = v.checks.first { $0.label.contains("reward:risk") }
        #expect(rrCheck != nil)
        if let c = rrCheck {
            #expect(c.level == .fail)
            #expect(c.label.contains("costs exceed the reward (net-negative)"))

            #expect(c.label.contains("Net reward:risk (after est. costs)"))
        }
    }

    // MARK: - F36 correlation label bands (label-only fix; gate level unchanged)

    @Test func correlationAtSeventyNineIsModerateNotLow() {
        let v = G.evaluate(hasStop: true, rewardToRisk: 2.5, riskFraction: 0.01, maxCorrelation: 0.79)
        #expect(v.decision == .clear, "0.79 correlation must not warn — gate level unchanged")
        let corrCheck = v.checks.first { $0.label.lowercased().contains("correlation") }
        #expect(corrCheck != nil)
        if let c = corrCheck {
            #expect(c.level == .pass, "0.79 is not high enough to warn")

            #expect(c.label.contains("Moderate correlation 0.79"), "got: \(c.label)")
            #expect(c.label.contains("partial overlap with your book"), "got: \(c.label)")
            #expect(!c.label.contains("Low correlation"), "0.79 must not be labeled Low — got: \(c.label)")
        }
    }

    @Test func correlationAtFortyFiveIsLowAndAddsDiversification() {
        let v = G.evaluate(hasStop: true, rewardToRisk: 2.5, riskFraction: 0.01, maxCorrelation: 0.45)
        #expect(v.decision == .clear, "0.45 correlation must not warn — gate level unchanged")
        let corrCheck = v.checks.first { $0.label.lowercased().contains("correlation") }
        #expect(corrCheck != nil)
        if let c = corrCheck {
            #expect(c.level == .pass)

            #expect(c.label.contains("Low correlation"), "got: \(c.label)")
            #expect(c.label.contains("adds diversification"), "got: \(c.label)")
            #expect(!c.label.contains("Moderate"), "0.45 must not be labeled Moderate — got: \(c.label)")
        }
    }

    @Test func correlationBandBoundary05IsModerateNotLow() {

        let v = G.evaluate(hasStop: true, rewardToRisk: 2.5, riskFraction: 0.01, maxCorrelation: 0.50)
        #expect(v.decision == .clear)
        let corrCheck = v.checks.first { $0.label.lowercased().contains("correlation") }
        #expect(corrCheck != nil)
        if let c = corrCheck {
            #expect(c.level == .pass)
            #expect(c.label.contains("Moderate"), "0.50 should fall in moderate band — got: \(c.label)")
        }
    }

    @Test func correlationBandBoundary08IsHighlyCorrelated() {

        let v = G.evaluate(hasStop: true, rewardToRisk: 2.5, riskFraction: 0.01, maxCorrelation: 0.80)
        #expect(v.decision == .caution, "0.80 must still warn — gate unchanged")
        let corrCheck = v.checks.first { $0.label.lowercased().contains("correlation") }
        if let c = corrCheck {
            #expect(c.level == .warn)
            #expect(c.label.contains("Highly correlated"), "got: \(c.label)")
        }
    }
}
