import Foundation

// MARK: - Sharpe-max, de-correlated capital allocator (ALLOC_BACKLOG #6, "stretch")

struct AllocationOptimizerResult: Sendable, Equatable {
    let positions: [AllocatedPosition]
    let estPortfolioEVR: Double
    let estPortfolioVariance: Double
    let estPortfolioSharpe: Double?
    let converged: Bool
    let iterations: Int
    let bindingConstraints: [String]
    let note: String
}

enum StockSageAllocationOptimizer {
    nonisolated static let caveat =
        "A genuine numerical optimization (Frank-Wolfe, local optimum over the given constraints) " +
        "— not a closed-form formula. winProbEstimate is an ESTIMATE, and correlation/volatility are " +
        "BACKWARD-LOOKING (from recent history) and can shift fast, especially in a crash — exactly " +
        "when de-correlation matters most. Ignores spread/slippage/tax/min-lot. A local optimum, not " +
        "a global guarantee."

    nonisolated static func optimizeSharpeDeCorrelated(
        ideas: [StockSageIdea],
        account: Double,
        lambda: Double = 1.0,
        heatCap: Double = 0.08,
        maxIterations: Int = 100,
        convergenceTol: Double = 1e-6,
        calibration: StockSageConvictionCalibration? = nil
    ) -> AllocationOptimizerResult? {
        guard account > 0, account.isFinite, lambda > 0, lambda.isFinite,
              heatCap > 0, heatCap.isFinite, maxIterations > 0, convergenceTol > 0 else { return nil }
        let cap = Swift.min(1, heatCap)

        struct Fundable {
            let symbol: String
            let entry: Double
            let stop: Double
            let evR: Double
            let boxCap: Double
            let closes: [Double]
        }

        var fundable: [Fundable] = []
        for idea in ideas {
            guard idea.advice.action == .buy || idea.advice.action == .strongBuy,
                  let stop = idea.advice.stopPrice, let target = idea.advice.targetPrice,
                  idea.price > 0, stop > 0, stop != idea.price, target != idea.price,
                  let e = StockSageExpectedValue.ev(for: idea, calibration: calibration), e.evR > 0,
                  idea.spark.count >= 3 else { continue }
            let k = StockSageKelly.compute(winRate: e.winProbEstimate, payoffRatio: e.rewardR, accountSize: account)
            guard k.suggestedFraction > 0 else { continue }
            let boxCap = Swift.min(k.suggestedFraction, StockSageKelly.maxFraction)
            fundable.append(Fundable(symbol: idea.symbol, entry: idea.price, stop: stop,
                                     evR: e.evR, boxCap: boxCap, closes: idea.spark))
        }
        guard !fundable.isEmpty else { return nil }

        let n = fundable.count
        let mu = fundable.map(\.evR)
        let lo = [Double](repeating: 0, count: n)
        let hi = fundable.map(\.boxCap)

        let sigma: [Double] = fundable.map { f in
            let stopPct = abs(f.entry - f.stop) / f.entry
            guard stopPct > 0, let priceVol = StockSageIndicators.annualizedVolatility(f.closes),
                  priceVol.isFinite, priceVol > 0 else { return 0 }
            return priceVol / stopPct
        }
        let returns = fundable.map { StockSagePortfolioAnalytics.dailyReturns($0.closes) }
        let rho = StockSagePortfolioAnalytics.correlationMatrix(returns)
        var Sigma = [[Double]](repeating: [Double](repeating: 0, count: n), count: n)
        for i in 0..<n {
            for j in 0..<n {
                Sigma[i][j] = sigma[i] * sigma[j] * (i < rho.count && j < rho[i].count ? rho[i][j] : (i == j ? 1 : 0))
            }
        }

        func matvec(_ m: [[Double]], _ v: [Double]) -> [Double] {
            (0..<n).map { i in (0..<n).reduce(0.0) { $0 + m[i][$1] * v[$1] } }
        }
        func dot(_ a: [Double], _ b: [Double]) -> Double { zip(a, b).reduce(0) { $0 + $1.0 * $1.1 } }

        /// Linear oracle for `max grad's` over `{0 ≤ s_i ≤ hi_i, Σs ≤ cap}`: greedily fund the
        /// HIGHEST-gradient coordinates up to their own box cap, in order, until the shared budget
        /// runs out. Never funds a coordinate whose gradient is ≤ 0 (funding it can only hurt the
        /// linear objective). This closed form is exactly why Frank-Wolfe never needs a projection.
        func linearOracle(_ grad: [Double]) -> [Double] {
            var s = [Double](repeating: 0, count: n)
            var budget = cap
            for i in grad.indices.sorted(by: { grad[$0] > grad[$1] }) {
                guard grad[i] > 0, budget > 0 else { break }
                let take = Swift.min(hi[i], budget)
                s[i] = take
                budget -= take
            }
            return s
        }

        var w = linearOracle(mu)
        var converged = false
        var iterations = maxIterations
        for it in 1...maxIterations {
            let grad = zip(mu, matvec(Sigma, w)).map { $0 - 2 * lambda * $1 }
            let s = linearOracle(grad)
            let d = zip(s, w).map { $0 - $1 }
            let fwGap = dot(grad, d)
            if fwGap < convergenceTol {
                converged = true
                iterations = it
                break
            }
            let Sd = matvec(Sigma, d)
            let denom = 2 * lambda * dot(d, Sd)
            let gamma: Double = denom > 1e-18 ? Swift.max(0, Swift.min(1, dot(grad, d) / denom)) : 1.0
            w = zip(w, d).map { $0 + gamma * $1 }
            iterations = it
        }

        var positions: [AllocatedPosition] = []
        var bindingConstraints: [String] = []
        for (idx, f) in fundable.enumerated() {
            guard w[idx] > 1e-9 else { continue }
            guard let ps = StockSagePositionSizer.size(account: account, riskFraction: w[idx], entry: f.entry, stop: f.stop) else { continue }
            positions.append(AllocatedPosition(symbol: f.symbol, riskFraction: w[idx], shares: ps.shares,
                                               dollarsAtRisk: ps.dollarsAtRisk, notional: ps.notional,
                                               halfKelly: f.boxCap, evR: f.evR))
            if abs(w[idx] - hi[idx]) < 1e-6 { bindingConstraints.append(f.symbol) }
        }
        guard !positions.isEmpty else { return nil }

        let estEVR = dot(mu, w)
        let estVariance = dot(w, matvec(Sigma, w))
        let estSharpe: Double? = estVariance > 1e-12 ? estEVR / estVariance.squareRoot() : nil
        if abs(w.reduce(0, +) - cap) < 1e-6 { bindingConstraints.append("heat") }

        var note = "Frank-Wolfe local optimum over \(fundable.count) fundable idea(s), lambda=\(String(format: "%.2f", lambda)) (1.0 = today's half-Kelly risk appetite). "
        note += converged
            ? "Converged in \(iterations) iteration(s)."
            : "Did NOT fully converge within \(maxIterations) iteration(s) — treat as a reasonable but unrefined estimate."
        return AllocationOptimizerResult(positions: positions, estPortfolioEVR: estEVR, estPortfolioVariance: estVariance,
                                         estPortfolioSharpe: estSharpe, converged: converged, iterations: iterations,
                                         bindingConstraints: bindingConstraints.sorted(), note: note)
    }
}
