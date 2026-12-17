import Testing
import Foundation
@testable import Salehman_AI

// MARK: - StockSagePaperTrader (pure forward paper-trading engine)

struct StockSagePaperTraderTests {

    private let costs = StockSageNetEdge.CostAssumption(spreadBps: 10, slippageBps: 0, assetClass: "test")

    private func d(_ day: Int) -> Date { Date(timeIntervalSince1970: Double(day) * 86_400) }

    private func advice(_ action: TradeAdvice.Action, stop: Double?, target: Double?,
                        conviction: Double = 0.7) -> TradeAdvice {
        TradeAdvice(action: action, conviction: conviction, regime: .bullTrend, rationale: [],
                    stopPrice: stop, targetPrice: target, suggestedWeight: 0.1, caveat: "")
    }
    private func idea(_ symbol: String, price: Double, _ action: TradeAdvice.Action,
                      stop: Double?, target: Double?, conviction: Double = 0.7) -> StockSageIdea {
        StockSageIdea(symbol: symbol, market: "US", price: price,
                      advice: advice(action, stop: stop, target: target, conviction: conviction),
                      spark: [price])
    }
    private func history(_ symbol: String, dates: [Date],
                         opens: [Double], highs: [Double], lows: [Double], closes: [Double]) -> StockSagePriceHistory {
        StockSagePriceHistory(symbol: symbol, dates: dates, opens: opens, highs: highs,
                              lows: lows, closes: closes, volumes: Array(repeating: 0, count: closes.count))
    }

    // MARK: open() gating

    @Test func openOnlyForLongActionableWithDefinedRisk() {

        let t = StockSagePaperTrader.open(from: idea("TST", price: 100, .buy, stop: 90, target: 120), at: d(0))
        #expect(t != nil)
        #expect(t?.side == .long)
        #expect(t?.entry == 100 && t?.stop == 90 && t?.target == 120)
        #expect(t?.conviction == 0.7)
        #expect(t?.isOpen == true)

        #expect(StockSagePaperTrader.open(from: idea("TST", price: 100, .strongBuy, stop: 90, target: 120), at: d(0)) != nil)

        for a in [TradeAdvice.Action.hold, .avoid, .reduce, .sell] {
            #expect(StockSagePaperTrader.open(from: idea("TST", price: 100, a, stop: 90, target: 120), at: d(0)) == nil)
        }

        #expect(StockSagePaperTrader.open(from: idea("TST", price: 100, .buy, stop: nil, target: 120), at: d(0)) == nil)
        #expect(StockSagePaperTrader.open(from: idea("TST", price: 100, .buy, stop: 90, target: nil), at: d(0)) == nil)

        #expect(StockSagePaperTrader.open(from: idea("TST", price: 90, .buy, stop: 90, target: 120), at: d(0)) == nil)
        #expect(StockSagePaperTrader.open(from: idea("TST", price: 85, .buy, stop: 90, target: 120), at: d(0)) == nil)
    }

    // MARK: markToMarket — target hit (net R)

    @Test func markToMarketClosesAtTargetNetOfCost() {

        let t = StockSagePaperTrader.open(from: idea("TST", price: 100, .buy, stop: 90, target: 120), at: d(0))!
        let h = history("TST",
                        dates: [d(0), d(1), d(2), d(3)],
                        opens:  [100, 100, 118, 121],
                        highs:  [100, 110, 125, 122],
                        lows:   [100,  95, 100, 118],
                        closes: [100, 108, 121, 120])
        let out = StockSagePaperTrader.markToMarket([t], history: h, costs: costs).first!
        #expect(out.isOpen == false)
        #expect(out.closedAt == d(2))
        #expect(abs((out.exitPrice ?? 0) - 119.90) < 1e-9)
        #expect(abs((out.realizedR ?? 0) - 1.99) < 1e-9)
    }

    // MARK: markToMarket — stop hit, gap-honest + net (worse than −1R)

    @Test func markToMarketClosesAtGapHonestStopNetOfCost() {

        let t = StockSagePaperTrader.open(from: idea("TST", price: 100, .buy, stop: 90, target: 120), at: d(0))!
        let h = history("TST",
                        dates: [d(0), d(1), d(2)],
                        opens:  [100, 88, 90],
                        highs:  [100, 92, 95],
                        lows:   [100, 85, 88],
                        closes: [100, 90, 92])
        let out = StockSagePaperTrader.markToMarket([t], history: h, costs: costs).first!
        #expect(out.isOpen == false)
        #expect(out.closedAt == d(1))
        #expect(abs((out.exitPrice ?? 0) - 87.90) < 1e-9)
        #expect(abs((out.realizedR ?? 0) - (-1.21)) < 1e-9)
    }

    // MARK: markToMarket — stop wins ties (pessimistic; never overstates)

    @Test func markToMarketStopWinsTiesWithinABar() {

        let t = StockSagePaperTrader.open(from: idea("TST", price: 100, .buy, stop: 90, target: 120), at: d(0))!
        let h = history("TST",
                        dates: [d(0), d(1)],
                        opens:  [100, 100],
                        highs:  [100, 125],
                        lows:   [100, 85],
                        closes: [100, 110])
        let out = StockSagePaperTrader.markToMarket([t], history: h, costs: costs).first!
        #expect(out.isOpen == false)
        #expect(abs((out.exitPrice ?? 0) - 89.90) < 1e-9)
        #expect(abs((out.realizedR ?? 0) - (-1.01)) < 1e-9)
    }

    // MARK: markToMarket — time-stop backstop

    @Test func markToMarketTimeStopsAtCloseNetOfCost() {

        let t = StockSagePaperTrader.open(from: idea("TST", price: 100, .buy, stop: 90, target: 120), at: d(0))!
        let h = history("TST",
                        dates: [d(0), d(1), d(2), d(3)],
                        opens:  [100, 101, 103, 104],
                        highs:  [100, 108, 110, 112],
                        lows:   [100,  96,  98,  99],
                        closes: [100, 105, 107, 105])
        let out = StockSagePaperTrader.markToMarket([t], history: h, costs: costs, maxHoldingBars: 2).first!
        #expect(out.isOpen == false)
        #expect(out.closedAt == d(3))
        #expect(abs((out.exitPrice ?? 0) - 104.90) < 1e-9)
        #expect(abs((out.realizedR ?? 0) - 0.49) < 1e-9)
    }

    // MARK: markToMarket — no new data / not-yet-resolved ⇒ stays open (nil = unknown)

    @Test func markToMarketStaysOpenWithoutNewBarsOrAResolution() {

        let tLast = StockSagePaperTrader.open(from: idea("TST", price: 100, .buy, stop: 90, target: 120), at: d(3))!
        let h = history("TST",
                        dates: [d(0), d(1), d(2), d(3)],
                        opens:  [100, 101, 103, 104],
                        highs:  [100, 108, 110, 112],
                        lows:   [100,  96,  98,  99],
                        closes: [100, 105, 107, 105])
        let outLast = StockSagePaperTrader.markToMarket([tLast], history: h, costs: costs).first!
        #expect(outLast.isOpen == true)
        #expect(outLast.exitPrice == nil)

        let tOpen = StockSagePaperTrader.open(from: idea("TST", price: 100, .buy, stop: 90, target: 120), at: d(0))!
        let outOpen = StockSagePaperTrader.markToMarket([tOpen], history: h, costs: costs, maxHoldingBars: 63).first!
        #expect(outOpen.isOpen == true)

        let other = history("XXX", dates: [d(0), d(1)], opens: [100, 88], highs: [100, 92],
                            lows: [100, 85], closes: [100, 90])
        #expect(StockSagePaperTrader.markToMarket([tOpen], history: other, costs: costs).first?.isOpen == true)
    }

    // MARK: BACKTEST PARITY — the paper net R equals simulateExit + the backtester's net-R formula

    @Test func realizedRMatchesTheBacktesterNetRConvention() {
        let entry = 100.0, stop = 90.0, target = 120.0, risk = entry - stop
        let t = StockSagePaperTrader.open(from: idea("TST", price: entry, .buy, stop: stop, target: target), at: d(0))!
        let h = history("TST",
                        dates: [d(0), d(1), d(2), d(3)],
                        opens:  [100, 100, 118, 121],
                        highs:  [100, 110, 125, 122],
                        lows:   [100,  95, 100, 118],
                        closes: [100, 108, 121, 120])

        let (_, grossExit, _) = StockSageBacktester.simulateExit(
            entryIdx: 1, stop: stop, target: target,
            opens: h.opens, highs: h.highs, lows: h.lows, closes: h.closes, n: h.closes.count,
            mode: .timeStop(maxBars: 63))
        let costPerShare = max(0, costs.roundTripBps) / 10_000 * entry
        let backtesterR = (grossExit - entry - costPerShare) / risk
        let paperR = StockSagePaperTrader.markToMarket([t], history: h, costs: costs).first?.realizedR ?? .nan
        #expect(abs(paperR - backtesterR) < 1e-9)
    }

    // MARK: step() — dedup (one open per symbol) + open only long-actionable

    @Test func stepDoesNotDoubleOpenAndSkipsNonActionable() {
        let aaaOpen = StockSagePaperTrader.open(from: idea("AAA", price: 100, .buy, stop: 90, target: 120), at: d(0))!
        let ideas = [
            idea("AAA", price: 100, .buy, stop: 90, target: 120),
            idea("BBB", price: 50, .strongBuy, stop: 45, target: 60),
            idea("CCC", price: 70, .hold, stop: 65, target: 80),
        ]

        let (closes, opens) = StockSagePaperTrader.step(
            current: [aaaOpen], ideas: ideas, histories: [:], openDate: d(1),
            costsFor: { _ in self.costs })
        #expect(closes.isEmpty)
        #expect(opens.count == 1)
        #expect(opens.first?.symbol == "BBB")
        #expect(opens.first?.openedAt == d(1))
    }

    // MARK: step() — a closed trade this step frees the symbol to re-open

    @Test func stepReopensAfterAMarkToMarketClose() {

        let aaaOpen = StockSagePaperTrader.open(from: idea("AAA", price: 100, .buy, stop: 90, target: 120), at: d(0))!
        let h = history("AAA",
                        dates: [d(0), d(1), d(2)],
                        opens:  [100, 100, 121],
                        highs:  [100, 125, 122],
                        lows:   [100,  95, 118],
                        closes: [100, 121, 120])
        let (closes, opens) = StockSagePaperTrader.step(
            current: [aaaOpen], ideas: [idea("AAA", price: 121, .buy, stop: 110, target: 140)],
            histories: ["AAA": h], openDate: d(2), costsFor: { _ in self.costs })
        #expect(closes.count == 1)
        #expect(closes.first?.isOpen == false)
        #expect(opens.count == 1)
        #expect(opens.first?.symbol == "AAA")
        #expect(opens.first?.entry == 121)
    }

    // MARK: step() — a missing history for an open symbol must still block a reopen (dedup)

    @Test func stepMissingHistoryForAnOpenSymbolStillBlocksReopen() {
        let aaaOpen = StockSagePaperTrader.open(from: idea("AAA", price: 100, .buy, stop: 90, target: 120), at: d(0))!

        let (closes, opens) = StockSagePaperTrader.step(
            current: [aaaOpen], ideas: [idea("AAA", price: 105, .buy, stop: 95, target: 125)],
            histories: [:], openDate: d(1), costsFor: { _ in self.costs })
        #expect(closes.isEmpty)
        #expect(opens.isEmpty)
    }

    // MARK: markToMarket — mixed array processed per-element (multi-trade + closed/short passthrough)

    @Test func markToMarketHandlesAMixedArrayPerElement() {
        let resolving = StockSagePaperTrader.open(from: idea("TST", price: 100, .buy, stop: 90, target: 120), at: d(0))!
        let staying   = StockSagePaperTrader.open(from: idea("TST", price: 100, .buy, stop: 90, target: 120), at: d(3))!
        var preClosed = StockSagePaperTrader.open(from: idea("TST", price: 100, .buy, stop: 90, target: 120), at: d(0))!
        preClosed.exitPrice = 115; preClosed.closedAt = d(1)
        let shortT = TradeRecord(symbol: "TST", side: .short, entry: 100, stop: 110, target: 90, shares: 1, openedAt: d(0))
        let h = history("TST",
                        dates: [d(0), d(1), d(2), d(3)],
                        opens:  [100, 100, 118, 121],
                        highs:  [100, 110, 125, 122],
                        lows:   [100,  95, 100, 118],
                        closes: [100, 108, 121, 120])
        let out = StockSagePaperTrader.markToMarket([resolving, staying, preClosed, shortT], history: h, costs: costs)
        #expect(out.count == 4)
        #expect(out[0].isOpen == false)
        #expect(out[1].isOpen == true)
        #expect(out[2].isOpen == false && out[2].exitPrice == 115)
        #expect(out[3].side == .short && out[3].isOpen == true)
    }

    // MARK: StockSagePaperTradeStore — the honesty-floor SEPARATION guarantee (isolated suite, no global collision)

    /// A paper store backed by a throwaway UserDefaults suite — isolates storage per testing-discipline
    /// (no two tests share a global key). Caller removes the suite in a defer.
    private func isolatedStore() -> (store: StockSagePaperTradeStore, defaults: UserDefaults, suite: String) {
        let suite = "papertrader.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        return (StockSagePaperTradeStore(defaults: defaults, key: "stocksage.papertrades.v1"), defaults, suite)
    }

    @Test func paperStoreUsesItsOwnKeyNotTheJournalKeyAndRoundTrips() {
        let (store, defaults, suite) = isolatedStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let t = StockSagePaperTrader.open(from: idea("AAA", price: 100, .buy, stop: 90, target: 120), at: d(0))!
        store.add(t)

        #expect(defaults.data(forKey: "stocksage.papertrades.v1") != nil)
        #expect(defaults.data(forKey: StudyFixtureKeys.journal) == nil)

        let reloaded = StockSagePaperTradeStore(defaults: defaults, key: "stocksage.papertrades.v1")
        #expect(reloaded.trades.count == 1)
        #expect(reloaded.trades.first?.symbol == "AAA")
        #expect(reloaded.trades.first?.isOpen == true)
    }

    @Test func applyCloseReplacesOnlyTheIdMatchingTrade() {
        let (store, defaults, suite) = isolatedStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let a = StockSagePaperTrader.open(from: idea("AAA", price: 100, .buy, stop: 90, target: 120), at: d(0))!
        let b = StockSagePaperTrader.open(from: idea("BBB", price: 50, .buy, stop: 45, target: 60), at: d(0))!
        store.add(a); store.add(b)
        var closedA = a; closedA.exitPrice = 118; closedA.closedAt = d(2)
        store.applyClose(closedA)
        #expect(store.trades.first(where: { $0.id == a.id })?.isOpen == false)
        #expect(store.trades.first(where: { $0.id == b.id })?.isOpen == true)
        #expect(store.open.count == 1 && store.closed.count == 1)
    }

    // MARK: MEM-01a — batch apply(closes:opens:) end-state equivalence to the per-call loop

    @Test func batchApplyEndStateMatchesTheLoopItReplaces() {
        let (loopStore, loopDefaults, loopSuite) = isolatedStore()
        defer { loopDefaults.removePersistentDomain(forName: loopSuite) }
        let (batchStore, batchDefaults, batchSuite) = isolatedStore()
        defer { batchDefaults.removePersistentDomain(forName: batchSuite) }

        let a = StockSagePaperTrader.open(from: idea("AAA", price: 100, .buy, stop: 90, target: 120), at: d(0))!
        let b = StockSagePaperTrader.open(from: idea("BBB", price: 50, .buy, stop: 45, target: 60), at: d(0))!
        loopStore.add(a); loopStore.add(b)
        batchStore.add(a); batchStore.add(b)

        var closedA = a; closedA.exitPrice = 118; closedA.closedAt = d(2)
        let c = StockSagePaperTrader.open(from: idea("CCC", price: 30, .buy, stop: 27, target: 36), at: d(2))!
        let e = StockSagePaperTrader.open(from: idea("DDD", price: 200, .buy, stop: 180, target: 240), at: d(2))!

        for close in [closedA] { loopStore.applyClose(close) }
        for open in [c, e] { loopStore.add(open) }

        batchStore.apply(closes: [closedA], opens: [c, e])

        #expect(batchStore.trades.map(\.id) == loopStore.trades.map(\.id))
        #expect(batchStore.trades.map(\.symbol) == loopStore.trades.map(\.symbol))
        #expect(batchStore.trades.map(\.isOpen) == loopStore.trades.map(\.isOpen))
        #expect(batchStore.trades.count == 4)

        #expect(batchStore.trades.map(\.symbol) == ["DDD", "CCC", "BBB", "AAA"])
        #expect(batchStore.trades.first(where: { $0.symbol == "AAA" })?.isOpen == false)
        #expect(batchStore.trades.first(where: { $0.symbol == "BBB" })?.isOpen == true)
        #expect(batchStore.trades.first(where: { $0.symbol == "CCC" })?.isOpen == true)

        let reloaded = StockSagePaperTradeStore(defaults: batchDefaults, key: "stocksage.papertrades.v1")
        #expect(reloaded.trades.count == 4)
        #expect(reloaded.trades.first(where: { $0.symbol == "AAA" })?.isOpen == false)
    }

    @Test func batchApplyIsANoOpWhenBothListsAreEmpty() {
        let (store, defaults, suite) = isolatedStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let a = StockSagePaperTrader.open(from: idea("AAA", price: 100, .buy, stop: 90, target: 120), at: d(0))!
        store.add(a)
        store.apply(closes: [], opens: [])
        #expect(store.trades.count == 1)
        #expect(store.trades.first?.id == a.id)
    }

    // MARK: forwardStats — the FORWARD net-of-cost milestone read (DSR/PSR) on the paper record

    private func closedR(_ r: Double) -> TradeRecord {
        TradeRecord(symbol: "TST", side: .long, entry: 100, stop: 90, target: nil, shares: 1,
                    openedAt: d(0), exitPrice: 100 + 10 * r, closedAt: d(1))
    }

    @Test func forwardStatsNilBelowFourClosedTrades() {

        #expect(StockSagePaperTrader.forwardStats([closedR(2), closedR(-1), closedR(1)]) == nil)

        let open = StockSagePaperTrader.open(from: idea("Z", price: 100, .buy, stop: 90, target: 120), at: d(0))!
        #expect(StockSagePaperTrader.forwardStats([closedR(2), closedR(-1), closedR(1), open]) == nil)
    }

    @Test func forwardStatsComputesWinRateAvgRAndSharpe() {

        let fs = StockSagePaperTrader.forwardStats([closedR(2), closedR(1), closedR(-1), closedR(1.5)])!
        #expect(fs.closed == 4)
        #expect(abs(fs.winRate - 0.75) < 1e-9)
        #expect(abs(fs.avgR - 0.875) < 1e-9)
        #expect(abs(fs.sharpe - 0.66541046) < 1e-6)
    }

    @Test func forwardStatsWiresRSeriesIntoDeflatedSharpeWithTrialsOne() {
        let rs = [2.0, 1.0, -1.0, 1.5]
        let fs = StockSagePaperTrader.forwardStats(rs.map(closedR))!

        let m = StockSageDeflatedSharpe.moments(rs)!
        let expected = StockSageDeflatedSharpe.deflated(observedSharpe: fs.sharpe, nTrades: 4,
                                                        skew: m.skew, kurtosis: m.kurtosis,
                                                        trials: 1, varTrialSharpe: 0)
        #expect(fs.deflated == expected)
        #expect(fs.deflated.trials == 1)
        #expect(fs.deflated.dsr == fs.deflated.psr)
        #expect(fs.passesForwardBar == fs.deflated.passes)
    }

    // MARK: save() cross-process reconciliation (LOST-UPDATE FIX, 2026-07-09 — from live data:

    @Test func staleProcessSaveCannotResurrectAClosedTrade() {
        let (a, defaults, suite) = isolatedStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let t = StockSagePaperTrader.open(from: idea("AAA", price: 100, .buy, stop: 90, target: 120), at: d(0))!
        a.add(t)

        let b = StockSagePaperTradeStore(defaults: defaults, key: "stocksage.papertrades.v1")
        #expect(b.trades.first?.isOpen == true)

        var closed = t
        closed.exitPrice = 88.5
        closed.closedAt = d(5)
        a.applyClose(closed)

        let other = StockSagePaperTrader.open(from: idea("BBB", price: 50, .buy, stop: 45, target: 60), at: d(1))!
        b.add(other)

        let final = StockSagePaperTradeStore(defaults: defaults, key: "stocksage.papertrades.v1")
        let aaa = final.trades.first { $0.symbol == "AAA" }
        #expect(aaa?.isOpen == false)
        #expect(aaa?.closedAt == d(5))
        #expect(final.trades.contains { $0.symbol == "BBB" })
    }

    @Test func foreignOpensSurviveAStaleSave() {
        let (a, defaults, suite) = isolatedStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        let b = StockSagePaperTradeStore(defaults: defaults, key: "stocksage.papertrades.v1")
        let t = StockSagePaperTrader.open(from: idea("AAA", price: 100, .buy, stop: 90, target: 120), at: d(0))!
        a.add(t)
        let other = StockSagePaperTrader.open(from: idea("BBB", price: 50, .buy, stop: 45, target: 60), at: d(1))!
        b.add(other)
        let final = StockSagePaperTradeStore(defaults: defaults, key: "stocksage.papertrades.v1")
        #expect(Set(final.trades.map(\.symbol)) == ["AAA", "BBB"])
    }

    @Test func resetAndRemoveStillDeleteDespiteTheReconcilingSave() {
        let (a, defaults, suite) = isolatedStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let t = StockSagePaperTrader.open(from: idea("AAA", price: 100, .buy, stop: 90, target: 120), at: d(0))!
        a.add(t)

        a.remove(t.id)
        #expect(StockSagePaperTradeStore(defaults: defaults, key: "stocksage.papertrades.v1").trades.isEmpty)
        a.add(t)
        a.reset()
        #expect(StockSagePaperTradeStore(defaults: defaults, key: "stocksage.papertrades.v1").trades.isEmpty)
    }

    // MARK: - scoreboard(_:latestClose:) — the bias-corrected forward bracket

    private func closed(_ sym: String, entry: Double, stop: Double, exit: Double) -> TradeRecord {
        TradeRecord(symbol: sym, side: .long, entry: entry, stop: stop, target: nil, shares: 1,
                    openedAt: d(0), exitPrice: exit, closedAt: d(5))
    }
    private func open(_ sym: String, entry: Double, stop: Double, side: TradeRecord.Side = .long) -> TradeRecord {
        TradeRecord(symbol: sym, side: side, entry: entry, stop: stop, target: nil, shares: 1, openedAt: d(0))
    }

    @Test func scoreboardBracketsRealizedAndFull() {

        let trades = [closed("A", entry: 100, stop: 90, exit: 130),
                      closed("B", entry: 100, stop: 90, exit: 120),
                      closed("L", entry: 100, stop: 90, exit: 90),
                      open("C", entry: 100, stop: 90),
                      open("D", entry: 100, stop: 90)]
        let sb = StockSagePaperTrader.scoreboard(trades, latestClose: ["C": 105])!
        #expect(sb.realizedN == 3)
        #expect(abs(sb.realizedAvgR - 4.0 / 3.0) < 1e-9)
        #expect(abs(sb.realizedWinRate - 2.0 / 3.0) < 1e-9)

        #expect(sb.fullN == 4)
        #expect(abs(sb.fullAvgR - 1.125) < 1e-9)
        #expect(abs(sb.fullWinRate - 0.75) < 1e-9)
        #expect(sb.openMarked == 1)
        #expect(abs(sb.resolvedFrac - 0.75) < 1e-9)
    }

    @Test func scoreboardNilUnderFourEvaluable() {

        let trades = [closed("A", entry: 100, stop: 90, exit: 130),
                      closed("B", entry: 100, stop: 90, exit: 110),
                      open("C", entry: 100, stop: 90)]
        #expect(StockSagePaperTrader.scoreboard(trades, latestClose: ["C": 105]) == nil)
    }

    @Test func scoreboardSkipsShortsAndDegenerateAndMissingPrice() {

        let trades = [closed("A", entry: 100, stop: 90, exit: 130),
                      closed("B", entry: 100, stop: 90, exit: 120),
                      closed("E", entry: 100, stop: 90, exit: 110),
                      closed("F", entry: 100, stop: 90, exit: 105),
                      open("S", entry: 100, stop: 90, side: .short),
                      open("Z", entry: 100, stop: 100),
                      open("M", entry: 100, stop: 90)]
        let sb = StockSagePaperTrader.scoreboard(trades, latestClose: ["S": 80, "Z": 110])!
        #expect(sb.openMarked == 0)
        #expect(sb.fullN == 4)
        #expect(sb.realizedN == 4)
        #expect(sb.resolvedFrac == 1.0)
    }
}
