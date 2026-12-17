import Foundation

// MARK: - StockSage data models

/// One price observation for a symbol.
struct StockSageQuote: Sendable, Equatable, Identifiable {
    let id: UUID
    let price: Double
    /// The immediately-prior price, used by the signal engine to compute change.
    let previousPrice: Double

    let time: Date

    let marketTime: Date?

    init(id: UUID = UUID(), price: Double, previousPrice: Double, time: Date = Date(), marketTime: Date? = nil) {
        self.id = id
        self.price = price
        self.previousPrice = previousPrice
        self.time = time
        self.marketTime = marketTime
    }

    var changePercent: Double {
        guard previousPrice != 0 else { return 0 }
        return ((price - previousPrice) / previousPrice) * 100
    }
}

/// A tracked instrument plus its observed quotes (most recent last).
struct StockSageSymbol: Sendable, Equatable, Identifiable {
    let id: UUID
    let symbol: String
    /// Free-text market label, e.g. "TASI", "NASDAQ". Surfaced in alert titles.
    let market: String
    var quotes: [StockSageQuote]

    init(id: UUID = UUID(), symbol: String, market: String, quotes: [StockSageQuote] = []) {
        self.id = id
        self.symbol = symbol
        self.market = market
        self.quotes = quotes
    }

    /// Most recent quote, if any.
    var latest: StockSageQuote? { quotes.last }

    func isStale(asOf now: Date = Date()) -> Bool {
        StockSageQuoteFreshness.isStale(symbol: symbol, marketTime: latest?.marketTime, asOf: now)
    }
}

enum StockSageQuoteFreshness {
    nonisolated static func isStale(symbol: String, marketTime: Date?, asOf now: Date = Date()) -> Bool {
        guard let t = marketTime else { return false }
        let tolerance: TimeInterval = StockSageAllocation.assetClass(symbol) == "Crypto" ? 6 * 3600 : 48 * 3600
        return now.timeIntervalSince(t) > tolerance
    }
}
