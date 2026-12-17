import Foundation
import Combine

/// One holding: a symbol, how many shares, and the per-share cost basis.
struct PortfolioPosition: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    let symbol: String
    var shares: Double
    var costBasis: Double

    /// Cost of the whole position.
    var totalCost: Double { shares * costBasis }
}

@MainActor
final class StockSagePortfolio: ObservableObject {
    static let shared = StockSagePortfolio()

    @Published private(set) var positions: [PortfolioPosition] = []

    private static let key = "stocksage_portfolio_v1"
    private let defaults: UserDefaults

    private init() {
        self.defaults = .standard
        load()
    }

    init(userDefaults: UserDefaults) {
        self.defaults = userDefaults
        load()
    }

    /// Add a position. No-ops on a blank symbol or non-positive share count, so a
    /// fat-fingered form submit can't store garbage.
    func add(symbol: String, shares: Double, costBasis: Double) {
        let s = symbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !s.isEmpty, shares > 0, shares.isFinite, costBasis >= 0, costBasis.isFinite else { return }
        positions.append(PortfolioPosition(symbol: s, shares: shares, costBasis: costBasis))
        save()
    }

    func remove(_ id: UUID) {
        positions.removeAll { $0.id == id }
        save(reconciling: false)
    }

    func clear() {
        positions.removeAll()
        save(reconciling: false)
    }

    private func save(reconciling: Bool = true) {
        if reconciling,
           let data = defaults.data(forKey: Self.key),
           let disk = try? JSONDecoder().decode([PortfolioPosition].self, from: data) {
            var mineIds = Set(positions.map(\.id))
            for d in disk where !mineIds.contains(d.id) {
                positions.append(d)
                mineIds.insert(d.id)
            }
        }
        if let data = try? JSONEncoder().encode(positions) {
            defaults.set(data, forKey: Self.key)
        }
    }

    private func load() {
        guard let data = defaults.data(forKey: Self.key),
              let decoded = try? JSONDecoder().decode([PortfolioPosition].self, from: data) else { return }
        positions = decoded
    }

    func qaSeed(_ seeded: [PortfolioPosition]) {
        positions = seeded
    }
}

struct AggregatedHolding: Equatable {
    let symbol: String
    let shares: Double
    /// Weighted-average cost basis across lots: Σ(shares·costBasis) / Σ(shares).
    let costBasis: Double

    func unrealizedPct(vs price: Double) -> Double? {
        guard costBasis > 0, price > 0 else { return nil }
        let r = ((price / costBasis - 1) * 100 * 10).rounded() / 10
        return r == 0 ? 0 : r
    }
}

extension StockSagePortfolio {

    nonisolated static func holding(for symbol: String, in positions: [PortfolioPosition]) -> AggregatedHolding? {
        let target = symbol.uppercased()
        let lots = positions.filter { $0.symbol.uppercased() == target && $0.shares > 0 }
        guard !lots.isEmpty else { return nil }
        let totalShares = lots.reduce(0) { $0 + $1.shares }
        guard totalShares > 0 else { return nil }
        let weightedCost = lots.reduce(0) { $0 + $1.shares * $1.costBasis } / totalShares
        return AggregatedHolding(symbol: target, shares: totalShares, costBasis: weightedCost)
    }

    /// Same result as `holding(for:in:)`, for every symbol in `positions`, computed in one O(P)
    /// pass instead of O(P) per symbol — for callers (the ideas board) that need this per-card
    /// across many symbols each render. `holding(for:in:)` stays the semantic source of truth;
    /// this is a batch-lookup convenience keyed the same way (uppercased symbol), proven identical
    /// by StockSagePortfolioTests.holdingBySymbolMatchesHoldingForEverySymbol.
    /// TODAY-PARITY: marked `nonisolated` — pure over `Sendable` value types, no actor-state
    /// access, exact same reasoning as the sibling `StockSageJournal.historyBySymbol` — so
    /// `StockSageTodayPlan.rankedActions` (itself `nonisolated`) can call it directly.
    nonisolated static func holdingBySymbol(in positions: [PortfolioPosition]) -> [String: AggregatedHolding] {
        var lotsBySymbol: [String: [PortfolioPosition]] = [:]
        for p in positions where p.shares > 0 {
            lotsBySymbol[p.symbol.uppercased(), default: []].append(p)
        }
        return lotsBySymbol.compactMapValues { lots in
            let totalShares = lots.reduce(0) { $0 + $1.shares }
            guard totalShares > 0 else { return nil }
            let weightedCost = lots.reduce(0) { $0 + $1.shares * $1.costBasis } / totalShares
            return AggregatedHolding(symbol: lots[0].symbol.uppercased(), shares: totalShares, costBasis: weightedCost)
        }
    }
}
