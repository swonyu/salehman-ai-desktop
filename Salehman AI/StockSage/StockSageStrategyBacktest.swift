import Foundation

// MARK: - Aggregate (strategy-wide) backtest

struct StrategyBacktest: Sendable, Equatable {
    let symbolsTested: Int
    let symbolsWithTrades: Int
    let symbolsProfitable: Int
    let totalTrades: Int
    let wins: Int
    let blendedWinRate: Double
    let avgR: Double
    let totalR: Double
    let worstDrawdownR: Double

    let pooledDrawdownR: Double
    /// Pooled per-trade t-statistic across ALL symbols' trades = (mean R ÷ stdev R) × √trades.
    /// 0 when unknown (<2 pooled trades or no dispersion). Honest significance gauge.
    let tStat: Double

    let momentCorrectedTStat: Double

    let deflatedSharpe: StockSageDeflatedSharpe.Result?
    /// Below this the aggregate is still noise.
    var isSignificant: Bool { totalTrades >= 100 }

    var clearsMultipleTestingBar: Bool { tStat > 3.0 }

    var passesHonestSignificance: Bool {
        isSignificant && clearsMultipleTestingBar && (momentCorrectedTStat <= 0 || momentCorrectedTStat > 3.0)
    }

    var deflatedSharpeShowsPass: Bool { (deflatedSharpe?.passes ?? false) && isSignificant }
    var significanceVerdict: String {
        if !isSignificant { return "Only \(totalTrades) trades — the aggregate isn't statistically meaningful yet." }
        let adjKnown = momentCorrectedTStat > 0

        let adjNote = (adjKnown && abs(momentCorrectedTStat - tStat) >= 0.3)
            ? String(format: " Skew/fat-tail-adjusted t ≈ %.1f.", momentCorrectedTStat) : ""
        if tStat > 3.0 {

            if adjKnown && momentCorrectedTStat <= 3.0 {
                return String(format: "t = %.1f clears t>3, but the skew/fat-tail-adjusted t ≈ %.1f does NOT — treat as unproven.", tStat, momentCorrectedTStat)
            }
            return String(format: "t = %.1f — clears the t>3 multiple-testing bar (necessary, not sufficient).", tStat) + adjNote
        }
        if tStat > 2.0 { return String(format: "t = %.1f — significant at 2σ but BELOW the t>3 bar; treat as unproven.", tStat) + adjNote }
        return String(format: "t = %.1f — not significant; likely noise.", tStat) + adjNote
    }
    let caveat: String

    nonisolated init(symbolsTested: Int, symbolsWithTrades: Int, symbolsProfitable: Int, totalTrades: Int,
                     wins: Int, blendedWinRate: Double, avgR: Double, totalR: Double, worstDrawdownR: Double,
                     pooledDrawdownR: Double = 0,
                     tStat: Double = 0, momentCorrectedTStat: Double = 0,
                     deflatedSharpe: StockSageDeflatedSharpe.Result? = nil, caveat: String) {
        self.symbolsTested = symbolsTested; self.symbolsWithTrades = symbolsWithTrades
        self.symbolsProfitable = symbolsProfitable; self.totalTrades = totalTrades; self.wins = wins
        self.blendedWinRate = blendedWinRate; self.avgR = avgR; self.totalR = totalR
        self.worstDrawdownR = worstDrawdownR; self.pooledDrawdownR = pooledDrawdownR; self.tStat = tStat
        self.momentCorrectedTStat = momentCorrectedTStat; self.deflatedSharpe = deflatedSharpe
        self.caveat = caveat
    }
}

enum StockSageStrategyBacktest {

    nonisolated static let sampleSymbols: [String] = [
        "AAPL", "MSFT", "NVDA", "AMZN", "GOOGL", "META", "TSLA", "JPM",
        "SHEL.L", "AZN.L", "SAP.DE", "MC.PA", "NESN.SW", "ASML.AS",
        "7203.T", "6758.T", "0700.HK", "RELIANCE.NS", "TCS.NS",
        "BHP.AX", "RY.TO", "2222.SR", "1120.SR", "005930.KS",
    ]

    nonisolated static func offlineCalibrationFit(histories: [String: StockSagePriceHistory],
                                                  benchmark: StockSagePriceHistory?) -> StockSageConvictionCalibration? {
        var trades: [BacktestTrade] = []
        var dates: [Date] = []
        for sym in sampleSymbols {
            guard let h = histories[sym.uppercased()], h.closes.count > 205 else { continue }
            let d = StockSageBacktester.runDetailed(h, costs: StockSageNetEdge.defaultCosts(forSymbol: sym), benchmark: benchmark)
            trades.append(contentsOf: d.trades)
            dates.append(contentsOf: d.trades.map { h.dates[$0.entryIndex] })
        }
        return StockSageConvictionCalibration.fit(fromBacktest: trades, dates: dates)
    }

    nonisolated static let estimatedStrategyTrials = 12

    nonisolated static let caveat = "Aggregate of the advisor's FIXED rules over ~5y of these names — backward-looking and small-sample-prone. SURVIVORSHIP-BIASED: the universe is only currently-listed names (delisted losers are absent), so the measured Sharpe is a CEILING, not an expectation. The Deflated Sharpe further discounts for ~\(estimatedStrategyTrials) estimated strategy variants tried (selection bias). Past performance is not future performance."

    /// `trades` (optional) are the POOLED per-trade records across all symbols — when supplied, the
    /// aggregate carries an honest pooled t-statistic, Deflated Sharpe, and pooled portfolio-proxy
    /// drawdown. Omit (default) → tStat 0, deflatedSharpe nil, pooledDrawdownR 0, behaviour unchanged.
    /// `tradeEntryDates` (optional) — when provided, must be 1:1 aligned with `trades`; the pooled
    /// equity curve is built in chronological entry-date order (stable tie-break by position). When
    /// omitted or misaligned, the received order is used (single-symbol callers are already entry-ordered).
    nonisolated static func aggregate(_ results: [BacktestResult], trades: [BacktestTrade] = [],
                                      tradeEntryDates: [Date] = []) -> StrategyBacktest {
        let withTrades = results.filter { $0.trades > 0 }
        let totalTrades = results.reduce(0) { $0 + $1.trades }
        let wins = results.reduce(0) { $0 + $1.wins }
        let totalR = results.reduce(0.0) { $0 + $1.totalR }
        let profitable = withTrades.filter { $0.totalR > 0 }.count
        let worstDD = results.map(\.maxDrawdownR).max() ?? 0

        let pooledDD: Double = {
            let rs = trades.map(\.r)
            guard !rs.isEmpty else { return 0 }
            let ordered: [Double]
            if tradeEntryDates.count == rs.count {
                ordered = zip(tradeEntryDates, rs)
                    .enumerated()
                    .sorted { lhs, rhs in
                        lhs.element.0 == rhs.element.0 ? lhs.offset < rhs.offset : lhs.element.0 < rhs.element.0
                    }
                    .map { $0.element.1 }
            } else {
                ordered = rs
            }
            var cum = 0.0, peak = 0.0, maxDD = 0.0
            for r in ordered { cum += r; peak = Swift.max(peak, cum); maxDD = Swift.max(maxDD, peak - cum) }
            return maxDD
        }()

        let rs = trades.map(\.r)
        let tStat: Double = {
            guard rs.count >= 2 else { return 0 }
            let mean = rs.reduce(0, +) / Double(rs.count)
            let variance = rs.reduce(0.0) { $0 + ($1 - mean) * ($1 - mean) } / Double(rs.count - 1)
            let sd = variance.squareRoot()
            return sd > 0 ? (mean / sd) * Double(rs.count).squareRoot() : 0
        }()

        let momentCorrectedTStat: Double = {
            guard rs.count >= 4, let m = StockSageDeflatedSharpe.moments(rs) else { return 0 }
            let mean = rs.reduce(0, +) / Double(rs.count)
            let variance = rs.reduce(0.0) { $0 + ($1 - mean) * ($1 - mean) } / Double(rs.count - 1)
            let sd = variance.squareRoot()
            guard sd > 0 else { return 0 }
            let sr = mean / sd
            let denom = Swift.max(1e-12, 1 - m.skew*sr + ((m.kurtosis - 1)/4)*sr*sr).squareRoot()
            return sr * Double(rs.count - 1).squareRoot() / denom
        }()

        let deflatedSharpe: StockSageDeflatedSharpe.Result? = {
            guard rs.count >= 4, let m = StockSageDeflatedSharpe.moments(rs) else { return nil }
            let mean = rs.reduce(0, +) / Double(rs.count)
            let variance = rs.reduce(0.0) { $0 + ($1 - mean) * ($1 - mean) } / Double(rs.count - 1)
            let sd = variance.squareRoot()
            guard sd > 0 else { return nil }
            let pooledSharpe = mean / sd

            let symbolSharpes = results.map(\.sharpe)
            let symMean = symbolSharpes.reduce(0, +) / Double(symbolSharpes.count)
            let varTrial = symbolSharpes.reduce(0.0) { $0 + ($1 - symMean) * ($1 - symMean) } / Double(Swift.max(1, symbolSharpes.count - 1))
            return StockSageDeflatedSharpe.deflated(observedSharpe: pooledSharpe, nTrades: rs.count,
                                                    skew: m.skew, kurtosis: m.kurtosis,
                                                    trials: estimatedStrategyTrials,
                                                    varTrialSharpe: varTrial)
        }()
        return StrategyBacktest(
            symbolsTested: results.count,
            symbolsWithTrades: withTrades.count,
            symbolsProfitable: profitable,
            totalTrades: totalTrades,
            wins: wins,
            blendedWinRate: totalTrades > 0 ? Double(wins) / Double(totalTrades) : 0,
            avgR: totalTrades > 0 ? totalR / Double(totalTrades) : 0,
            totalR: totalR,
            worstDrawdownR: worstDD,
            pooledDrawdownR: pooledDD,
            tStat: tStat,
            momentCorrectedTStat: momentCorrectedTStat,
            deflatedSharpe: deflatedSharpe,
            caveat: caveat)
    }
}
