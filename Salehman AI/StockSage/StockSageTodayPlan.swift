import Foundation

// MARK: - Today's plan

enum StockSageTodayPlan {
    enum RankedMode: Sendable {
        case fastestCompounding
        case equityExecutableFirst
    }

    nonisolated static func build(idea: StockSageIdea, ev: ExpectedValue?,
                                  account: Double?, riskFraction: Double?,
                                  daysToEarnings: Int? = nil, isSample: Bool = false,
                                  positions: [PortfolioPosition] = [],
                                  priceAsOf: Date? = nil,
                                  fxRatesToUSD: [String: Double] = [:],

                                  analysisStale: Bool = false) -> String {
        let a = idea.advice
        let entry = idea.price
        let rf = Swift.max(0, riskFraction ?? 0)

        let resolvedNetRR: Double? = {
            guard let s = a.stopPrice, let t = a.targetPrice else { return nil }
            return StockSageNetEdge.netRR(symbol: idea.symbol, entry: entry, stop: s, target: t)
        }()
        let rr: Double? = {
            guard let s = a.stopPrice, let t = a.targetPrice else { return nil }
            let risk = abs(entry - s)
            guard risk > 0 else { return nil }
            let gross = abs(t - entry) / risk

            return resolvedNetRR ?? gross
        }()

        let gate: TradeGateVerdict? = {
            guard rf > 0 else { return nil }
            return StockSageTradeGate.evaluate(hasStop: a.stopPrice != nil, rewardToRisk: rr, riskFraction: rf,
                                               daysToEarnings: daysToEarnings, rrIsNet: resolvedNetRR != nil)
        }()

        if let gate, gate.decision == .blocked {
            let failLabels = gate.checks.filter { $0.level == .fail }.map(\.label)
            let warnLabels = gate.checks.filter { $0.level == .warn }.map(\.label)
            var blocked = "Copy plan skipped — \(idea.symbol) is currently BLOCKED by the pre-trade gate."
            if !failLabels.isEmpty { blocked += "\nFAIL: " + failLabels.joined(separator: "; ") }
            if !warnLabels.isEmpty { blocked += "\nWARN: " + warnLabels.joined(separator: "; ") }
            blocked += "\nNo order plan exported. Fix the gate failures, then copy again."
            if isSample {
                blocked = "⚠ SAMPLE DATA — illustrative prices, NOT live quotes. Re-price before any order.\n" + blocked
            }
            if let priceAsOf, StockSageScanChunking.utcDayKey(priceAsOf) != StockSageScanChunking.utcDayKey(Date()) {
                blocked = "⚠ PRICE NOT LIVE — as of \(fmtDate(priceAsOf)); re-price before any order.\n" + blocked
            }
            if analysisStale {
                blocked = "⚠ ANALYSIS OVER 4H OLD — re-scan before ordering.\n" + blocked
            }
            return blocked
        }

        var lines = ["Today's plan — estimates, not advice. Size with a stop; risk control > signal."]

        if isSample {
            lines.insert("⚠ SAMPLE DATA — illustrative prices, NOT live quotes. Re-price before any order.", at: 0)
        }

        if let priceAsOf, StockSageScanChunking.utcDayKey(priceAsOf) != StockSageScanChunking.utcDayKey(Date()) {
            lines.insert("⚠ PRICE NOT LIVE — as of \(fmtDate(priceAsOf)); re-price before any order.", at: 0)
        }

        if analysisStale {
            lines.insert("⚠ ANALYSIS OVER 4H OLD — re-scan before ordering.", at: 0)
        }
        var n = 1
        lines.append("\(n). Best bet: \(idea.symbol) (\(a.action.rawValue))"
            + (ev.map { String(format: " — est. EV %+.2fR (gross)", $0.evR) } ?? "")); n += 1

        if let gate {
            let gateExtra = (gate.fails > 0 || gate.warns > 0) ? " (\(gate.fails) fail, \(gate.warns) warn)" : ""
            lines.append("\(n). Gate: \(gate.decision.rawValue)\(gateExtra)")
        } else {
            lines.append("\(n). Pre-trade gate: not evaluated — enter risk % to see the verdict.")
        }
        n += 1

        if let s = a.stopPrice {
            var size = ""
            if let acct = account, acct > 0, rf > 0,
               let ps = StockSagePositionSizer.size(account: acct, riskFraction: rf, entry: entry, stop: s,
                                                    symbol: idea.symbol, fxRatesToUSD: fxRatesToUSD) {

                size = " — \(ps.shares) shares \(StockSageCurrency.approxAmount(ps.dollarsAtRisk, symbol: idea.symbol)) at risk (\(Int(ps.pctOfAccount.rounded()))% of acct)"

                if ps.shares == 0 { size += " — below the 1-share minimum at your account size" }
            }

            if let held = StockSagePortfolio.holding(for: idea.symbol, in: positions) {
                size += " | holds \(numShares(held.shares)) sh"
            }
            lines.append("\(n). Entry ~\(fmt(entry)), stop \(fmt(s))"
                + (a.targetPrice.map { ", target \(fmt($0))" } ?? "") + size); n += 1
        } else {
            lines.append("\(n). No stop defined — DO NOT enter until you set one (risk is undefined)."); n += 1
        }

        lines.append("\(n). Rule: risk small per trade, always a stop, never chase. The gate and EV are estimates, not a forecast.")
        return lines.joined(separator: "\n")
    }

    // MARK: - Ranked action list (FASTMONEY_BACKLOG #4)

    nonisolated static func rankedActions(_ ideas: [StockSageIdea], account: Double?, riskFraction: Double?,
                                         holds: VelocityHoldDays = .defaults,
                                         calibration: StockSageConvictionCalibration? = nil,
                                         marketRegime: MarketRegime? = nil,
                                         earnings: [String: EarningsProximity] = [:],
                                         liquidity: [String: LiquidityProfile] = [:],
                                         positions: [PortfolioPosition] = [],
                                         journalTrades: [TradeRecord] = [],
                                         mode: RankedMode = .fastestCompounding,
                                         max: Int = 3,
                                         fxRatesToUSD: [String: Double] = [:]) -> [TodayActionPlan] {
        let rf = Swift.max(0, riskFraction ?? 0)
        let maxCount = Swift.max(0, max)
        let lane = StockSageExpectedValue.fastLane(ideas, holds: holds, calibration: calibration, earnings: earnings, liquidity: liquidity)
        let laneInputs: [StockSageIdea] = {
            if case .fastestCompounding = mode { return Array(lane.prefix(maxCount)) }
            return lane
        }()
        let holdingsBySymbol = StockSagePortfolio.holdingBySymbol(in: positions)
        let historyBySymbol = StockSageJournal.historyBySymbol(in: journalTrades)
        var out: [TodayActionPlan] = []
        for idea in laneInputs {

            guard let stop = idea.advice.stopPrice, let target = idea.advice.targetPrice,
                  let v = StockSageExpectedValue.velocity(for: idea, holds: holds, calibration: calibration)
            else { continue }
            let entry = idea.price
            let snap = StockSageDecisionSnapshotBuilder.build(
                idea: idea,
                holds: holds,
                calibration: calibration,
                earnings: earnings,
                liquidity: liquidity,
                account: account,
                riskFraction: riskFraction,
                fxRatesToUSD: fxRatesToUSD
            )
            var shares: Int? = nil
            var dollarsAtRisk: Double? = nil
            if rf > 0, let ps = snap.positionSize {
                shares = ps.shares
                dollarsAtRisk = ps.dollarsAtRisk
            }
            let scaledRiskFraction: Double? = rf > 0
                ? StockSageConvictionScaler.scaledRiskFraction(
                    base: rf,
                    conviction: idea.advice.conviction,
                    regimeBias: marketRegime?.sizingBias ?? 1.0)
                : nil

            let floorFlag = snap.floorFlag
            let lowConviction = snap.rankReasons.contains(.lowConviction)
            let heldShares = holdingsBySymbol[idea.symbol.uppercased()]?.shares
            let closedTradeCount = historyBySymbol[idea.symbol.uppercased()]?.count
            let daysToEarnings = earnings[idea.symbol.uppercased()]?.daysUntil
            let netV = StockSageExpectedValue.netVelocity(for: idea, holds: holds, calibration: calibration)
            out.append(TodayActionPlan(symbol: idea.symbol, velocity: v, netVelocityRank: netV, entry: entry, stop: stop, target: target,
                                       shares: shares, dollarsAtRisk: dollarsAtRisk, gate: snap.gate,
                                       isCrypto: idea.symbol.uppercased().hasSuffix("-USD"),
                                       netCostFloorFlag: floorFlag, isLowConviction: lowConviction,
                                       heldShares: heldShares, closedTradeCount: closedTradeCount,
                                       priceAsOf: idea.priceAsOf,
                                       action: idea.advice.action, regime: idea.advice.regime,
                                       daysToEarnings: daysToEarnings,
                                       scaledRiskFraction: scaledRiskFraction,
                                       regimeBias: marketRegime?.sizingBias))
        }
        if case .equityExecutableFirst = mode {
            out.sort { a, b in
                let aKey = executablePriorityKey(for: a)
                let bKey = executablePriorityKey(for: b)
                if aKey != bKey { return aKey < bKey }
                return a.symbol < b.symbol
            }
            if out.count > maxCount { return Array(out.prefix(maxCount)) }
        }
        return out
    }

    private nonisolated static func executablePriorityKey(for plan: TodayActionPlan)
    -> (Int, Int, Int, Int, Int, Double) {
        let equityBucket = plan.isCrypto ? 1 : 0
        let gateBucket: Int = {
            switch plan.gate?.decision {
            case .clear: return 0
            case .caution: return 1
            case nil: return 2
            case .blocked: return 3
            }
        }()
        let floorBucket = plan.netCostFloorFlag.isDeranked ? 1 : 0
        let convictionBucket = plan.isLowConviction ? 1 : 0
        let earningsBucket: Int = {
            guard let days = plan.daysToEarnings else { return 0 }
            return days <= 3 ? 1 : 0
        }()

        return (equityBucket, gateBucket, floorBucket, convictionBucket, earningsBucket, -(plan.netVelocityRank ?? plan.velocity))
    }

    nonisolated static func copyAllText(_ plans: [TodayActionPlan], isSample: Bool = false,
                                        mode: RankedMode = .fastestCompounding) -> String {
        let orderDesc: String = {
            switch mode {
            case .fastestCompounding:    return "by velocity (EV/day)"
            case .equityExecutableFirst: return "executable equities first (equity before 24/7 crypto, gate-clear before blocked), then fastest net EV/day (est. costs deducted; gross when net is unavailable)"
            }
        }()
        var lines = ["Today's ranked actions — top \(plans.count), \(orderDesc). Estimates, not advice; a per-trade risk cap always applies."]
        if isSample {
            lines.insert("⚠ SAMPLE DATA — illustrative prices, NOT live quotes. Re-price before any order.", at: 0)
        }
        for (i, p) in plans.enumerated() {
            var line = "#\(i + 1). \(p.symbol)\(p.isCrypto ? " (24/7 crypto)" : "")"
                + " — \(String(format: "%+.3fR/day gross", p.velocity))"
                + " | entry \(fmt(p.entry)) stop \(fmt(p.stop)) target \(fmt(p.target))"
            if let sh = p.shares, let dr = p.dollarsAtRisk {
                line += " | \(sh) sh (\(StockSageCurrency.approxAmount(dr, symbol: p.symbol)) at risk)"

                if sh == 0 { line += " — below the 1-share minimum at your account size" }
            }

            if let priceAsOf = p.priceAsOf,
               StockSageScanChunking.utcDayKey(priceAsOf) != StockSageScanChunking.utcDayKey(Date()) {
                line += " | ⚠ PRICE NOT LIVE — as of \(fmtDate(priceAsOf))"
            }

            if let scaled = p.scaledRiskFraction {
                let bias = p.regimeBias.map { String(format: " (regime ×%.2f)", $0) } ?? ""

                line += String(format: " | conviction-scaled risk %.2f%%%@ — scales size, not odds; sh count above uses the base risk%%", scaled * 100, bias)
            }

            if let held = p.heldShares { line += " | holds \(numShares(held)) sh" }

            if let gate = p.gate {
                line += " | \(gate.decision.rawValue)" + (gate.decision == .blocked ? " — DO NOT TRADE" : "")
            } else {
                line += " | Pre-trade gate: not evaluated — enter risk % to see the verdict."
            }
            if p.netCostFloorFlag.isDeranked { line += " | ⚠ below net-cost floor" }
            if p.isLowConviction { line += " | ⚠ low conviction" }
            lines.append(line)
        }
        lines.append("Rule: risk small per trade, always a stop, never chase. A blocked gate means don't take it, however good the velocity looks.")
        return lines.joined(separator: "\n")
    }

    /// ALERT-FMT-1: thin alias onto the single shared formatter (`StockSageCurrency.adaptivePrice`,
    /// pure, tested there) — keeps call sites below unchanged in shape.
    private nonisolated static func fmt(_ v: Double) -> String { StockSageCurrency.adaptivePrice(v) }

    private nonisolated static func fmtDate(_ d: Date) -> String { d.formatted(.relative(presentation: .named)) }

    /// Share-count formatter matching `MarketsView.numString` — %.0f, not `String(Int(d))`,
    /// because `Int(Double)` TRAPS past `Int.max` and a persisted pathological share count
    /// would crash on export the same way it would crash the board's own render.
    private nonisolated static func numShares(_ d: Double) -> String {
        d == d.rounded() ? String(format: "%.0f", d) : String(format: "%.2f", d)
    }
}

struct TodayActionPlan: Sendable, Equatable, Identifiable {
    let symbol: String
    let velocity: Double

    var netVelocityRank: Double? = nil
    let entry: Double
    let stop: Double
    let target: Double
    let shares: Int?
    let dollarsAtRisk: Double?

    let gate: TradeGateVerdict?
    let isCrypto: Bool

    var netCostFloorFlag: StockSageExpectedValue.NetCostFloorFlag = .clears
    /// Same low-conviction demotion the rank-key math already applies internally
    /// (`StockSageExpectedValue.isLowConviction`) — again demoted, not excluded, from `fastLane()`.
    var isLowConviction: Bool = false

    var heldShares: Double? = nil
    /// TODAY-PARITY: closed-trade count for this symbol from the journal
    /// (`StockSageJournal.historyBySymbol`) — same display-only awareness as `heldShares`.
    /// nil when `rankedActions` wasn't given `journalTrades`.
    var closedTradeCount: Int? = nil
    /// Round-H: the price bar's own date (`idea.priceAsOf`) carried through so `copyAllText`
    /// can flag a cache-stale price independent of `isSample` — same rationale as `build`'s
    /// `priceAsOf` param. nil ⇒ unknown, never a false warning.
    var priceAsOf: Date? = nil
    /// Execution-timing input carried from the ranked idea (display-only for recommendations).
    var action: TradeAdvice.Action = .hold
    /// Execution-timing input carried from the ranked idea (display-only for recommendations).
    var regime: TradeAdvice.Regime = .range
    /// Days until the next earnings event for this symbol, when available (display-only).
    var daysToEarnings: Int? = nil

    var scaledRiskFraction: Double? = nil
    /// Regime sizing bias used in scaled-risk computation (display-only). nil when no
    /// market regime is available.
    var regimeBias: Double? = nil
    nonisolated var id: String { symbol }
}
