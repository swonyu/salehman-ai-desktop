import Foundation

// MARK: - StockSageBacktester

/// One simulated trade.
struct BacktestTrade: Sendable, Equatable {
    enum Outcome: String, Sendable { case target, stop, openAtEnd, timeStop }
    let entryIndex: Int
    let exitIndex: Int
    let entry: Double
    let exit: Double
    /// Result in R-multiples: (exit − entry) ÷ (entry − stop). +2 = hit a 2:1 target.
    let r: Double
    let outcome: Outcome
    /// The advisor's conviction AT ENTRY — recorded so conviction can be CALIBRATED against the
    /// realized outcome (see StockSageConvictionCalibration). Defaulted so older constructions
    /// (tests) stay valid. `won` for calibration is `r > 0`.
    let conviction: Double

    nonisolated init(entryIndex: Int, exitIndex: Int, entry: Double, exit: Double,
                     r: Double, outcome: Outcome, conviction: Double = 0) {
        self.entryIndex = entryIndex; self.exitIndex = exitIndex
        self.entry = entry; self.exit = exit; self.r = r; self.outcome = outcome
        self.conviction = conviction
    }
}

/// Aggregate, honestly-framed backtest metrics.
struct BacktestResult: Sendable, Equatable {
    let trades: Int
    let wins: Int
    let winRate: Double
    let avgR: Double
    let totalR: Double
    let maxDrawdownR: Double
    let sharpe: Double
    let avgHoldBars: Double
    let avgWinR: Double
    let avgLossR: Double
    /// P(true per-trade Sharpe > 0), the Probabilistic Sharpe Ratio haircut for sample size + skew
    /// + fat tails. nil when there are too few trades (<4) or no dispersion to judge. A raw Sharpe
    /// from a short, skewed record overstates the edge; this says how likely it is actually positive.
    let probabilisticSharpe: Double?
    /// In-sample vs out-of-sample edge decay (overfit red-flag). nil for too few trades to split.
    let decay: WalkForwardDecay?

    let openAtEndCount: Int
    /// Most negative single-trade R (rs.min()) — the realized left-tail, for the trail-vs-fixed
    /// truncation display (quant_engine_II.md checklist #3). 0 when trades is empty (== .empty).
    let worstTradeR: Double

    let stdevR: Double

    /// Defaulted new fields so older constructions (empty, tests) stay valid.
    nonisolated init(trades: Int, wins: Int, winRate: Double, avgR: Double, totalR: Double,
                     maxDrawdownR: Double, sharpe: Double, avgHoldBars: Double,
                     avgWinR: Double = 0, avgLossR: Double = 0, probabilisticSharpe: Double? = nil,
                     decay: WalkForwardDecay? = nil, openAtEndCount: Int = 0,
                     worstTradeR: Double = 0, stdevR: Double = 0) {
        self.trades = trades; self.wins = wins; self.winRate = winRate; self.avgR = avgR
        self.totalR = totalR; self.maxDrawdownR = maxDrawdownR; self.sharpe = sharpe
        self.avgHoldBars = avgHoldBars; self.avgWinR = avgWinR; self.avgLossR = avgLossR
        self.probabilisticSharpe = probabilisticSharpe
        self.decay = decay; self.openAtEndCount = openAtEndCount
        self.worstTradeR = worstTradeR; self.stdevR = stdevR
    }

    /// Below this, the numbers are noise — the UI must say so.
    var isSignificant: Bool { trades >= 20 }

    /// t-statistic of the per-trade mean return = per-trade Sharpe × √trades. The honest
    /// significance gauge. 0 when <2 trades.
    var tStat: Double { trades >= 2 ? sharpe * Double(trades).squareRoot() : 0 }

    var clearsMultipleTestingBar: Bool { tStat > 3.0 }

    /// One honest line on statistical strength, for the UI.
    var significanceVerdict: String {
        if trades < 20 { return "Only \(trades) trades — not statistically meaningful yet." }
        if tStat > 3.0 { return String(format: "t = %.1f — clears the t>3 multiple-testing bar (necessary, not sufficient).", tStat) }
        if tStat > 2.0 { return String(format: "t = %.1f — significant at 2σ but BELOW the t>3 bar for a mined backtest; treat as unproven.", tStat) }
        return String(format: "t = %.1f — not significant; likely noise.", tStat)
    }

    nonisolated static let empty = BacktestResult(trades: 0, wins: 0, winRate: 0, avgR: 0,
                                                  totalR: 0, maxDrawdownR: 0, sharpe: 0, avgHoldBars: 0)
}

struct WalkForwardDecay: Sendable, Equatable {
    let isAvgR: Double
    let oosAvgR: Double
    let decayRatio: Double
    let oosTrades: Int
    let oosSignificant: Bool

    nonisolated var isRedFlag: Bool { oosSignificant && isAvgR > 0 && decayRatio < 0.5 }
}

extension StockSageBacktester {

    nonisolated static func walkForwardDecay(_ trades: [BacktestTrade],
                                             oosFraction: Double = 0.30) -> WalkForwardDecay {
        let n = trades.count
        guard n >= 2, oosFraction > 0, oosFraction < 1 else {
            return WalkForwardDecay(isAvgR: 0, oosAvgR: 0, decayRatio: 0, oosTrades: 0, oosSignificant: false)
        }
        let oosCount = Swift.max(1, Int((Double(n) * oosFraction).rounded()))
        let split = n - oosCount
        let isSlice = trades[0..<split], oosSlice = trades[split..<n]
        let isAvg = isSlice.isEmpty ? 0 : isSlice.map(\.r).reduce(0, +) / Double(isSlice.count)
        let oosAvg = oosSlice.isEmpty ? 0 : oosSlice.map(\.r).reduce(0, +) / Double(oosSlice.count)
        let ratio = isAvg > 0 ? oosAvg / isAvg : 0
        return WalkForwardDecay(isAvgR: isAvg, oosAvgR: oosAvg, decayRatio: ratio,
                                oosTrades: oosSlice.count, oosSignificant: oosSlice.count >= 20)
    }
}

enum ExitMode: Sendable, Equatable {
    case allAtTarget
    case timeStop(maxBars: Int)
    case chandelierTrail(atrMult: Double, period: Int)
    case scaleOutLadder(rungs: Int)
}

enum StockSageBacktester {

    nonisolated static func run(_ history: StockSagePriceHistory, warmup: Int = 200,
                                costs: StockSageNetEdge.CostAssumption? = nil,
                                exitMode: ExitMode = .allAtTarget,
                                benchmark: StockSagePriceHistory? = nil) -> BacktestResult {
        summarize(runTrades(history, warmup: warmup, costs: costs, exitMode: exitMode, benchmark: benchmark))
    }

    /// Both the aggregate result AND the raw trades from ONE simulation pass — so a caller that
    /// wants both (e.g. strategy stats + conviction calibration) doesn't run the sim twice.
    nonisolated static func runDetailed(_ history: StockSagePriceHistory, warmup: Int = 200,
                                        costs: StockSageNetEdge.CostAssumption? = nil,
                                        exitMode: ExitMode = .allAtTarget,
                                        benchmark: StockSagePriceHistory? = nil)
        -> (result: BacktestResult, trades: [BacktestTrade]) {
        let trades = runTrades(history, warmup: warmup, costs: costs, exitMode: exitMode, benchmark: benchmark)
        return (summarize(trades), trades)
    }

    /// The raw simulated trades (each carrying its entry `conviction`) — the training set for
    /// conviction calibration and for any per-trade analysis. `run` is exactly
    /// `summarize(runTrades(...))`, so the aggregate result is unchanged.
    nonisolated static func runTrades(_ history: StockSagePriceHistory, warmup: Int = 200,
                                      costs: StockSageNetEdge.CostAssumption? = nil,
                                      exitMode: ExitMode = .allAtTarget,
                                      benchmark: StockSagePriceHistory? = nil) -> [BacktestTrade] {
        let closes = history.closes, opens = history.opens, highs = history.highs, lows = history.lows
        let n = closes.count
        guard n > warmup + 5, opens.count == n, highs.count == n, lows.count == n else { return [] }

        let volumesAligned = history.volumes.count == n

        let benchDates = benchmark?.dates
        let benchCloses = benchmark?.closes
        let datesUsable = (benchDates?.count == benchCloses?.count) && history.dates.count == n
        var bj = -1

        var trades: [BacktestTrade] = []
        var i = warmup
        while i < n - 1 {

            let vol: [Double]? = volumesAligned ? Array(history.volumes[0...i]) : nil

            var benchPrefix: [Double]? = nil
            if datesUsable, let bd = benchDates, let bc = benchCloses {
                let d = history.dates[i]
                while bj + 1 < bd.count, bd[bj + 1] <= d { bj += 1 }
                if bj >= 0 { benchPrefix = Array(bc[0...bj]) }
            }

            let advice = StockSageAdvisor.advise(closes: Array(closes[0...i]),
                                                 highs: Array(highs[0...i]),
                                                 lows: Array(lows[0...i]),
                                                 volumes: vol,
                                                 benchmarkCloses: benchPrefix)
            guard advice.action == .buy || advice.action == .strongBuy,
                  let stop = advice.stopPrice else { i += 1; continue }

            let entryIdx = i + 1
            let entry = opens[entryIdx]
            let risk = entry - stop
            guard risk > 0 else { i += 1; continue }
            let target = entry + 2 * risk

            let (exitIdx, exitPrice, outcome) = simulateExit(
                entryIdx: entryIdx, stop: stop, target: target,
                opens: opens, highs: highs, lows: lows, closes: closes, n: n, mode: exitMode)

            let costPerShare = costs.map { Swift.max(0, $0.roundTripBps) / 10_000 * entry } ?? 0
            let r = (exitPrice - entry - costPerShare) / risk
            trades.append(BacktestTrade(entryIndex: entryIdx, exitIndex: exitIdx,
                                        entry: entry, exit: exitPrice, r: r, outcome: outcome,
                                        conviction: advice.conviction))
            i = exitIdx + 1
        }
        return trades
    }

    nonisolated static func simulateExit(entryIdx: Int, stop: Double, target: Double,
                                         opens: [Double], highs: [Double], lows: [Double], closes: [Double],
                                         n: Int, mode: ExitMode)
        -> (exitIdx: Int, exitPrice: Double, outcome: BacktestTrade.Outcome) {

        if case let .scaleOutLadder(rungs) = mode {
            let entry = opens[entryIdx]
            if entry > stop,
               let res = scaleOutLadderExit(entryIdx: entryIdx, entry: entry, stop: stop, target: target,
                                            opens: opens, highs: highs, lows: lows, closes: closes, n: n, rungs: rungs) {
                return (res.exitIdx, entry + res.blendedR * (entry - stop), res.outcome)
            }
        }

        var trail: [Double]? = nil
        if case let .chandelierTrail(atrMult, period) = mode {
            trail = trailLevels(highs: highs, lows: lows, closes: closes,
                                entryIndex: entryIdx, atrMult: atrMult, period: period)
        }
        var j = entryIdx
        while j < n {

            var effStop = stop
            if let trail, j > entryIdx + 1 {
                let pi = (j - 1) - (entryIdx + 1)
                if pi >= 0, pi < trail.count { effStop = Swift.max(stop, trail[pi]) }
            }
            if lows[j] <= effStop { return (j, Swift.min(effStop, opens[j]), .stop) }
            if highs[j] >= target { return (j, target, .target) }
            if case let .timeStop(maxBars) = mode, j - entryIdx >= maxBars {
                return (j, closes[j], .timeStop)
            }
            j += 1
        }
        return (n - 1, closes[n - 1], .openAtEnd)
    }

    /// Scale-out ladder exit for a LONG: bank an equal fraction at each `StockSagePartialLadder`
    /// rung as price reaches it, the remainder riding. Fills happen at the RESTING rung level
    /// even when a bar gaps through it (a gap can't pay you more than your limit). The stop
    /// applies to whatever is still open and WINS ties (checked before rungs). Returns the
    /// blended realized R across all chunks, the bar the position fully closes, and a
    /// representative outcome. nil if the ladder is degenerate. Realized R ≤ the ladder's
    /// theoretical blendedExitR — banking early can only lower it (equal only when every rung
    /// fills). `internal` so it's unit-tested directly.
    nonisolated static func scaleOutLadderExit(entryIdx: Int, entry: Double, stop: Double, target: Double,
                                               opens: [Double], highs: [Double], lows: [Double], closes: [Double],
                                               n: Int, rungs: Int)
        -> (exitIdx: Int, blendedR: Double, outcome: BacktestTrade.Outcome)? {
        guard entry > stop,
              let ladder = StockSagePartialLadder.levels(entry: entry, stop: stop, target: target, rungs: rungs)
        else { return nil }
        let risk = entry - stop
        var remaining = 1.0, realized = 0.0, nextRung = 0
        var j = entryIdx
        while j < n {

            if lows[j] <= stop {
                realized += remaining * (Swift.min(stop, opens[j]) - entry) / risk
                return (j, realized, .stop)
            }

            while nextRung < ladder.rungs.count, highs[j] >= ladder.rungs[nextRung].price {
                realized += ladder.rungs[nextRung].fraction * ladder.rungs[nextRung].rMultiple
                remaining -= ladder.rungs[nextRung].fraction
                nextRung += 1
            }
            if nextRung >= ladder.rungs.count { return (j, realized, .target) }
            j += 1
        }
        realized += remaining * (closes[n - 1] - entry) / risk
        return (n - 1, realized, .openAtEnd)
    }

    /// Ratcheting Chandelier trail for a LONG. For each bar AFTER entry, the raw stop is
    /// (highest high SINCE ENTRY) − atrMult·ATR(through that bar); the emitted level is then
    /// ratcheted so it can only RISE — the up-only discipline `StockSageTrailingStop.suggest`
    /// deliberately omits, and the single behavior that most removes blow-ups. Each level uses
    /// only data through its own bar (no look-ahead). Returns one level per post-entry bar
    /// (entryIndex+1 … last); empty when entry IS the last bar; nil on misaligned arrays, a bad
    /// index, or when ATR is NEVER computable for the whole post-entry range. ATR needs > period
    /// bars of history, so if entryIndex is early in the supplied window it may not be computable
    /// yet on the first few post-entry bars — those bars simply carry the sentinel (no ratchet
    /// yet, so `Swift.max(stop, level)` downstream falls back to the fixed stop) rather than
    /// aborting the whole trail; the ratchet picks up once ATR becomes computable. On a clean
    /// uptrend the final element equals `suggest(...).level` on the same window (consistency
    /// with the static engine).
    nonisolated static func trailLevels(highs: [Double], lows: [Double], closes: [Double],
                                        entryIndex: Int, atrMult: Double = 3, period: Int = 14) -> [Double]? {
        let n = closes.count
        guard highs.count == n, lows.count == n, n > 0,
              entryIndex >= 0, entryIndex < n, atrMult > 0 else { return nil }
        if entryIndex == n - 1 { return [] }
        var levels: [Double] = []
        var anchorHigh = highs[entryIndex]
        var ratchet = -Double.greatestFiniteMagnitude
        var atrEverComputed = false
        for b in (entryIndex + 1)..<n {
            anchorHigh = Swift.max(anchorHigh, highs[b])
            if let atr = StockSageIndicators.atr(highs: Array(highs[0...b]), lows: Array(lows[0...b]),
                                                 closes: Array(closes[0...b]), period: period) {
                ratchet = Swift.max(ratchet, anchorHigh - atrMult * atr)
                atrEverComputed = true
            }
            levels.append(ratchet)
        }
        return atrEverComputed ? levels : nil
    }

    /// Contiguous, NON-overlapping test windows that tile the post-warmup region [warmup, n).
    /// Pure index math (no data) so the partition itself is unit-tested. Empty if folds<1 or
    /// there are no post-warmup bars.
    nonisolated static func foldRanges(n: Int, warmup: Int, folds: Int) -> [Range<Int>] {
        guard folds > 0, n > warmup else { return [] }
        let testLen = n - warmup
        return (0..<folds).map { k in
            (warmup + k * testLen / folds) ..< (warmup + (k + 1) * testLen / folds)
        }
    }

    nonisolated static func walkForward(_ history: StockSagePriceHistory, warmup: Int = 200,
                                        folds: Int = 3) -> [BacktestResult] {
        let n = history.closes.count
        guard history.opens.count == n, history.highs.count == n, history.lows.count == n,
              history.dates.count == n, history.volumes.count == n else { return [] }
        return foldRanges(n: n, warmup: warmup, folds: folds).map { range in
            let sliceStart = range.lowerBound - warmup
            guard sliceStart >= 0 else { return .empty }
            return run(subHistory(history, from: sliceStart, to: range.upperBound), warmup: warmup)
        }
    }

    /// A contiguous [lo, hi) slice of a history across every parallel array.
    private nonisolated static func subHistory(_ h: StockSagePriceHistory, from lo: Int, to hi: Int)
        -> StockSagePriceHistory {
        StockSagePriceHistory(symbol: h.symbol,
                              dates: Array(h.dates[lo..<hi]), opens: Array(h.opens[lo..<hi]),
                              highs: Array(h.highs[lo..<hi]), lows: Array(h.lows[lo..<hi]),
                              closes: Array(h.closes[lo..<hi]), volumes: Array(h.volumes[lo..<hi]))
    }

    nonisolated static func summarize(_ trades: [BacktestTrade]) -> BacktestResult {
        guard !trades.isEmpty else { return .empty }
        let rs = trades.map(\.r)
        let winRs = rs.filter { $0 > 0 }
        let lossRs = rs.filter { $0 < 0 }
        let wins = winRs.count
        let totalR = rs.reduce(0, +)
        let avgR = totalR / Double(rs.count)
        let avgWinR = winRs.isEmpty ? 0 : winRs.reduce(0, +) / Double(winRs.count)
        let avgLossR = lossRs.isEmpty ? 0 : -lossRs.reduce(0, +) / Double(lossRs.count)

        var cum = 0.0, peak = 0.0, maxDD = 0.0
        for r in rs { cum += r; peak = Swift.max(peak, cum); maxDD = Swift.max(maxDD, peak - cum) }

        let sd: Double = {
            guard rs.count > 1 else { return 0 }
            let variance = rs.reduce(0) { $0 + ($1 - avgR) * ($1 - avgR) } / Double(rs.count - 1)
            return variance.squareRoot()
        }()
        let sharpe = sd > 0 ? avgR / sd : 0
        let avgHold = trades.map { Double($0.exitIndex - $0.entryIndex) }.reduce(0, +) / Double(trades.count)

        let psr: Double? = {
            guard sd > 0, let m = StockSageDeflatedSharpe.moments(rs) else { return nil }
            return StockSageDeflatedSharpe.probabilisticSharpe(observedSharpe: sharpe, nTrades: trades.count,
                                                               skew: m.skew, kurtosis: m.kurtosis)
        }()

        let decay = trades.count >= 8 ? walkForwardDecay(trades) : nil

        let openAtEnd = trades.filter { $0.outcome == .openAtEnd }.count
        return BacktestResult(trades: trades.count, wins: wins,
                              winRate: Double(wins) / Double(trades.count),
                              avgR: avgR, totalR: totalR, maxDrawdownR: maxDD,
                              sharpe: sharpe, avgHoldBars: avgHold,
                              avgWinR: avgWinR, avgLossR: avgLossR, probabilisticSharpe: psr,
                              decay: decay, openAtEndCount: openAtEnd,
                              worstTradeR: rs.min() ?? 0, stdevR: sd)
    }
}
