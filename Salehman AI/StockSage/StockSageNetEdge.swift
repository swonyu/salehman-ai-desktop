import Foundation

// MARK: - Cost-aware R:R (net edge after frictions)

struct NetEdge: Sendable, Equatable {
    let grossRR: Double
    let netRR: Double
    let costPerShare: Double
    let costAsPctOfReward: Double
    let netExpectancyR: Double?
    /// The win rate you must BEAT to be positive-EV AFTER costs: p* = 1/(1+netRR). It turns
    /// the cost model into a single falsifiable bar — if your honest hit rate is below this,
    /// the setup loses money no matter how good the gross R:R looks. nil when netRR ≤ 0 (no
    /// win rate profits — costs exceed the target).
    let breakEvenWinRate: Double?
    let verdict: String
    nonisolated var costErodesEdge: Bool { netRR < 1 || costAsPctOfReward > 0.33 }
    /// Does an estimated win probability clear the after-cost break-even bar? Strictly beats
    /// it; false when the setup is unprofitable at any win rate (breakEvenWinRate nil).
    nonisolated func clearsCost(estWinProb: Double) -> Bool {
        guard let p = breakEvenWinRate else { return false }
        return estWinProb > p
    }
}

enum StockSageNetEdge {
    /// A LABELED, asset-class default cost assumption — crypto and thin foreign listings
    /// carry far wider spreads than US large-caps or FX majors. Estimates, not quotes.
    struct CostAssumption: Sendable, Equatable {
        let spreadBps: Double
        let slippageBps: Double
        let assetClass: String

        let takerFeeBps: Double

        let perOrderMinimum: Double
        nonisolated var roundTripBps: Double { spreadBps + slippageBps + takerFeeBps }
        nonisolated init(spreadBps: Double, slippageBps: Double, assetClass: String,
                         takerFeeBps: Double = 0, perOrderMinimum: Double = 0) {
            self.spreadBps = spreadBps; self.slippageBps = slippageBps
            self.assetClass = assetClass; self.takerFeeBps = takerFeeBps
            self.perOrderMinimum = perOrderMinimum
        }
    }

    private nonisolated static let emSuffixes: [String] = [".NS", ".BO", ".SS", ".SA", ".MX", ".AE", ".QA", ".CA", ".JO"]

    /// Pick a sensible round-trip cost estimate from the symbol's asset class (suffix).
    /// Crypto widest, FX majors tightest; foreign single-listings wider than US large-caps.
    nonisolated static func defaultCosts(forSymbol symbol: String) -> CostAssumption {
        let s = symbol.uppercased()
        if s.hasSuffix("-USD") { return CostAssumption(spreadBps: 30, slippageBps: 20, assetClass: "crypto", takerFeeBps: 20) }
        if s.hasSuffix("=X")   { return CostAssumption(spreadBps: 4,  slippageBps: 3,  assetClass: "FX") }
        if s.hasPrefix("^")    { return CostAssumption(spreadBps: 5,  slippageBps: 3,  assetClass: "index") }
        if s.hasSuffix(".SR")  {

            return CostAssumption(spreadBps: 20, slippageBps: 10, assetClass: "intl (Tadawul)", takerFeeBps: 30, perOrderMinimum: 1.30)
        }
        if emSuffixes.contains(where: s.hasSuffix) {

            return CostAssumption(spreadBps: 20, slippageBps: 10, assetClass: "intl (EM)", takerFeeBps: 30, perOrderMinimum: 1.30)
        }
        if s.contains(".")     { return CostAssumption(spreadBps: 20, slippageBps: 10, assetClass: "intl", perOrderMinimum: 1.30) }
        return CostAssumption(spreadBps: 8, slippageBps: 5, assetClass: "US large-cap")
    }

    nonisolated static func netRR(symbol: String, entry: Double, stop: Double, target: Double,
                                  annualFinancingRate: Double = 0, holdDays: Double = 0,
                                  winProb: Double? = nil) -> Double? {
        let c = defaultCosts(forSymbol: symbol)
        return evaluate(entry: entry, stop: stop, target: target,
                        spreadBps: c.spreadBps, slippageBps: c.slippageBps,
                        takerFeeBps: c.takerFeeBps,
                        annualFinancingRate: annualFinancingRate, holdDays: holdDays,
                        winProb: winProb)?.netRR
    }

    nonisolated static let defaultShortBorrowRate = 0.03

    nonisolated static func evaluate(entry: Double, stop: Double, target: Double,
                                     spreadBps: Double = 0, slippageBps: Double = 0,
                                     commissionPerShare: Double = 0, takerFeeBps: Double = 0,
                                     annualFinancingRate: Double = 0, holdDays: Double = 0,
                                     winProb: Double? = nil,
                                     perOrderMinimum: Double = 0, orderNotional: Double? = nil) -> NetEdge? {
        let grossReward = abs(target - entry)
        let grossRisk = abs(entry - stop)
        guard grossReward > 0, grossRisk > 0, entry > 0 else { return nil }

        let financingCost = entry * Swift.max(0, annualFinancingRate) * Swift.max(0, holdDays) / 365

        let effectiveCommission: Double = {
            let base = Swift.max(0, commissionPerShare)
            guard perOrderMinimum > 0, let notional = orderNotional, notional > 0 else { return base }
            let shares = notional / entry
            guard shares.isFinite, shares > 0 else { return base }
            return Swift.max(base, 2 * perOrderMinimum / shares)
        }()
        let cost = Swift.max(0, spreadBps + slippageBps + takerFeeBps) / 10_000 * entry
            + effectiveCommission + financingCost
        let grossRR = grossReward / grossRisk

        let cappedGrossReward = Swift.min(grossRR, 50) * grossRisk
        let netReward = cappedGrossReward - cost
        let netRisk = grossRisk + cost
        let netRR = netReward / netRisk
        let costPct = cost / grossReward

        let netExpR: Double? = winProb.map { p in
            let pp = Swift.min(1, Swift.max(0, p))
            return (pp * netReward - (1 - pp) * netRisk) / grossRisk
        }

        let verdict: String
        if netRR <= 0 { verdict = "Costs exceed the target — don't take this." }
        else if netRR < 1 { verdict = "After costs R:R < 1 — skip." }
        else if costPct > 0.33 { verdict = "Costs eat \(Int((costPct * 100).rounded()))% of the target — thin." }
        else { verdict = "Costs take \(Int((costPct * 100).rounded()))% of the target — acceptable." }

        let breakEven: Double? = netRR > 0 ? 1 / (1 + netRR) : nil

        return NetEdge(grossRR: grossRR, netRR: netRR, costPerShare: cost,
                       costAsPctOfReward: costPct, netExpectancyR: netExpR,
                       breakEvenWinRate: breakEven, verdict: verdict)
    }
}

// MARK: - Tier-aware crypto round-trip cost estimate (CRYPTO_RISK #1)

extension StockSageNetEdge {
    enum CryptoLiquidityTier: String, Sendable, CaseIterable {
        case majorBTCETH, large, mid, thin
    }

    struct CryptoCostEstimate: Sendable, Equatable {
        let tier: CryptoLiquidityTier
        let halfSpreadBps: Double
        let slippageBps: Double
        let takerFeeBpsPerSide: Double
        let estimateLowBps: Double
        let estimateHighBps: Double
        let assetClass: String
        let isEstimate: Bool
        nonisolated var roundTripBps: Double { 2 * halfSpreadBps + slippageBps + 2 * takerFeeBpsPerSide }
        nonisolated var disclaimer: String { "ESTIMATE only — your venue/tier/size differ; not a quote and not a promise." }

        nonisolated var asCostAssumption: CostAssumption {
            CostAssumption(spreadBps: 2 * halfSpreadBps, slippageBps: slippageBps,
                           assetClass: assetClass, takerFeeBps: 2 * takerFeeBpsPerSide)
        }
    }

    /// Liquidity tier from the symbol + (optional) average daily dollar volume. Honesty floor:
    /// an UNKNOWN alt (advDollar nil) is `.mid`, never assumed deep. Reuses the liquidity
    /// engine's existing floors (thinBelow 2M / deepAbove 50M) — no new magic numbers.
    nonisolated static func cryptoTier(forSymbol symbol: String, advDollar: Double?) -> CryptoLiquidityTier {
        let s = symbol.uppercased()
        if s == "BTC-USD" || s == "ETH-USD" { return .majorBTCETH }
        guard let adv = advDollar else { return .mid }
        if adv < StockSageLiquidity.thinBelow { return .thin }
        if adv >= StockSageLiquidity.deepAbove { return .large }
        return .mid
    }

    nonisolated static func cryptoCosts(forSymbol symbol: String, advDollar: Double?) -> CryptoCostEstimate {
        switch cryptoTier(forSymbol: symbol, advDollar: advDollar) {
        case .majorBTCETH:
            return CryptoCostEstimate(tier: .majorBTCETH, halfSpreadBps: 2, slippageBps: 5.5,
                                      takerFeeBpsPerSide: 14, estimateLowBps: 21, estimateHighBps: 54,
                                      assetClass: "crypto", isEstimate: true)
        case .large:
            return CryptoCostEstimate(tier: .large, halfSpreadBps: 5.5, slippageBps: 14,
                                      takerFeeBpsPerSide: 17.5, estimateLowBps: 34, estimateHighBps: 86,
                                      assetClass: "crypto", isEstimate: true)
        case .mid:
            return CryptoCostEstimate(tier: .mid, halfSpreadBps: 17.5, slippageBps: 40,
                                      takerFeeBpsPerSide: 25, estimateLowBps: 70, estimateHighBps: 180,
                                      assetClass: "crypto", isEstimate: true)
        case .thin:
            return CryptoCostEstimate(tier: .thin, halfSpreadBps: 55, slippageBps: 130,
                                      takerFeeBpsPerSide: 30, estimateLowBps: 160, estimateHighBps: 440,
                                      assetClass: "crypto", isEstimate: true)
        }
    }

    nonisolated static func costsDisplayLabel(forSymbol symbol: String, advDollar: Double?) -> String {
        let costs = defaultCosts(forSymbol: symbol)
        guard costs.assetClass == "crypto" else {
            return "~\(Int(costs.roundTripBps))bps est. \(costs.assetClass)"
        }
        let band = cryptoCosts(forSymbol: symbol, advDollar: advDollar)
        return "~\(Int(band.estimateLowBps))–\(Int(band.estimateHighBps))bps est. crypto"
    }

    nonisolated static func costsDisplayNote(forSymbol symbol: String, advDollar: Double?) -> String {
        let costs = defaultCosts(forSymbol: symbol)
        guard costs.assetClass == "crypto" else { return "" }
        let band = cryptoCosts(forSymbol: symbol, advDollar: advDollar)
        guard band.estimateLowBps > costs.roundTripBps else { return "" }
        return " — net below is priced at the ~\(Int(costs.roundTripBps))bps floor, so it is OPTIMISTIC vs this band; your real thin-alt cost is higher"
    }

    /// Standalone-sentence form of `costsDisplayNote` for the itemized ledger (a full caption row,
    /// not an inline suffix). nil (no row) unless the crypto band's low exceeds the flat priced cost.
    nonisolated static func costsOptimismSentence(forSymbol symbol: String, advDollar: Double?) -> String? {
        let costs = defaultCosts(forSymbol: symbol)
        guard costs.assetClass == "crypto" else { return nil }
        let band = cryptoCosts(forSymbol: symbol, advDollar: advDollar)
        guard band.estimateLowBps > costs.roundTripBps else { return nil }
        return "Net above is priced at the ~\(Int(costs.roundTripBps))bps crypto floor — OPTIMISTIC vs the ~\(Int(band.estimateLowBps))–\(Int(band.estimateHighBps))bps this thin alt really costs; your true net is lower."
    }
}
