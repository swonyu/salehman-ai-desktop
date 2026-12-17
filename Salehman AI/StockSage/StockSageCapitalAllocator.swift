import Foundation

// MARK: - Capital allocator (half-Kelly, edge-weighted, heat-capped)

struct AllocatedPosition: Sendable, Equatable, Identifiable {
    let symbol: String
    let riskFraction: Double
    let shares: Int
    let dollarsAtRisk: Double
    let notional: Double
    let halfKelly: Double
    let evR: Double
    var id: String { symbol }
}

struct CapitalAllocation: Sendable, Equatable {
    let positions: [AllocatedPosition]
    let totalHeat: Double
    let requestedHeat: Double
    let scaleApplied: Double
    let account: Double
    let maxHeat: Double
    let caveat: String

    let fundableCandidateCount: Int
}

enum StockSageCapitalAllocator {
    nonisolated static let caveat = "Allocations are HALF-Kelly off ESTIMATED edges (conviction is not a probability); total open heat is hard-capped and whole shares floor each position, so realized heat stays ≤ the cap. Each line sizes the loss at its stop — a correlated gap can lose more."

    /// Deploy capital across the buy-family, positive-EV ideas: weight by half-Kelly (which
    /// already encodes the edge — bigger win·payoff ⇒ bigger fraction), scale uniformly so the
    /// summed risk fits `maxHeat`, then floor to whole shares. Empty plan on invalid inputs or
    /// when nothing is fundable.

    nonisolated static func allocate(ideas: [StockSageIdea], account: Double, maxHeat: Double = 0.08,
                                     calibration: StockSageConvictionCalibration? = nil,
                                     regime: MarketRegime? = nil,
                                     fxRatesToUSD: [String: Double] = [:]) -> CapitalAllocation {
        let cap = Swift.min(Swift.max(0, maxHeat), 1)
        func empty() -> CapitalAllocation {
            CapitalAllocation(positions: [], totalHeat: 0, requestedHeat: 0, scaleApplied: 1,
                              account: account, maxHeat: cap, caveat: caveat, fundableCandidateCount: 0)
        }
        guard account > 0, cap > 0 else { return empty() }

        struct Fundable { let symbol: String; let entry: Double; let stop: Double; let weight: Double; let halfKelly: Double; let evR: Double }
        var fundable: [Fundable] = []
        for idea in ideas {
            let a = idea.advice
            guard a.action == .buy || a.action == .strongBuy,
                  let stop = a.stopPrice, let target = a.targetPrice, idea.price > 0,
                  let ev = StockSageExpectedValue.ev(conviction: a.conviction, entry: idea.price, stop: stop, target: target, calibration: calibration),
                  ev.evR > 0 else { continue }

            let costs = StockSageNetEdge.defaultCosts(forSymbol: idea.symbol)
            guard let ne = StockSageNetEdge.evaluate(entry: idea.price, stop: stop, target: target,
                                                     spreadBps: costs.spreadBps, slippageBps: costs.slippageBps,
                                                     takerFeeBps: costs.takerFeeBps, winProb: ev.winProbEstimate),
                  ne.clearsCost(estWinProb: ev.winProbEstimate) else { continue }
            let k = StockSageKelly.compute(winRate: ev.winProbEstimate, payoffRatio: ev.rewardR, accountSize: account)

            guard k.suggestedFraction > 0 else { continue }

            var weight = regime.map { StockSageRegime.adjustedWeight(base: k.suggestedFraction, bias: $0.sizingBias, cap: StockSageKelly.maxFraction) } ?? k.suggestedFraction

            if let v = idea.realizedVol { weight /= StockSageExpectedValue.cryptoRiskScaler(annualizedVol: v) }

            if let mult = idea.volRegime?.sizingMultiplier { weight *= mult }
            guard weight > 0 else { continue }
            fundable.append(Fundable(symbol: idea.symbol, entry: idea.price, stop: stop,
                                     weight: weight, halfKelly: k.halfKelly, evR: ev.evR))
        }
        guard !fundable.isEmpty else { return empty() }

        let sparkBy = Dictionary(ideas.map { ($0.symbol, $0.spark) }, uniquingKeysWith: { a, _ in a })
        let rawWeights = fundable.map(\.weight)
        let fundReturns = fundable.map { StockSagePortfolioAnalytics.dailyReturns(sparkBy[$0.symbol] ?? []) }
        let adjWeights = StockSageCorrelationCluster.correlationAdjustedWeights(
            symbols: fundable.map(\.symbol), weights: rawWeights, returns: fundReturns)
        let deweightedForCorrelation = zip(rawWeights, adjWeights).contains { $0 - $1 > 1e-12 }
        if deweightedForCorrelation {
            fundable = zip(fundable, adjWeights).map { f, w in
                Fundable(symbol: f.symbol, entry: f.entry, stop: f.stop, weight: w, halfKelly: f.halfKelly, evR: f.evR)
            }
        }

        let requestedHeat = fundable.reduce(0) { $0 + $1.weight }
        let scaleApplied = requestedHeat > cap ? cap / requestedHeat : 1

        var positions: [AllocatedPosition] = []
        var usdAtRisk = 0.0
        for f in fundable {
            let scaled = f.weight * scaleApplied
            guard let ps = StockSagePositionSizer.size(account: account, riskFraction: scaled,
                                                       entry: f.entry, stop: f.stop,
                                                       symbol: f.symbol, fxRatesToUSD: fxRatesToUSD),
                  ps.shares > 0 else { continue }
            let rawUnit = StockSagePositionSizer.rawQuoteUnitToUSD(symbol: f.symbol, fxRatesToUSD: fxRatesToUSD) ?? 1
            usdAtRisk += ps.dollarsAtRisk * rawUnit
            positions.append(AllocatedPosition(symbol: f.symbol, riskFraction: scaled, shares: ps.shares,
                                               dollarsAtRisk: ps.dollarsAtRisk, notional: ps.notional,
                                               halfKelly: f.halfKelly, evR: f.evR))
        }

        let totalHeat = usdAtRisk / account
        let sorted = positions.sorted(by: positionOrder)
        var finalCaveat = caveat
        if deweightedForCorrelation { finalCaveat += " A correlated cluster was de-weighted to count as ~one bet, not several." }
        if let regime, abs(regime.sizingBias - 1) > 0.01 {
            finalCaveat += String(format: " Sized ×%.2f for the %@ regime.", regime.sizingBias, regime.state.rawValue)
        }
        return CapitalAllocation(positions: sorted, totalHeat: totalHeat, requestedHeat: requestedHeat,
                                 scaleApplied: scaleApplied, account: account, maxHeat: cap, caveat: finalCaveat,
                                 fundableCandidateCount: fundable.count)
    }

    nonisolated static func positionOrder(_ a: AllocatedPosition, _ b: AllocatedPosition) -> Bool {
        if a.riskFraction != b.riskFraction { return a.riskFraction > b.riskFraction }
        if a.symbol != b.symbol { return a.symbol < b.symbol }
        if a.dollarsAtRisk != b.dollarsAtRisk { return a.dollarsAtRisk > b.dollarsAtRisk }
        return a.notional > b.notional
    }

    nonisolated static func suggestAdd(
        idea: StockSageIdea,
        openTrades: [(shares: Double, entry: Double, stop: Double)],
        holdings: [(symbol: String, returns: [Double])],
        candidateReturns: [Double],
        account: Double,
        maxHeat: Double = 0.10,
        correlationThreshold: Double = 0.80,
        calibration: StockSageConvictionCalibration? = nil
    ) -> AddSuggestion? {
        guard account > 0 else { return nil }
        let a = idea.advice
        guard let stop = a.stopPrice, let target = a.targetPrice, idea.price > 0,
              let ev = StockSageExpectedValue.ev(conviction: a.conviction, entry: idea.price, stop: stop,
                                                 target: target, calibration: calibration) else { return nil }

        let cap = Swift.min(Swift.max(0, maxHeat), 1)
        let heat = StockSagePortfolioHeat.compute(openTrades: openTrades, accountSize: account)
        let heatBefore = heat?.heatPct ?? 0
        let headroom = Swift.max(0, cap - heatBefore)
        let cluster = StockSageClusterCheck.check(candidate: idea.symbol, candidateReturns: candidateReturns,
                                                   holdings: holdings, threshold: correlationThreshold)

        func blocked(_ reason: String) -> AddSuggestion {
            AddSuggestion(symbol: idea.symbol, approved: false, riskFraction: 0, shares: 0, dollarsAtRisk: 0,
                         heatBefore: heatBefore, heatHeadroom: headroom,
                         nearestCorrelation: cluster?.nearest?.correlation, reason: reason, caveat: caveat)
        }

        if let cluster, cluster.isConcentrating { return blocked(cluster.note) }
        guard ev.evR > 0 else { return blocked("No positive edge for \(idea.symbol) at the current stop/target.") }

        let k = StockSageKelly.compute(winRate: ev.winProbEstimate, payoffRatio: ev.rewardR, accountSize: account)

        let suggested = Swift.min(k.suggestedFraction, headroom)
        guard suggested > 0,
              let ps = StockSagePositionSizer.size(account: account, riskFraction: suggested, entry: idea.price, stop: stop),
              ps.shares > 0 else {
            return blocked(headroom <= 0
                ? "No heat headroom left — the book is already at \(Int((heatBefore * 100).rounded()))% open risk."
                : "Position size rounds to zero shares at this account size.")
        }
        let reason = suggested < k.suggestedFraction
            ? "Capped by remaining heat headroom (\(Int((headroom * 100).rounded()))% left of the \(Int((cap * 100).rounded()))% cap)."
            : "Half-Kelly sized off the estimated edge (evR \(String(format: "%.2f", ev.evR)))."
        return AddSuggestion(symbol: idea.symbol, approved: true, riskFraction: suggested, shares: ps.shares,
                             dollarsAtRisk: ps.dollarsAtRisk, heatBefore: heatBefore, heatHeadroom: headroom,
                             nearestCorrelation: cluster?.nearest?.correlation, reason: reason, caveat: caveat)
    }

    nonisolated static func rebalanceToEdge(
        holdings: [(symbol: String, value: Double)],
        ideas: [StockSageIdea],
        band: Double = 0.03,
        maxHeat: Double = 0.10,
        correlationThreshold: Double = 0.80,
        calibration: StockSageConvictionCalibration? = nil
    ) -> EdgeRebalancePlan? {
        let heldSymbols = Set(holdings.filter { $0.value > 0 }.map { $0.symbol.uppercased() })
        let ideaBySymbol = Dictionary(ideas.map { ($0.symbol.uppercased(), $0) }, uniquingKeysWith: { a, _ in a })

        func rawWeight(_ idea: StockSageIdea) -> Double? {
            let a = idea.advice
            guard a.action == .buy || a.action == .strongBuy, idea.price > 0,
                  let ev = StockSageExpectedValue.ev(for: idea, calibration: calibration), ev.evR > 0 else { return nil }
            return ev.evR
        }

        let heldReturnSeries: [(symbol: String, returns: [Double])] = heldSymbols.sorted().compactMap { sym in
            guard let idea = ideaBySymbol[sym] else { return nil }
            let r = StockSagePortfolioAnalytics.dailyReturns(idea.spark)
            return r.count >= 2 ? (symbol: idea.symbol, returns: r) : nil
        }

        var heldWeights: [String: Double] = [:]
        var newWeights: [String: Double] = [:]
        var excludedSymbols: [String] = []
        var excludedNotes: [String] = []
        for idea in ideas {
            guard let w = rawWeight(idea) else { continue }
            if heldSymbols.contains(idea.symbol.uppercased()) {
                heldWeights[idea.symbol] = w
            } else {
                let candidateReturns = StockSagePortfolioAnalytics.dailyReturns(idea.spark)
                if let cluster = StockSageClusterCheck.check(candidate: idea.symbol, candidateReturns: candidateReturns,
                                                              holdings: heldReturnSeries, threshold: correlationThreshold),
                   cluster.isConcentrating {
                    excludedSymbols.append(idea.symbol)
                    excludedNotes.append(cluster.note)
                    continue
                }
                newWeights[idea.symbol] = w
            }
        }

        if newWeights.count >= 3 {
            let newSymbols = newWeights.keys.sorted()
            let newReturns = newSymbols.map { StockSagePortfolioAnalytics.dailyReturns(ideaBySymbol[$0.uppercased()]?.spark ?? []) }
            let adjusted = StockSageCorrelationCluster.correlationAdjustedWeights(
                symbols: newSymbols, weights: newSymbols.map { newWeights[$0]! }, returns: newReturns)
            for (symbol, weight) in zip(newSymbols, adjusted) { newWeights[symbol] = weight }
        }

        let heldRaw = heldWeights.values.reduce(0, +)
        let newRaw = newWeights.values.reduce(0, +)
        let cap = Swift.min(Swift.max(0, maxHeat), 1)
        var cappedNew = false
        if heldRaw > 0, newRaw > 0, cap < 1, newRaw / (heldRaw + newRaw) > cap {
            let scale = (cap / (1 - cap)) * heldRaw / newRaw
            newWeights = newWeights.mapValues { $0 * scale }
            cappedNew = true
        }

        var targets = heldWeights
        for (symbol, weight) in newWeights { targets[symbol] = weight }

        var concentrationCapped = false
        var concentrationUnavoidable = false
        let targetsSum = targets.values.reduce(0, +)
        if targetsSum > 0 {
            var shares = targets.mapValues { $0 / targetsSum }
            let posCap = StockSageKelly.maxFraction
            var anyOverCap = false
            for _ in 0..<shares.count {
                let overCap = shares.filter { $0.value > posCap }
                guard !overCap.isEmpty else { break }
                anyOverCap = true
                var excess = 0.0
                for (symbol, share) in overCap { excess += share - posCap; shares[symbol] = posCap }
                let underCapKeys = shares.keys.filter { shares[$0]! < posCap }
                let underCapTotal = underCapKeys.reduce(0) { $0 + shares[$1]! }
                guard underCapTotal > 0 else { break }
                for symbol in underCapKeys { shares[symbol]! += excess * (shares[symbol]! / underCapTotal) }
            }
            if anyOverCap {
                let redistributedSum = shares.values.reduce(0, +)
                if abs(redistributedSum - 1.0) < 1e-9 {
                    targets = shares
                    concentrationCapped = true
                } else {
                    concentrationUnavoidable = true
                }
            }
        }

        guard let plan = StockSageRebalance.plan(holdings: holdings, targets: targets, band: band) else { return nil }

        var note = "Targets are each name's positive, buy-family EV estimate (evR), normalized across the held book + new ideas — this chases EDGE, not equal risk. A held name with no current positive-EV idea is trimmed toward the exit. evR decays as price moves; these are reweight targets, not fills, and ignore spread/slippage/tax/min-lot."
        if cappedNew {
            note += String(format: " New-idea entries were capped at a combined %.0f%% of the reweighted book this pass to limit one-shot churn into unproven names.", cap * 100)
        }
        if concentrationCapped {
            note += String(format: " One or more targets were capped at %.0f%% of the book (the same per-position ceiling Kelly sizing uses elsewhere) and the excess redistributed.", StockSageKelly.maxFraction * 100)
        }
        if concentrationUnavoidable {
            note += String(format: " ⚠ CONCENTRATION WARNING: this book has too few fundable names to keep any single position under the usual %.0f%% ceiling — at least one target here exceeds it. Size cautiously; do not treat this as a diversified plan.", StockSageKelly.maxFraction * 100)
        }
        if !excludedNotes.isEmpty {
            note += " Excluded (correlation-blocked): " + excludedNotes.joined(separator: " ")
        }
        return EdgeRebalancePlan(plan: plan, excludedSymbols: excludedSymbols.sorted(), note: note)
    }
}

struct AddSuggestion: Sendable, Equatable {
    let symbol: String
    let approved: Bool
    let riskFraction: Double
    let shares: Int
    let dollarsAtRisk: Double
    let heatBefore: Double
    let heatHeadroom: Double
    let nearestCorrelation: Double?
    let reason: String
    let caveat: String
}

/// Result of `StockSageCapitalAllocator.rebalanceToEdge` — the underlying `RebalancePlan` (reused
/// verbatim, same `trades`/`isBalanced`) plus the transparency the edge-weighting adds: which
/// brand-new ideas were excluded for concentration, and why.
struct EdgeRebalancePlan: Sendable, Equatable {
    let plan: RebalancePlan
    let excludedSymbols: [String]
    let note: String
}
