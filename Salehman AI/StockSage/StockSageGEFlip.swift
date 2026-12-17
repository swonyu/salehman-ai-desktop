import Foundation

// MARK: - Grand Exchange flip velocity (gp / hour)

struct GEFlip: Sendable, Equatable, Identifiable {
    let itemId: Int
    let name: String
    let buyPrice: Int
    let sellPrice: Int
    let buyLimit: Int
    let taxPerItem: Int
    let profitPerItem: Int
    let gpPerHour: Double
    /// The source spread's older leg is stale (hasn't traded recently) — the margin may not actually
    /// be fillable, so ranked surfaces must qualify it the way the per-row chip does. Defaults false
    /// (the engine stays pure); set only when `flips(asOf:)` is given a clock to judge freshness.
    let stale: Bool
    var id: Int { itemId }

    nonisolated init(itemId: Int, name: String, buyPrice: Int, sellPrice: Int, buyLimit: Int,
                     taxPerItem: Int, profitPerItem: Int, gpPerHour: Double, stale: Bool = false) {
        self.itemId = itemId; self.name = name; self.buyPrice = buyPrice; self.sellPrice = sellPrice
        self.buyLimit = buyLimit; self.taxPerItem = taxPerItem; self.profitPerItem = profitPerItem
        self.gpPerHour = gpPerHour; self.stale = stale
    }

    /// Return on capital per flip cycle = net profit ÷ gp tied up. Surfaces capital
    /// efficiency: a cheap item at 8% beats a 5M item at 0.5% per unit of gp you have.
    nonisolated var roiPct: Double { buyPrice > 0 ? Double(profitPerItem) / Double(buyPrice) * 100 : 0 }
}

struct BudgetedFlip: Sendable, Equatable, Identifiable {
    let itemId: Int
    let name: String
    let units: Int
    let capital: Int
    let gpPerHour: Double
    let stale: Bool
    var id: Int { itemId }
}

/// A budget allocation across the fastest flips.
struct BudgetPlan: Sendable, Equatable {
    let flips: [BudgetedFlip]
    let totalCapital: Int
    let totalGpPerHour: Double
}

enum StockSageGEFlip {
    nonisolated static let windowHours = 4.0
    nonisolated static let taxCap = 5_000_000
    nonisolated static let taxExemptBelow = 50
    nonisolated static let defaultRate = 0.02

    nonisolated static func sellTax(_ sellPrice: Int, rate: Double = defaultRate) -> Int {
        guard sellPrice >= taxExemptBelow else { return 0 }
        return Swift.min(Int((Double(sellPrice) * rate).rounded(.down)), taxCap)
    }

    nonisolated static func gpPerHour(buy: Int, sell: Int, buyLimit: Int, rate: Double = defaultRate) -> Double? {
        guard buy > 0, sell > 0, buyLimit > 0 else { return nil }
        let profit = sell - buy - sellTax(sell, rate: rate)
        guard profit > 0 else { return nil }
        return Double(profit) * Double(buyLimit) / windowHours
    }

    /// The RuneLite plugin (source of truth) drops flips whose post-tax margin is below this at its
    /// shipped default — the macOS flip list should match so the two surfaces agree on identical prices.
    nonisolated static let defaultMinMargin = 50

    nonisolated static func flips(_ listings: [RuneScapeListing], rate: Double = defaultRate,
                                  minMargin: Int = 0, asOf: Date? = nil) -> [GEFlip] {
        listings.compactMap { l -> GEFlip? in
            guard let buy = l.price.low, let sell = l.price.high, let limit = l.item.buyLimit,
                  let gph = gpPerHour(buy: buy, sell: sell, buyLimit: limit, rate: rate) else { return nil }
            let tax = sellTax(sell, rate: rate)
            let profit = sell - buy - tax
            guard profit >= minMargin else { return nil }

            let stale = asOf.map { l.price.isStale(asOf: $0) } ?? false
            return GEFlip(itemId: l.item.id, name: l.item.name, buyPrice: buy, sellPrice: sell,
                          buyLimit: limit, taxPerItem: tax, profitPerItem: profit, gpPerHour: gph, stale: stale)
        }
        .sorted { $0.gpPerHour > $1.gpPerHour }
    }

    nonisolated static func bestFlipsByROI(_ flips: [GEFlip]) -> [GEFlip] {
        flips.filter { $0.profitPerItem > 0 && $0.buyPrice > 0 }.sorted { $0.roiPct > $1.roiPct }
    }

    nonisolated static func bestFlipsForBudget(_ flips: [GEFlip], budget: Int) -> BudgetPlan {
        var remaining = Swift.max(0, budget)
        var chosen: [BudgetedFlip] = []
        for f in flips.sorted(by: { $0.gpPerHour > $1.gpPerHour }) {
            guard remaining > 0, f.buyPrice > 0, f.buyLimit > 0, f.profitPerItem > 0 else { continue }
            let units = Swift.min(f.buyLimit, remaining / f.buyPrice)
            guard units > 0 else { continue }
            let capital = units * f.buyPrice
            chosen.append(BudgetedFlip(itemId: f.itemId, name: f.name, units: units, capital: capital,
                                       gpPerHour: Double(f.profitPerItem) * Double(units) / windowHours,
                                       stale: f.stale))
            remaining -= capital
        }
        return BudgetPlan(flips: chosen,
                          totalCapital: chosen.reduce(0) { $0 + $1.capital },
                          totalGpPerHour: chosen.reduce(0.0) { $0 + $1.gpPerHour })
    }
}
