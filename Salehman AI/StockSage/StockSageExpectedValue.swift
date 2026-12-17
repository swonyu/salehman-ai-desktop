import Foundation

// MARK: - Expected value (the "what's the best BET" score)

struct ExpectedValue: Sendable, Equatable {
    let winProbEstimate: Double
    let rewardR: Double
    let evR: Double
    nonisolated var isPositive: Bool { evR > 0 }
}

/// How concentrated the top fast-lane setups are by asset class — the honest check on
/// chasing velocity (which tends to crowd into one fast-turnover class, e.g. crypto).
struct FastLaneConcentration: Sendable, Equatable {
    let dominantClass: String
    let count: Int
    let total: Int
    nonisolated var isConcentrated: Bool { total >= 2 && count == total }
}

struct VelocityHoldDays: Sendable, Equatable {
    var crypto: Double
    var equity: Double
    nonisolated static let defaults = VelocityHoldDays(crypto: 3, equity: 12)
}

/// One-glance money-velocity rollup for the top-of-Markets header. Every field is a
/// value computed by a dedicated, tested helper — this just gathers them.
struct MoneyVelocitySummary: Sendable, Equatable {
    let bestSymbol: String?
    let bestEV: Double?
    let fastestSymbol: String?
    let fastestVelocity: Double?
    let weeklyR: Double?
    let weeklyRNet: Double?

    let weeklyRGrossSameBasket: Double?
    let weeklyTopCount: Int?
    let worstRunLosses: Int?
    let worstRunDrawdownPct: Double?
    let riskFraction: Double
    nonisolated var hasContent: Bool { bestSymbol != nil || fastestSymbol != nil || weeklyR != nil }

    nonisolated init(bestSymbol: String? = nil, bestEV: Double? = nil, fastestSymbol: String? = nil,
                     fastestVelocity: Double? = nil, weeklyR: Double? = nil, weeklyRNet: Double? = nil,
                     weeklyRGrossSameBasket: Double? = nil,
                     weeklyTopCount: Int? = nil,
                     worstRunLosses: Int? = nil,
                     worstRunDrawdownPct: Double? = nil, riskFraction: Double = 0.01) {
        self.bestSymbol = bestSymbol; self.bestEV = bestEV; self.weeklyRNet = weeklyRNet
        self.weeklyRGrossSameBasket = weeklyRGrossSameBasket
        self.weeklyTopCount = weeklyTopCount
        self.fastestSymbol = fastestSymbol; self.fastestVelocity = fastestVelocity
        self.weeklyR = weeklyR; self.worstRunLosses = worstRunLosses
        self.worstRunDrawdownPct = worstRunDrawdownPct; self.riskFraction = riskFraction
    }
}

enum StockSageExpectedValue {
    // MARK: - Band display constant (F22)

    nonisolated static let assumedWinBandLabel = "35–58%"

    nonisolated static func winProbEstimate(conviction: Double,
                                            calibration: StockSageConvictionCalibration? = nil) -> Double {
        if let calibration { return calibration.winProb(conviction) }
        return priorWinProb(conviction)
    }

    nonisolated static func priorWinProb(_ conviction: Double) -> Double {
        0.35 + Swift.max(0, Swift.min(1, conviction)) * 0.23
    }

    /// Expected value in R: pWin·rewardR − (1−pWin)·1. nil if there's no defined
    /// risk or reward (entry==stop or no target). Pass `calibration` to size on a measured
    /// win rate instead of the linear prior.
    nonisolated static func ev(conviction: Double, entry: Double, stop: Double, target: Double,
                               calibration: StockSageConvictionCalibration? = nil) -> ExpectedValue? {
        let risk = abs(entry - stop), reward = abs(target - entry)
        guard risk > 0, reward > 0 else { return nil }

        let rewardR = Swift.min(reward / risk, 50)
        let p = winProbEstimate(conviction: conviction, calibration: calibration)
        return ExpectedValue(winProbEstimate: p, rewardR: rewardR, evR: p * rewardR - (1 - p))
    }

    nonisolated static func moneyVelocityConcentrationWarning(_ concentration: FastLaneConcentration?) -> String? {
        guard let concentration, concentration.isConcentrated else { return nil }
        return "⚠︎ Fast lane is concentrated — your top \(concentration.total) fastest are all \(concentration.dominantClass); that's closer to one bet, not \(concentration.total). Diversify or size them as one."
    }

    nonisolated static func expectedHoldDays(forSymbol symbol: String, holds: VelocityHoldDays = .defaults) -> Double? {
        switch StockSageAllocation.assetClass(symbol) {
        case "Crypto": return holds.crypto
        case "Equity": return holds.equity
        default: return nil
        }
    }

    nonisolated static func expectedHoldDays(for idea: StockSageIdea, holds: VelocityHoldDays = .defaults) -> Double? {
        guard let base = expectedHoldDays(forSymbol: idea.symbol, holds: holds) else { return nil }

        guard let target = idea.advice.targetPrice, idea.price > 0,
              let daily = idea.dailyMove ?? typicalDailyMove(idea.spark), daily > 0 else { return base }
        let dist = abs(target - idea.price)
        guard dist > 0 else { return base }
        return Swift.max(base * 0.4, Swift.min(base * 3, dist / daily))
    }

    nonisolated static func typicalDailyMove(_ spark: [Double]) -> Double? {
        guard spark.count >= 3 else { return nil }
        var sum = 0.0
        for i in 1..<spark.count { sum += abs(spark[i] - spark[i - 1]) }
        let avg = sum / Double(spark.count - 1)
        return avg > 0 ? avg : nil
    }

    nonisolated static func velocity(for idea: StockSageIdea, holds: VelocityHoldDays = .defaults,
                                     calibration: StockSageConvictionCalibration? = nil) -> Double? {
        guard let e = ev(for: idea, calibration: calibration),
              let hold = expectedHoldDays(for: idea, holds: holds), hold > 0 else { return nil }
        return e.evR / hold
    }

    nonisolated static let minConvictionToRank = 0.40
    private nonisolated static func qualityWeight(_ conviction: Double) -> Double {
        0.4 + 0.6 * Swift.max(0, Swift.min(1, conviction))
    }

    /// Named, testable mirror of the exact `idea.advice.conviction < minConvictionToRank`
    /// comparison every rank-key function above already applies internally — so a caller OUTSIDE
    /// the ranking math (e.g. `StockSageTodayPlan.TodayActionPlan`) can check the same demotion
    /// condition without duplicating the threshold or risking it drifting out of sync.
    nonisolated static func isLowConviction(_ idea: StockSageIdea) -> Bool {
        idea.advice.conviction < minConvictionToRank
    }
    /// Quality-adjusted EV — the ranking key (the raw `ev` is still shown to the user).
    nonisolated static func qualityAdjustedEVR(for idea: StockSageIdea,
                                               calibration: StockSageConvictionCalibration? = nil) -> Double? {
        ev(for: idea, calibration: calibration).map { $0.evR * qualityWeight(idea.advice.conviction) }
    }

    nonisolated static func expectedLogGrowth(winProb: Double, rewardR: Double) -> Double {
        let w = Swift.max(0, Swift.min(1, winProb))
        let r = Swift.max(0.0001, rewardR)
        let f = Swift.max(0, Swift.min(0.5, (w - (1 - w) / r) / 2))
        guard f > 0 else { return 0 }
        let up = 1 + f * r, down = 1 - f
        guard up > 0, down > 0 else { return 0 }
        return w * Foundation.log(up) + (1 - w) * Foundation.log(down)
    }

    nonisolated static func financingCostInputs(for idea: StockSageIdea) -> (rate: Double, days: Double) {
        guard idea.advice.action == .sell || idea.advice.action == .reduce else { return (0, 0) }
        return (StockSageNetEdge.defaultShortBorrowRate, expectedHoldDays(for: idea) ?? 0)
    }

    nonisolated static func financingNoteSuffix(rate: Double, days: Double) -> String {
        (rate > 0 && days > 0) ? String(format: " + ~%.0fbps/yr short financing (assumed hold)", rate * 10_000) : ""
    }

    private nonisolated static func clearsCostAfterFrictions(_ idea: StockSageIdea,
                                                             calibration: StockSageConvictionCalibration? = nil) -> Bool {
        guard let stop = idea.advice.stopPrice, let target = idea.advice.targetPrice else { return true }
        let c = StockSageNetEdge.defaultCosts(forSymbol: idea.symbol)
        let (rate, days) = financingCostInputs(for: idea)
        guard let ne = StockSageNetEdge.evaluate(entry: idea.price, stop: stop, target: target,
                                                 spreadBps: c.spreadBps, slippageBps: c.slippageBps,
                                                 takerFeeBps: c.takerFeeBps,
                                                 annualFinancingRate: rate, holdDays: days) else { return true }

        return ne.clearsCost(estWinProb: winProbEstimate(conviction: idea.advice.conviction, calibration: calibration))
    }

    nonisolated static let minNetEVPerDayFloor = 0.005

    nonisolated static func netEVR(for idea: StockSageIdea,
                                   calibration: StockSageConvictionCalibration? = nil) -> Double? {
        guard let stop = idea.advice.stopPrice, let target = idea.advice.targetPrice else { return nil }
        let c = StockSageNetEdge.defaultCosts(forSymbol: idea.symbol)
        let p = winProbEstimate(conviction: idea.advice.conviction, calibration: calibration)
        let (rate, days) = financingCostInputs(for: idea)
        return StockSageNetEdge.evaluate(entry: idea.price, stop: stop, target: target,
                                         spreadBps: c.spreadBps, slippageBps: c.slippageBps,
                                         takerFeeBps: c.takerFeeBps,
                                         annualFinancingRate: rate, holdDays: days, winProb: p)?.netExpectancyR
    }

    nonisolated static func netVelocity(for idea: StockSageIdea, holds: VelocityHoldDays = .defaults,
                                        calibration: StockSageConvictionCalibration? = nil) -> Double? {
        guard let ne = netEVR(for: idea, calibration: calibration),
              let hold = expectedHoldDays(for: idea, holds: holds), hold > 0 else { return nil }
        return ne / hold
    }

    nonisolated static func belowNetCostFloor(for idea: StockSageIdea, holds: VelocityHoldDays = .defaults,
                                              calibration: StockSageConvictionCalibration? = nil) -> Bool {
        guard let nv = netVelocity(for: idea, holds: holds, calibration: calibration) else { return false }
        return nv < minNetEVPerDayFloor
    }

    enum NetCostFloorFlag: Sendable, Equatable {
        case belowFloor(netVelocity: Double)
        case clears
        nonisolated var isDeranked: Bool { if case .belowFloor = self { return true }; return false }
        var badge: String {
            if case .belowFloor = self { return "below net-cost floor" }
            return ""
        }
    }

    nonisolated static func netCostFloorFlag(for idea: StockSageIdea, holds: VelocityHoldDays = .defaults,
                                             calibration: StockSageConvictionCalibration? = nil) -> NetCostFloorFlag {
        guard let nv = netVelocity(for: idea, holds: holds, calibration: calibration),
              nv < minNetEVPerDayFloor else { return .clears }
        return .belowFloor(netVelocity: nv)
    }

    nonisolated static func earningsRankPenalty(for idea: StockSageIdea,
                                                earnings: [String: EarningsProximity]) -> Double {
        guard let prox = earnings[idea.symbol.uppercased()] else { return 0 }
        return prox.severity == .imminent ? 2000 : 0
    }

    nonisolated static func liquidityRankPenalty(for idea: StockSageIdea,
                                                 liquidity: [String: LiquidityProfile]) -> Double {
        guard let profile = liquidity[idea.symbol.uppercased()] else { return 0 }
        return profile.tier == .thin ? 3000 : 0
    }

    enum EarningsRankFlag: Sendable, Equatable {
        case demoted(daysUntil: Int)
        case approaching(daysUntil: Int)
        case clear(daysUntil: Int)
        case unknown

        var isDemoted: Bool { if case .demoted = self { return true }; return false }

        var badge: String {
            switch self {
            case .demoted(let d):     return "⚠︎ earnings ~\(d)d"
            case .approaching(let d): return "earnings ~\(d)d"
            case .clear, .unknown:    return ""
            }
        }
    }

    nonisolated static func earningsRankFlag(for idea: StockSageIdea,
                                             earnings: [String: EarningsProximity]) -> EarningsRankFlag {
        guard let prox = earnings[idea.symbol.uppercased()] else { return .unknown }
        switch prox.severity {
        case .imminent: return .demoted(daysUntil: prox.daysUntil)
        case .soon:     return .approaching(daysUntil: prox.daysUntil)
        case .clear:    return .clear(daysUntil: prox.daysUntil)
        }
    }

    private nonisolated static func evRankKey(for idea: StockSageIdea,
                                              calibration: StockSageConvictionCalibration? = nil) -> Double? {
        guard let base = qualityAdjustedEVR(for: idea, calibration: calibration) else { return nil }

        let netRatio: Double = {
            guard let e = ev(for: idea, calibration: calibration), e.evR > 0 else { return 1 }
            guard let ne = netEVR(for: idea, calibration: calibration) else { return 1 }
            return Swift.max(0, Swift.min(1, ne / e.evR))
        }()
        var key = base * netRatio
        if idea.advice.conviction < minConvictionToRank { key -= 1000 }
        if !clearsCostAfterFrictions(idea, calibration: calibration) { key -= 500_000 }
        return key
    }

    private enum RankSide { case buyFamily, sellFamily, neutral }
    private nonisolated static func side(_ idea: StockSageIdea) -> RankSide {
        switch idea.advice.action {
        case .buy, .strongBuy: return .buyFamily
        case .sell, .reduce:   return .sellFamily
        case .hold, .avoid:    return .neutral
        }
    }
    private nonisolated static func bannedFromTopRank(_ s: RankSide, regime: MarketRegime.State) -> Bool {
        switch regime {
        case .crisis, .trendingBear:
            if case .buyFamily = s { return true }; return false
        case .trendingBull:
            if case .sellFamily = s { return true }; return false
        case .ranging:               return false
        }
    }
    private nonisolated static func regimeAdjustedEVRankKey(for idea: StockSageIdea, regime: MarketRegime?,
                                                            calibration: StockSageConvictionCalibration? = nil) -> Double? {
        guard let base = evRankKey(for: idea, calibration: calibration) else { return nil }
        guard let r = regime else { return base }
        return bannedFromTopRank(side(idea), regime: r.state) ? base - 1_000_000 : base
    }
    private nonisolated static func velocityRankKey(for idea: StockSageIdea, holds: VelocityHoldDays,
                                                    calibration: StockSageConvictionCalibration? = nil) -> Double? {

        guard case .buyFamily = side(idea) else { return nil }

        guard let e = ev(for: idea, calibration: calibration),
              let hold = expectedHoldDays(for: idea, holds: holds), hold > 0 else { return nil }

        let grossLG = expectedLogGrowth(winProb: e.winProbEstimate, rewardR: e.rewardR)
        let netRatio: Double = {
            guard let ne = netEVR(for: idea, calibration: calibration), e.evR > 0 else { return 1 }
            return Swift.max(0, ne / e.evR)
        }()
        let v = grossLG * netRatio / hold

        if belowNetCostFloor(for: idea, holds: holds, calibration: calibration) { return v - 500_000 }
        return idea.advice.conviction >= minConvictionToRank ? v : v - 1000
    }

    nonisolated static func rankByVelocity(_ ideas: [StockSageIdea], holds: VelocityHoldDays = .defaults,
                                           earnings: [String: EarningsProximity] = [:],
                                           liquidity: [String: LiquidityProfile] = [:],
                                           calibration: StockSageConvictionCalibration? = nil) -> [StockSageIdea] {

        func key(_ idea: StockSageIdea) -> Double? {
            velocityRankKey(for: idea, holds: holds, calibration: calibration).map {
                $0 - earningsRankPenalty(for: idea, earnings: earnings) - liquidityRankPenalty(for: idea, liquidity: liquidity)
            }
        }

        var decorated: [(offset: Int, idea: StockSageIdea, key: Double?)] = []
        decorated.reserveCapacity(ideas.count)
        for (offset, idea) in ideas.enumerated() {
            decorated.append((offset: offset, idea: idea, key: key(idea)))
        }
        decorated.sort { a, b in
            switch (a.key, b.key) {
            case let (x?, y?): return x == y ? a.offset < b.offset : x > y
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return a.offset < b.offset
            }
        }
        return decorated.map(\.idea)
    }

    nonisolated static func ev(for idea: StockSageIdea,
                               calibration: StockSageConvictionCalibration? = nil) -> ExpectedValue? {
        guard let stop = idea.advice.stopPrice, let target = idea.advice.targetPrice else { return nil }
        return ev(conviction: idea.advice.conviction, entry: idea.price, stop: stop, target: target,
                  calibration: calibration)
    }

    enum EvSkipReason: Sendable, Equatable {
        case noStop
        case noTarget
        case noStopOrTarget

        nonisolated var label: String {
            switch self {
            case .noStop:         return "no stop"
            case .noTarget:       return "no target"
            case .noStopOrTarget: return "no stop or target"
            }
        }
    }
    nonisolated static func evSkipReason(for idea: StockSageIdea) -> EvSkipReason? {
        switch (idea.advice.stopPrice, idea.advice.targetPrice) {
        case (nil, nil): return .noStopOrTarget
        case (nil, _?):  return .noStop
        case (_?, nil):  return .noTarget
        case (_?, _?):   return nil
        }
    }

    nonisolated static func rankByEV(_ ideas: [StockSageIdea], regime: MarketRegime? = nil,
                                     earnings: [String: EarningsProximity] = [:],
                                     liquidity: [String: LiquidityProfile] = [:],
                                     seasonality: [String: MonthlySeasonality] = [:],
                                     calibration: StockSageConvictionCalibration? = nil) -> [StockSageIdea] {

        func key(_ idea: StockSageIdea) -> Double? {
            regimeAdjustedEVRankKey(for: idea, regime: regime, calibration: calibration).map {
                $0 - earningsRankPenalty(for: idea, earnings: earnings)
                   - liquidityRankPenalty(for: idea, liquidity: liquidity)
                   + seasonalityRankBonus(for: idea, seasonality: seasonality)
            }
        }

        var decorated: [(offset: Int, idea: StockSageIdea, key: Double?)] = []
        decorated.reserveCapacity(ideas.count)
        for (offset, idea) in ideas.enumerated() {
            decorated.append((offset: offset, idea: idea, key: key(idea)))
        }
        decorated.sort { a, b in
            switch (a.key, b.key) {
            case let (x?, y?): return x == y ? a.offset < b.offset : x > y
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return a.offset < b.offset
            }
        }
        return decorated.map(\.idea)
    }

    nonisolated static func bestOpportunity(_ ideas: [StockSageIdea], regime: MarketRegime? = nil,
                                            earnings: [String: EarningsProximity] = [:],
                                            liquidity: [String: LiquidityProfile] = [:],
                                            seasonality: [String: MonthlySeasonality] = [:],
                                            calibration: StockSageConvictionCalibration? = nil,
                                            preferVelocity: Bool = false,
                                            preferConfluence: Bool = false,
                                            holds: VelocityHoldDays = .defaults) -> (idea: StockSageIdea, ev: ExpectedValue)? {

        if let r = regime, bannedFromTopRank(.buyFamily, regime: r.state) { return nil }

        func rankVal(_ idea: StockSageIdea) -> Double {
            let base: Double
            if preferVelocity, let v = velocity(for: idea, holds: holds, calibration: calibration) {
                base = v
            } else {
                base = qualityAdjustedEVR(for: idea, calibration: calibration) ?? 0
            }
            let seasonalBonus = seasonalityRankBonus(for: idea, seasonality: seasonality)

            let netRatio: Double = {
                guard let e = ev(for: idea, calibration: calibration), e.evR > 0 else { return 1 }
                guard let ne = netEVR(for: idea, calibration: calibration) else { return 1 }
                return Swift.max(0, Swift.min(1, ne / e.evR))
            }()

            return base * netRatio + seasonalBonus
                - earningsRankPenalty(for: idea, earnings: earnings)
                - liquidityRankPenalty(for: idea, liquidity: liquidity)
        }
        let candidates = ideas.compactMap { idea -> (StockSageIdea, ExpectedValue)? in
            guard idea.advice.action == .buy || idea.advice.action == .strongBuy,
                  idea.advice.conviction >= minConvictionToRank,
                  clearsCostAfterFrictions(idea, calibration: calibration),

                  liquidity[idea.symbol.uppercased()]?.tier != .thin,
                  let e = ev(for: idea, calibration: calibration), e.evR > 0 else { return nil }
            return (idea, e)
        }
        guard preferVelocity || preferConfluence else {

            return candidates.max { rankVal($0.0) < rankVal($1.0) }.map { (idea: $0.0, ev: $0.1) }
        }

        let tieBand = 0.01
        return candidates.max { a, b in
            let av = rankVal(a.0), bv = rankVal(b.0)
            guard abs(av - bv) < tieBand else { return av < bv }
            if preferVelocity, a.0.advice.conviction != b.0.advice.conviction {
                return a.0.advice.conviction < b.0.advice.conviction
            }
            if preferConfluence, a.0.advice.timeframeAligned != b.0.advice.timeframeAligned {
                return !a.0.advice.timeframeAligned && b.0.advice.timeframeAligned
            }
            return false
        }.map { (idea: $0.0, ev: $0.1) }
    }

    nonisolated static func seasonalityTiltFires(_ stat: MonthlySeasonality.MonthStat) -> Bool {
        guard StockSageAdvisor.turnOfMonthEnabled, stat.samples >= 3 else { return false }
        if let t = stat.tStat, abs(t) < 1.0 { return false }
        return true
    }

    nonisolated static func seasonalityRankBonus(for idea: StockSageIdea,
                                                seasonality: [String: MonthlySeasonality] = [:]) -> Double {
        guard let s = seasonality[idea.symbol.uppercased()] else { return 0 }
        let m = StockSageSeasonality.currentMonth()
        guard let stat = StockSageSeasonality.stat(s, month: m), seasonalityTiltFires(stat) else { return 0 }

        let capped = Swift.max(-0.03, Swift.min(0.03, stat.avgReturn))
        let reliability = min(1.0, Double(stat.samples) / 5.0)
        let tilt = capped * reliability

        switch side(idea) {
        case .buyFamily:  return tilt
        case .sellFamily: return -tilt
        case .neutral:    return 0
        }
    }

    struct RankExplanation: Sendable, Equatable {
        let base: Double
        let seasonalityBonus: Double
        let earningsPenalty: Double
        let liquidityPenalty: Double
        nonisolated var total: Double { base + seasonalityBonus - earningsPenalty - liquidityPenalty }
        /// The terms that ACTUALLY moved this idea off its raw EV, largest-magnitude first — for a
        /// concise "why" line. Empty when only the base EV drove the rank (nothing to explain).
        nonisolated var activeAdjustments: [(label: String, delta: Double)] {
            var out: [(String, Double)] = []
            if seasonalityBonus != 0 { out.append(("seasonal month tilt", seasonalityBonus)) }
            if earningsPenalty != 0 { out.append(("earnings-soon demotion", -earningsPenalty)) }
            if liquidityPenalty != 0 { out.append(("thin-liquidity demotion", -liquidityPenalty)) }
            return out.sorted { abs($0.1) > abs($1.1) }
        }
    }

    nonisolated static func rankExplanation(for idea: StockSageIdea, regime: MarketRegime? = nil,
                                            earnings: [String: EarningsProximity] = [:],
                                            liquidity: [String: LiquidityProfile] = [:],
                                            seasonality: [String: MonthlySeasonality] = [:],
                                            calibration: StockSageConvictionCalibration? = nil) -> RankExplanation? {
        guard let base = regimeAdjustedEVRankKey(for: idea, regime: regime, calibration: calibration) else { return nil }
        return RankExplanation(base: base,
                               seasonalityBonus: seasonalityRankBonus(for: idea, seasonality: seasonality),
                               earningsPenalty: earningsRankPenalty(for: idea, earnings: earnings),
                               liquidityPenalty: liquidityRankPenalty(for: idea, liquidity: liquidity))
    }

    nonisolated static func fastLane(_ ideas: [StockSageIdea], holds: VelocityHoldDays = .defaults,
                                     calibration: StockSageConvictionCalibration? = nil,
                                     earnings: [String: EarningsProximity] = [:],
                                     liquidity: [String: LiquidityProfile] = [:]) -> [StockSageIdea] {
        ideas.enumerated().compactMap { idx, idea -> (Int, StockSageIdea, Double)? in
            guard let e = ev(for: idea, calibration: calibration), e.evR > 0,
                  let v = velocityRankKey(for: idea, holds: holds, calibration: calibration) else { return nil }
            let key = v - earningsRankPenalty(for: idea, earnings: earnings) - liquidityRankPenalty(for: idea, liquidity: liquidity)
            return (idx, idea, key)
        }
        .sorted { $0.2 == $1.2 ? $0.0 < $1.0 : $0.2 > $1.2 }
        .map { $0.1 }
    }

    private nonisolated static let momentumQualityLookback = 21
    /// Kaufman efficiency-ratio floor read as "a genuine trend, not chop" (Kaufman's own guidance
    /// is roughly 0.3–0.4 for a tradable trend). Below this, net price movement is mostly noise.
    private nonisolated static let momentumQualityTrendThreshold = 0.35

    nonisolated static func momentumQuality(for idea: StockSageIdea, closes: [Double]) -> Double {
        var hot = 0, total = 0
        if let er = StockSageIndicators.efficiencyRatio(closes) {
            total += 1
            if er >= momentumQualityTrendThreshold { hot += 1 }
        }
        if let m = StockSageIndicators.macd(closes) {
            total += 1
            if m.histogram > 0 { hot += 1 }
        }
        if let ret = StockSageIndicators.returnOverPeriod(closes, period: momentumQualityLookback) {
            total += 1
            if ret > 0 { hot += 1 }
        }
        guard total > 0 else { return 1.0 }
        return Double(hot) / Double(total)
    }

    nonisolated static func rankByVelocityWeighted(_ ideas: [StockSageIdea], closes: [String: [Double]] = [:],
                                                   holds: VelocityHoldDays = .defaults,
                                                   calibration: StockSageConvictionCalibration? = nil,
                                                   earnings: [String: EarningsProximity] = [:],
                                                   liquidity: [String: LiquidityProfile] = [:]) -> [StockSageIdea] {
        let lane = fastLane(ideas, holds: holds, calibration: calibration, earnings: earnings, liquidity: liquidity)
        func weightedVelocity(_ idea: StockSageIdea) -> Double {
            let rawKey = velocityRankKey(for: idea, holds: holds, calibration: calibration) ?? 0

            let key = rawKey
                - earningsRankPenalty(for: idea, earnings: earnings)
                - liquidityRankPenalty(for: idea, liquidity: liquidity)
            guard key > 0 else { return key }
            let series = closes[idea.symbol] ?? []
            guard !series.isEmpty else { return key }
            return key * momentumQuality(for: idea, closes: series)
        }

        var decorated: [(offset: Int, idea: StockSageIdea, key: Double)] = []
        decorated.reserveCapacity(lane.count)
        for (offset, idea) in lane.enumerated() {
            decorated.append((offset: offset, idea: idea, key: weightedVelocity(idea)))
        }
        decorated.sort { a, b in
            a.key == b.key ? a.offset < b.offset : a.key > b.key
        }
        return decorated.map(\.idea)
    }

    nonisolated static func expectedWeeklyR(_ ideas: [StockSageIdea], maxConcurrent: Int = 3, tradingDays: Double = 5,
                                            holds: VelocityHoldDays = .defaults,
                                            calibration: StockSageConvictionCalibration? = nil) -> Double? {
        expectedWeeklyR(lane: fastLane(ideas, holds: holds, calibration: calibration), ideas: ideas,
                        maxConcurrent: maxConcurrent, tradingDays: tradingDays, holds: holds, calibration: calibration)
    }

    nonisolated static func expectedWeeklyR(lane: [StockSageIdea], ideas: [StockSageIdea], maxConcurrent: Int = 3,
                                            tradingDays: Double = 5, holds: VelocityHoldDays = .defaults,
                                            calibration: StockSageConvictionCalibration? = nil,
                                            earnings: [String: EarningsProximity] = [:],
                                            liquidity: [String: LiquidityProfile] = [:]) -> Double? {
        let vels = lane.prefix(Swift.max(0, maxConcurrent)).compactMap { velocity(for: $0, holds: holds, calibration: calibration) }
        guard !vels.isEmpty else { return nil }

        let concentrationFactor = fastLaneConcentration(ideas, topN: maxConcurrent, holds: holds, calibration: calibration, earnings: earnings, liquidity: liquidity)?.isConcentrated == true ? 0.70 : 1.0
        return vels.reduce(0, +) * tradingDays * concentrationFactor
    }

    nonisolated static func netExpectedWeeklyR(_ ideas: [StockSageIdea], maxConcurrent: Int = 3,
                                               tradingDays: Double = 5,
                                               holds: VelocityHoldDays = .defaults,
                                               calibration: StockSageConvictionCalibration? = nil,
                                               earnings: [String: EarningsProximity] = [:],
                                               liquidity: [String: LiquidityProfile] = [:]) -> Double? {
        netExpectedWeeklyR(lane: fastLane(ideas, holds: holds, calibration: calibration, earnings: earnings, liquidity: liquidity),
                           ideas: ideas, maxConcurrent: maxConcurrent, tradingDays: tradingDays, holds: holds,
                           calibration: calibration, earnings: earnings, liquidity: liquidity)
    }

    nonisolated static func netExpectedWeeklyR(lane: [StockSageIdea], ideas: [StockSageIdea], maxConcurrent: Int = 3,
                                               tradingDays: Double = 5,
                                               holds: VelocityHoldDays = .defaults,
                                               calibration: StockSageConvictionCalibration? = nil,
                                               earnings: [String: EarningsProximity] = [:],
                                               liquidity: [String: LiquidityProfile] = [:]) -> Double? {
        let vels = lane
            .prefix(Swift.max(0, maxConcurrent))
            .compactMap { netVelocity(for: $0, holds: holds, calibration: calibration) }
        guard !vels.isEmpty else { return nil }

        let concentrationFactor = fastLaneConcentration(ideas, topN: maxConcurrent, holds: holds, calibration: calibration, earnings: earnings, liquidity: liquidity)?.isConcentrated == true ? 0.70 : 1.0
        return vels.reduce(0, +) * tradingDays * concentrationFactor
    }

    /// Account-aware weekly $ estimate: expected weekly R × the dollar value of 1R
    /// (account × riskFraction). nil without an account, risk, or a non-empty fast
    /// lane. An ESTIMATE that assumes you take & re-cycle the top setups — NOT income.
    nonisolated static func expectedWeeklyDollars(_ ideas: [StockSageIdea], account: Double, riskFraction: Double,
                                                  maxConcurrent: Int = 3, tradingDays: Double = 5,
                                                  holds: VelocityHoldDays = .defaults,
                                                  calibration: StockSageConvictionCalibration? = nil) -> Double? {
        guard account > 0, riskFraction > 0, account.isFinite, riskFraction.isFinite,
              let wkR = expectedWeeklyR(ideas, maxConcurrent: maxConcurrent, tradingDays: tradingDays, holds: holds, calibration: calibration) else { return nil }
        return wkR * account * riskFraction
    }

    nonisolated static func assumedWeeklyRoundTrips(_ ideas: [StockSageIdea], maxConcurrent: Int = 3,
                                                    tradingDays: Double = 5,
                                                    holds: VelocityHoldDays = .defaults,
                                                    calibration: StockSageConvictionCalibration? = nil) -> Double? {
        let lane = fastLane(ideas, holds: holds, calibration: calibration).prefix(Swift.max(0, maxConcurrent))
        let cycles = lane.compactMap { idea -> Double? in
            guard let hold = expectedHoldDays(for: idea, holds: holds), hold > 0 else { return nil }
            return tradingDays / hold
        }
        guard !cycles.isEmpty else { return nil }
        return cycles.reduce(0, +)
    }

    nonisolated static func weeklyTurnoverNote(_ ideas: [StockSageIdea], maxConcurrent: Int = 3,
                                               tradingDays: Double = 5,
                                               holds: VelocityHoldDays = .defaults,
                                               calibration: StockSageConvictionCalibration? = nil) -> String? {
        guard let trips = assumedWeeklyRoundTrips(ideas, maxConcurrent: maxConcurrent, tradingDays: tradingDays,
                                                  holds: holds, calibration: calibration) else { return nil }

        let laneCount = fastLane(ideas, holds: holds, calibration: calibration)
            .prefix(Swift.max(0, maxConcurrent))
            .filter { (expectedHoldDays(for: $0, holds: holds) ?? 0) > 0 }
            .count
        return String(format: "Assumes ≈%.1f round trips across the top %d this week — every re-entry pays the est. round-trip costs this gross figure excludes (turnover is the #1 documented edge-killer at this horizon).",
                      trips, laneCount)
    }

    nonisolated static func tradingDaysForLane(_ ideas: [StockSageIdea], holds: VelocityHoldDays = .defaults,
                                               calibration: StockSageConvictionCalibration? = nil) -> Double {
        tradingDaysForLane(lane: fastLane(ideas, holds: holds, calibration: calibration))
    }

    nonisolated static func tradingDaysForLane(lane: [StockSageIdea]) -> Double {
        guard !lane.isEmpty else { return 5 }
        let crypto = lane.filter { StockSageAllocation.assetClass($0.symbol) == "Crypto" }.count
        return (5 + 2 * Double(crypto) / Double(lane.count)).rounded()
    }

    nonisolated static func cryptoRiskScaler(annualizedVol: Double, baseline: Double = 0.20) -> Double {
        guard baseline > 0 else { return 1 }
        return Swift.max(1, annualizedVol / baseline)
    }

    nonisolated static func dailyVariancePct(annualizedVol: Double?) -> Double? {
        guard let vol = annualizedVol, vol.isFinite, vol > 0 else { return nil }
        return vol / 252.0.squareRoot() * 100
    }

    /// A one-glance money-velocity rollup: the best bet now, the fastest-compounding
    /// setup, and the estimated weekly R — each a value already computed elsewhere,
    /// composed for a single header. All optional; `hasContent` gates the card.
    nonisolated static func summary(_ ideas: [StockSageIdea], trades: [TradeRecord] = [],
                                    fraction: Double = 0.01, holds: VelocityHoldDays = .defaults,
                                    regime: MarketRegime? = nil,
                                    earnings: [String: EarningsProximity] = [:],
                                    liquidity: [String: LiquidityProfile] = [:],
                                    seasonality: [String: MonthlySeasonality] = [:],
                                    calibration: StockSageConvictionCalibration? = nil) -> MoneyVelocitySummary {

        let best = bestOpportunity(ideas, regime: regime, earnings: earnings, liquidity: liquidity, seasonality: seasonality, calibration: calibration)

        let fastest = rankByVelocity(ideas, holds: holds, earnings: earnings, liquidity: liquidity, calibration: calibration)
            .first(where: { (ev(for: $0, calibration: calibration)?.evR ?? -1) > 0
                            && !netCostFloorFlag(for: $0, holds: holds, calibration: calibration).isDeranked })

        let dd = StockSageJournal.equityRisk(trades)
            .flatMap { StockSageRiskOfRuin.scenario(losses: $0.maxConsecutiveLosses, fraction: fraction) }

        let netAwareLane = fastLane(ideas, holds: holds, calibration: calibration, earnings: earnings, liquidity: liquidity)
        return MoneyVelocitySummary(
            bestSymbol: best?.idea.symbol,
            bestEV: best?.ev.evR,
            fastestSymbol: fastest?.symbol,
            fastestVelocity: fastest.flatMap { netVelocity(for: $0, holds: holds, calibration: calibration) },

            weeklyR: expectedWeeklyR(ideas, tradingDays: tradingDaysForLane(ideas, holds: holds, calibration: calibration), holds: holds, calibration: calibration),

            weeklyRNet: netExpectedWeeklyR(lane: netAwareLane, ideas: ideas, tradingDays: tradingDaysForLane(ideas, holds: holds, calibration: calibration), holds: holds, calibration: calibration, earnings: earnings, liquidity: liquidity),

            weeklyRGrossSameBasket: expectedWeeklyR(lane: netAwareLane, ideas: ideas, tradingDays: tradingDaysForLane(ideas, holds: holds, calibration: calibration), holds: holds, calibration: calibration, earnings: earnings, liquidity: liquidity),

            weeklyTopCount: Swift.min(3, fastLane(ideas, holds: holds, calibration: calibration).count),
            worstRunLosses: dd?.losses,
            worstRunDrawdownPct: dd?.drawdownPct,
            riskFraction: fraction)
    }

    /// A short, ordered, copyable action list built from the summary — best bet, fastest,
    /// est. weekly, and a hard risk rule. Every line is hedged; it is NOT advice.
    nonisolated static func playbook(_ s: MoneyVelocitySummary) -> String {
        var lines = ["Money-velocity playbook — estimates, not advice. Size every entry with a stop."]
        var n = 1
        if let sym = s.bestSymbol, let ev = s.bestEV {
            lines.append("\(n). Best bet now: \(sym) — est. EV \(String(format: "%+.2f", ev))R (gross). Enter only with a defined stop.")
            n += 1
        }
        if let sym = s.fastestSymbol, let v = s.fastestVelocity {

            lines.append("\(n). Fastest compounding: \(sym) — est. \(String(format: "%+.2f", v))R/day net (faster turnover, more variance).")
            n += 1
        }
        if let netWk = s.weeklyRNet {

            let grossPart = s.weeklyRGrossSameBasket.map { String(format: " (gross %+.1fR before costs)", $0) } ?? ""
            lines.append("\(n). Run the top setups: ~\(String(format: "%+.1f", netWk))R/week net of est. costs\(grossPart) — an estimate assuming you take and re-cycle them, not income.")
            n += 1
        } else if let wk = s.weeklyR {

            lines.append("\(n). Run the top setups: ~\(String(format: "%+.1f", wk))R/week gross, before costs — an estimate assuming you take and re-cycle them, not income.")
            n += 1
        }
        if let losses = s.worstRunLosses, let dd = s.worstRunDrawdownPct {
            let pct = Int((s.riskFraction * 100).rounded())
            lines.append("\(n). Risk control: your worst run (\(losses)) at \(pct)%/trade ≈ −\(String(format: "%.1f", dd * 100))%. Keep risk small enough to survive it.")
            n += 1
        }
        lines.append("\(n). Rule: risk ≤1% per trade, always a stop, never chase. Speed compounds only if you stay in the game.")
        return lines.joined(separator: "\n")
    }

    /// Concentration of the top fast-lane setups by asset class. Chasing velocity
    /// (shortest holds) tends to pile into crypto — so the "diversification" of the
    /// fast lane can be an illusion. `isConcentrated` = the top-N are ALL one class.
    nonisolated static func fastLaneConcentration(_ ideas: [StockSageIdea], topN: Int = 3,
                                                  holds: VelocityHoldDays = .defaults,
                                                  calibration: StockSageConvictionCalibration? = nil,
                                                  earnings: [String: EarningsProximity] = [:],
                                                  liquidity: [String: LiquidityProfile] = [:]) -> FastLaneConcentration? {

        fastLaneConcentration(lane: fastLane(ideas, holds: holds, calibration: calibration, earnings: earnings, liquidity: liquidity), topN: topN)
    }

    nonisolated static func fastLaneConcentration(lane: [StockSageIdea], topN: Int = 3) -> FastLaneConcentration? {
        let top = Array(lane.prefix(Swift.max(0, topN)))
        guard top.count >= 2 else { return nil }
        let counts = Dictionary(grouping: top.map { StockSageAllocation.assetClass($0.symbol) }, by: { $0 })
            .mapValues(\.count)
        guard let dominant = counts.max(by: { $0.value < $1.value }) else { return nil }
        return FastLaneConcentration(dominantClass: dominant.key, count: dominant.value, total: top.count)
    }

    nonisolated static func weeklyDollarsIncludesUnfundableRow(lane: [StockSageIdea], account: Double,
                                                               riskFraction: Double, maxConcurrent: Int = 3,
                                                               fxRatesToUSD: [String: Double] = [:]) -> Bool {

        guard account > 0, riskFraction > 0, account.isFinite, riskFraction.isFinite else { return false }
        for idea in lane.prefix(Swift.max(0, maxConcurrent)) {
            guard let stop = idea.advice.stopPrice,
                  let ps = StockSagePositionSizer.size(account: account, riskFraction: riskFraction,
                                                       entry: idea.price, stop: stop,
                                                       symbol: idea.symbol, fxRatesToUSD: fxRatesToUSD)
            else { continue }
            if ps.shares == 0 { return true }
        }
        return false
    }

    nonisolated static func fastLaneByClass(_ ideas: [StockSageIdea], holds: VelocityHoldDays = .defaults,
                                            calibration: StockSageConvictionCalibration? = nil,
                                            earnings: [String: EarningsProximity] = [:],
                                            liquidity: [String: LiquidityProfile] = [:])
    -> (crypto: [StockSageIdea], equity: [StockSageIdea]) {
        let lane = fastLane(ideas, holds: holds, calibration: calibration, earnings: earnings, liquidity: liquidity)
        return (lane.filter { StockSageAllocation.assetClass($0.symbol) == "Crypto" },
                lane.filter { StockSageAllocation.assetClass($0.symbol) == "Equity" })
    }

    nonisolated static func cryptoRotationDominant(crypto: [StockSageIdea], equity: [StockSageIdea],
                                                   holds: VelocityHoldDays = .defaults,
                                                   calibration: StockSageConvictionCalibration? = nil) -> Bool {
        let cryptoSum = crypto.compactMap { velocity(for: $0, holds: holds, calibration: calibration) }.reduce(0, +)
        let equitySum = equity.compactMap { velocity(for: $0, holds: holds, calibration: calibration) }.reduce(0, +)
        guard cryptoSum > 0 else { return false }
        return cryptoSum > equitySum * 1.5
    }

    nonisolated static func laneCorrelation(crypto: [StockSageIdea], equity: [StockSageIdea],
                                            histories: [String: [Double]]) -> Double? {
        func returns(_ ideas: [StockSageIdea]) -> [[Double]] {
            ideas.compactMap { histories[$0.symbol.uppercased()] }
                 .map(StockSagePortfolioAnalytics.dailyReturns)
                 .filter { $0.count >= 2 }
        }
        let cryptoReturns = returns(crypto), equityReturns = returns(equity)
        guard !cryptoReturns.isEmpty, !equityReturns.isEmpty else { return nil }
        var sum = 0.0, pairs = 0
        for c in cryptoReturns {
            for e in equityReturns {

                guard let corr = StockSagePortfolioAnalytics.correlation(c, e) else { continue }
                sum += corr; pairs += 1
            }
        }
        return pairs > 0 ? sum / Double(pairs) : nil
    }

    nonisolated static func laneCorrelation(crypto: [StockSageIdea], equity: [StockSageIdea],
                                            dated histories: [String: [(date: Date, ret: Double)]]) -> Double? {
        func series(_ ideas: [StockSageIdea]) -> [[(date: Date, ret: Double)]] {
            ideas.compactMap { histories[$0.symbol.uppercased()] }.filter { $0.count >= 2 }
        }
        let cryptoSeries = series(crypto), equitySeries = series(equity)
        guard !cryptoSeries.isEmpty, !equitySeries.isEmpty else { return nil }
        var sum = 0.0, pairs = 0
        for c in cryptoSeries {
            for e in equitySeries {

                let aligned = StockSagePortfolioAnalytics.alignByDate([c, e])
                guard aligned.count == 2,
                      let corr = StockSagePortfolioAnalytics.correlation(aligned[0], aligned[1]) else { continue }
                sum += corr; pairs += 1
            }
        }
        return pairs > 0 ? sum / Double(pairs) : nil
    }

    nonisolated static let caveat =
        "EV uses an ESTIMATED win probability from conviction (not a real probability) and a −1R loss. It ranks payoff, it doesn't predict it — size with the cap and a stop."
}
