import Foundation

// MARK: - Unified decision snapshot (Slice A)

struct StockSageDecisionSnapshot: Sendable, Equatable {
    enum RankReason: String, Sendable, Equatable {
        case lowConviction
        case belowNetCostFloor
        case earningsImminent
        case liquidityThin
        case costFails
        case regimeBanned
    }

    let idea: StockSageIdea

    let ev: ExpectedValue?
    let velocityGross: Double?
    let netEVR: Double?
    let netVelocity: Double?
    let netRR: Double?

    let calibrationMethod: StockSageConvictionCalibration.Method?
    let calibrationTitle: String
    let calibrationHelp: String
    let earningsFlag: StockSageExpectedValue.EarningsRankFlag
    let floorFlag: StockSageExpectedValue.NetCostFloorFlag
    let liquidityProfile: LiquidityProfile?

    let gate: TradeGateVerdict?
    let positionSize: PositionSize?

    let rankReasons: [RankReason]

    nonisolated var hasMeasuredCalibration: Bool {
        guard let m = calibrationMethod else { return false }
        return m == .isotonicWilson || m == .beta
    }

    var cardViewModel: IdeaCardViewModel {
        IdeaCardViewModel(
            symbol: idea.symbol,
            action: idea.advice.action.rawValue,
            evText: ev.map { String(format: "%+.2fR (gross)", $0.evR) },
            velocityText: velocityGross.map { String(format: "%+.3fR/day gross", $0) },
            netVelocityText: netVelocity.map { String(format: "%+.3fR/day net", $0) },
            gateBadge: gateBadge,
            earningsWarningBadge: earningsWarningBadge,
            floorWarningBadge: floorWarningBadge,
            hasEarningsWarning: hasEarningsWarning,
            hasFloorWarning: hasFloorWarning,
            warningBadges: warningBadges,
            calibrationTitle: calibrationTitle,
            calibrationHelp: calibrationHelp
        )
    }

    var detailViewModel: IdeaDetailViewModel {
        IdeaDetailViewModel(
            symbol: idea.symbol,
            action: idea.advice.action.rawValue,
            evText: ev.map { String(format: "%+.2fR (gross)", $0.evR) },
            velocityText: velocityGross.map { String(format: "%+.3fR/day gross", $0) },
            netVelocityText: netVelocity.map { String(format: "%+.3fR/day net", $0) },
            gateBadge: gateBadge,
            earningsWarningBadge: earningsWarningBadge,
            floorWarningBadge: floorWarningBadge,
            hasEarningsWarning: hasEarningsWarning,
            hasFloorWarning: hasFloorWarning,
            warningBadges: warningBadges,
            rankReasonCodes: rankReasons.map(\.rawValue),
            calibrationTitle: calibrationTitle,
            calibrationHelp: calibrationHelp
        )
    }

    private var earningsWarningBadge: String? {
        switch earningsFlag {
        case .demoted(let d): return "⚠︎ earnings ~\(d)d"
        case .approaching(let d): return "earnings ~\(d)d"
        case .clear, .unknown: return nil
        }
    }

    private var floorWarningBadge: String? {
        if case .belowFloor = floorFlag { return "below net-cost floor" }
        return nil
    }

    private var hasEarningsWarning: Bool {
        switch earningsFlag {
        case .demoted, .approaching: return true
        case .clear, .unknown: return false
        }
    }

    private var hasFloorWarning: Bool {
        floorFlag.isDeranked
    }

    private var gateBadge: String {
        guard let gate else { return "set risk %" }
        switch gate.decision {
        case .clear: return "CLEAR"
        case .caution: return "CAUTION"
        case .blocked: return "BLOCKED"
        }
    }

    private var warningBadges: [String] {
        var out: [String] = []
        if let earningsWarningBadge { out.append(earningsWarningBadge) }
        if let floorWarningBadge { out.append(floorWarningBadge) }

        if rankReasons.contains(.lowConviction) { out.append("low conviction") }
        if liquidityProfile?.tier == .thin { out.append("thin liquidity") }
        return out
    }
}

struct IdeaCardViewModel: Sendable, Equatable {
    let symbol: String
    let action: String
    let evText: String?
    let velocityText: String?
    let netVelocityText: String?
    let gateBadge: String
    let earningsWarningBadge: String?
    let floorWarningBadge: String?
    let hasEarningsWarning: Bool
    let hasFloorWarning: Bool
    let warningBadges: [String]
    let calibrationTitle: String
    let calibrationHelp: String
}

struct IdeaDetailViewModel: Sendable, Equatable {
    let symbol: String
    let action: String
    let evText: String?
    let velocityText: String?
    let netVelocityText: String?
    let gateBadge: String
    let earningsWarningBadge: String?
    let floorWarningBadge: String?
    let hasEarningsWarning: Bool
    let hasFloorWarning: Bool
    let warningBadges: [String]
    let rankReasonCodes: [String]
    let calibrationTitle: String
    let calibrationHelp: String
}

enum StockSageDecisionSnapshotBuilder {

    nonisolated static func build(
        idea: StockSageIdea,
        holds: VelocityHoldDays = .defaults,
        calibration: StockSageConvictionCalibration? = nil,
        earnings: [String: EarningsProximity] = [:],
        liquidity: [String: LiquidityProfile] = [:],
        account: Double? = nil,
        riskFraction: Double? = nil,
        regime: MarketRegime? = nil,
        maxRiskFraction: Double = 0.02,

        fxRatesToUSD: [String: Double] = [:]
    ) -> StockSageDecisionSnapshot {
        let ev = StockSageExpectedValue.ev(for: idea, calibration: calibration)
        let velocityGross = StockSageExpectedValue.velocity(for: idea, holds: holds, calibration: calibration)
        let netEVR = StockSageExpectedValue.netEVR(for: idea, calibration: calibration)
        let netVelocity = StockSageExpectedValue.netVelocity(for: idea, holds: holds, calibration: calibration)

        let netRR: Double? = {
            guard let stop = idea.advice.stopPrice, let target = idea.advice.targetPrice else { return nil }
            let (rate, days) = StockSageExpectedValue.financingCostInputs(for: idea)
            return StockSageNetEdge.netRR(symbol: idea.symbol, entry: idea.price, stop: stop, target: target,
                                          annualFinancingRate: rate, holdDays: days)
        }()

        let rrForGate: Double? = {
            if let netRR { return netRR }
            guard let stop = idea.advice.stopPrice, let target = idea.advice.targetPrice else { return nil }
            let risk = abs(idea.price - stop)
            guard risk > 0 else { return nil }
            return abs(target - idea.price) / risk
        }()

        let earningsFlag = StockSageExpectedValue.earningsRankFlag(for: idea, earnings: earnings)
        let floorFlag = StockSageExpectedValue.netCostFloorFlag(for: idea, holds: holds, calibration: calibration)
        let liq = liquidity[idea.symbol.uppercased()]

        let gate: TradeGateVerdict? = {
            guard let rf = riskFraction, rf > 0 else { return nil }
            return StockSageTradeGate.evaluate(
                hasStop: idea.advice.stopPrice != nil,
                rewardToRisk: rrForGate,
                riskFraction: rf,
                maxRiskFraction: maxRiskFraction,
                maxCorrelation: nil,
                daysToEarnings: earnings[idea.symbol.uppercased()]?.daysUntil,
                rrIsNet: netRR != nil
            )
        }()

        let size: PositionSize? = {
            guard let account, account > 0,
                  let rf = riskFraction, rf > 0,
                  let stop = idea.advice.stopPrice else { return nil }
            return StockSagePositionSizer.size(account: account, riskFraction: rf, entry: idea.price, stop: stop,
                                                symbol: idea.symbol, fxRatesToUSD: fxRatesToUSD)
        }()

        var reasons: [StockSageDecisionSnapshot.RankReason] = []
        if StockSageExpectedValue.isLowConviction(idea) { reasons.append(.lowConviction) }
        if floorFlag.isDeranked { reasons.append(.belowNetCostFloor) }
        if case .demoted = earningsFlag { reasons.append(.earningsImminent) }
        if liq?.tier == .thin { reasons.append(.liquidityThin) }

        let f2Notional: Double? = size.map { Double($0.shares) * idea.price }
        if !clearsCostAfterFrictions(idea, calibration: calibration, orderNotional: f2Notional) { reasons.append(.costFails) }
        if let regime {
            if bannedFromTopRank(idea: idea, regime: regime) { reasons.append(.regimeBanned) }
        }

        let calTitle = calibration?.chipTitle ?? "win% assumed"
        let calHelp = calibration?.chipHelp
            ?? "No fitted calibration yet; using the conservative assumed win-probability prior (not measured from outcomes)."

        return StockSageDecisionSnapshot(
            idea: idea,
            ev: ev,
            velocityGross: velocityGross,
            netEVR: netEVR,
            netVelocity: netVelocity,
            netRR: netRR,
            calibrationMethod: calibration?.method,
            calibrationTitle: calTitle,
            calibrationHelp: calHelp,
            earningsFlag: earningsFlag,
            floorFlag: floorFlag,
            liquidityProfile: liq,
            gate: gate,
            positionSize: size,
            rankReasons: reasons
        )
    }

    private nonisolated static func bannedFromTopRank(idea: StockSageIdea, regime: MarketRegime) -> Bool {
        switch regime.state {
        case .crisis, .trendingBear:
            return idea.advice.action == .buy || idea.advice.action == .strongBuy
        case .trendingBull:
            return idea.advice.action == .sell || idea.advice.action == .reduce
        case .ranging:
            return false
        }
    }

    private nonisolated static func clearsCostAfterFrictions(
        _ idea: StockSageIdea,
        calibration: StockSageConvictionCalibration?,
        orderNotional: Double? = nil
    ) -> Bool {
        guard let stop = idea.advice.stopPrice, let target = idea.advice.targetPrice else { return true }
        let costs = StockSageNetEdge.defaultCosts(forSymbol: idea.symbol)
        let (rate, days) = StockSageExpectedValue.financingCostInputs(for: idea)
        guard let ne = StockSageNetEdge.evaluate(entry: idea.price, stop: stop, target: target,
                                                 spreadBps: costs.spreadBps,
                                                 slippageBps: costs.slippageBps,
                                                 takerFeeBps: costs.takerFeeBps,
                                                 annualFinancingRate: rate,
                                                 holdDays: days,
                                                 perOrderMinimum: costs.perOrderMinimum,
                                                 orderNotional: orderNotional) else { return true }
        let p = StockSageExpectedValue.winProbEstimate(conviction: idea.advice.conviction, calibration: calibration)
        return ne.clearsCost(estWinProb: p)
    }
}
