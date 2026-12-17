import Foundation
import Combine

// MARK: - Forward paper-trading harness

enum StockSagePaperTrader {

    /// Open a PAPER trade from a freshly-generated idea. Long-only (the app is long-biased; stops and
    /// targets are long-side): returns nil unless the action is buy-side AND a stop+target exist AND
    /// the risk is defined (entry above stop). No fabrication on missing data — nil means "not a paper
    /// candidate", handled by the caller. `entry` is kept GROSS (the idea's quote); the round-trip cost
    /// is netted in at the exit, exactly as `StockSageBacktester.runTrades` does.
    static func open(from idea: StockSageIdea, at openDate: Date,
                     nominalRisk: Double = 100) -> TradeRecord? {
        let a = idea.advice
        guard a.action == .strongBuy || a.action == .buy else { return nil }
        guard let stop = a.stopPrice, let target = a.targetPrice else { return nil }
        let entry = idea.price
        let risk = entry - stop
        guard entry > 0, risk > 0 else { return nil }

        let shares = Swift.max(1, (nominalRisk / risk).rounded())
        return TradeRecord(symbol: idea.symbol, side: .long, entry: entry, stop: stop,
                           target: target, shares: shares, openedAt: openDate,
                           note: "paper (auto)", conviction: a.conviction)
    }

    static func markToMarket(_ open: [TradeRecord], history: StockSagePriceHistory,
                             costs: StockSageNetEdge.CostAssumption,
                             maxHoldingBars: Int = 63) -> [TradeRecord] {
        let dates = history.dates, opens = history.opens, highs = history.highs
        let lows = history.lows, closes = history.closes
        let n = closes.count
        guard n > 0, opens.count == n, highs.count == n, lows.count == n, dates.count == n else { return open }
        let costFactor = Swift.max(0, costs.roundTripBps) / 10_000
        return open.map { t in
            guard t.isOpen, t.side == .long,
                  t.symbol.uppercased() == history.symbol.uppercased(),
                  let target = t.target else { return t }

            guard let startIdx = dates.firstIndex(where: { $0 > t.openedAt }) else { return t }
            let (exitIdx, grossExit, outcome) = StockSageBacktester.simulateExit(
                entryIdx: startIdx, stop: t.stop, target: target,
                opens: opens, highs: highs, lows: lows, closes: closes, n: n,
                mode: .timeStop(maxBars: maxHoldingBars))
            guard outcome != .openAtEnd else { return t }
            var closed = t
            closed.exitPrice = grossExit - costFactor * t.entry
            closed.closedAt = dates[exitIdx]
            return closed
        }
    }

    static func step(current: [TradeRecord], ideas: [StockSageIdea],
                     histories: [String: StockSagePriceHistory], openDate: Date,
                     costsFor: (String) -> StockSageNetEdge.CostAssumption,
                     nominalRisk: Double = 100, maxHoldingBars: Int = 63)
        -> (closes: [TradeRecord], opens: [TradeRecord]) {

        var closes: [TradeRecord] = []
        for t in current where t.isOpen {
            guard let h = histories[t.symbol] ?? histories[t.symbol.uppercased()] else { continue }
            if let u = markToMarket([t], history: h, costs: costsFor(t.symbol),
                                    maxHoldingBars: maxHoldingBars).first, !u.isOpen {
                closes.append(u)
            }
        }

        let closedIds = Set(closes.map(\.id))
        let stillOpen = Set(current.filter { $0.isOpen && !closedIds.contains($0.id) }
                                    .map { $0.symbol.uppercased() })

        var opens: [TradeRecord] = []
        var openedThisStep = Set<String>()
        for idea in ideas {
            let sym = idea.symbol.uppercased()
            guard !stillOpen.contains(sym), !openedThisStep.contains(sym) else { continue }
            if let t = open(from: idea, at: openDate, nominalRisk: nominalRisk) {
                opens.append(t)
                openedThisStep.insert(sym)
            }
        }
        return (closes, opens)
    }

    nonisolated static func forwardStats(_ trades: [TradeRecord]) -> PaperForwardStats? {
        let rs = trades.filter { !$0.isOpen }.compactMap { $0.realizedR }
        guard let m = StockSageDeflatedSharpe.moments(rs) else { return nil }
        let n = rs.count
        let avgR = rs.reduce(0, +) / Double(n)
        let variance = rs.reduce(0) { $0 + ($1 - avgR) * ($1 - avgR) } / Double(n - 1)
        let sd = variance.squareRoot()
        let sharpe = sd > 0 ? avgR / sd : 0
        let d = StockSageDeflatedSharpe.deflated(observedSharpe: sharpe, nTrades: n,
                                                 skew: m.skew, kurtosis: m.kurtosis,
                                                 trials: 1, varTrialSharpe: 0)
        let wins = rs.filter { $0 > 0 }.count
        return PaperForwardStats(closed: n, winRate: Double(wins) / Double(n), avgR: avgR,
                                 sharpe: sharpe, deflated: d,
                                 health: StockSageJournal.systemHealth(trades))
    }

    /// Honest framing for any surface that shows the paper track record.
    nonisolated static let caveat =
        "Paper (fake-money) forward test — the engine auto-opens each long idea and marks it to a "
        + "NET-OF-COST fill, closing on stop/target/time-stop. It measures the rules going forward, "
        + "out-of-sample; it is NOT the owner's real trades and does NOT feed win-rate calibration."

    nonisolated static func scoreboard(_ trades: [TradeRecord],
                                       latestClose: [String: Double]) -> PaperForwardScoreboard? {
        let realized = trades.filter { !$0.isOpen }.compactMap { $0.realizedR }
        var full = realized
        var marked = 0
        for t in trades where t.isOpen && t.side == .long {
            guard let c = latestClose[t.symbol.uppercased()], c > 0, t.entry != t.stop else { continue }
            full.append((c - t.entry) / (t.entry - t.stop))
            marked += 1
        }
        guard full.count >= 4 else { return nil }
        func avg(_ a: [Double]) -> Double { a.isEmpty ? 0 : a.reduce(0, +) / Double(a.count) }
        func win(_ a: [Double]) -> Double { a.isEmpty ? 0 : Double(a.filter { $0 > 0 }.count) / Double(a.count) }
        return PaperForwardScoreboard(realizedN: realized.count, realizedAvgR: avg(realized),
                                      realizedWinRate: win(realized), fullN: full.count,
                                      fullAvgR: avg(full), fullWinRate: win(full), openMarked: marked)
    }
}

/// A bias-corrected forward read on the paper book (see `StockSagePaperTrader.scoreboard`). Two
/// bounds — closed-only realized R, and the full book with still-open longs marked to their latest
/// close — that bracket the truth. Labeled PAPER + "unrealized marks lean optimistic" at any surface.
struct PaperForwardScoreboard: Sendable, Equatable {
    let realizedN: Int
    let realizedAvgR: Double
    let realizedWinRate: Double
    let fullN: Int
    let fullAvgR: Double
    let fullWinRate: Double
    let openMarked: Int
    /// Fraction of the evaluable book that has actually RESOLVED (closed). Low ⇒ the closed-only read
    /// is heavily selection-biased and the full-book mark carries most of the weight.
    nonisolated var resolvedFrac: Double { fullN > 0 ? Double(realizedN) / Double(fullN) : 0 }
}

struct PaperForwardStats: Sendable, Equatable {
    let closed: Int
    let winRate: Double
    let avgR: Double
    let sharpe: Double
    let deflated: StockSageDeflatedSharpe.Result
    let health: SystemHealth?

    nonisolated var passesForwardBar: Bool { deflated.passes }
}

// MARK: - Persisted PAPER-trade store (separate from the real journal — never conflated)

@MainActor
final class StockSagePaperTradeStore: ObservableObject {
    static let shared = StockSagePaperTradeStore()

    @Published private(set) var trades: [TradeRecord] = []

    private let key: String
    private let defaults: UserDefaults

    var enabled = true

    init(defaults: UserDefaults = .standard, key: String = "stocksage.papertrades.v1") {
        self.defaults = defaults
        self.key = key
        load()
    }

    var open: [TradeRecord] { trades.filter { $0.isOpen } }
    var closed: [TradeRecord] { trades.filter { !$0.isOpen } }

    var stats: JournalStats { StockSageJournal.stats(trades) }
    var edgeStats: JournalEdge { StockSageJournal.edge(trades) }
    var systemHealth: SystemHealth? { StockSageJournal.systemHealth(trades) }
    var rDistribution: RDistribution? { StockSageJournal.rDistribution(trades) }
    var expectancyCI: ExpectancyCI? { StockSageJournal.expectancyConfidence(trades) }
    var equityRisk: JournalRisk? { StockSageJournal.equityRisk(trades) }

    var forwardStats: PaperForwardStats? { StockSagePaperTrader.forwardStats(trades) }

    @Published private(set) var scoreboard: PaperForwardScoreboard?

    /// Recompute the scoreboard from the latest per-symbol closes (the scan's histories). Called from
    /// `StockSageStore.updatePaperTrades` where those histories are in hand.
    func updateScoreboard(latestClose: [String: Double]) {
        scoreboard = StockSagePaperTrader.scoreboard(trades, latestClose: latestClose)
    }

    func hasOpen(symbol: String) -> Bool {
        trades.contains { $0.isOpen && $0.symbol.uppercased() == symbol.uppercased() }
    }

    func add(_ t: TradeRecord) { trades.insert(t, at: 0); save() }

    /// Replace an open trade with its closed version (matched by id) — the mark-to-market apply.
    func applyClose(_ closed: TradeRecord) {
        guard let i = trades.firstIndex(where: { $0.id == closed.id }) else { return }
        trades[i] = closed
        save()
    }

    func apply(closes: [TradeRecord], opens: [TradeRecord]) {
        guard !closes.isEmpty || !opens.isEmpty else { return }
        for c in closes {
            guard let i = trades.firstIndex(where: { $0.id == c.id }) else { continue }
            trades[i] = c
        }
        trades.insert(contentsOf: opens.reversed(), at: 0)
        save()
    }

    func remove(_ id: UUID) { trades.removeAll { $0.id == id }; save(reconciling: false) }

    func reset() { trades = []; save(reconciling: false) }

    private func load() {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([TradeRecord].self, from: data) else { return }
        trades = decoded
    }

    private func save(reconciling: Bool = true) {
        if reconciling,
           let data = defaults.data(forKey: key),
           let disk = try? JSONDecoder().decode([TradeRecord].self, from: data) {
            var mineIds = Set(trades.map(\.id))
            for d in disk {
                if let i = trades.firstIndex(where: { $0.id == d.id }) {
                    if trades[i].isOpen && !d.isOpen { trades[i] = d }
                } else if !mineIds.contains(d.id) {
                    trades.append(d)
                    mineIds.insert(d.id)
                }
            }
        }
        if let data = try? JSONEncoder().encode(trades) {
            defaults.set(data, forKey: key)
        }
    }
}
