import Foundation

// MARK: - Multi-currency exposure

struct CurrencyExposure: Sendable, Equatable, Identifiable {
    let currency: String
    let baseValue: Double
    let weight: Double
    var id: String { currency }
}

struct CurrencyBreakdown: Sendable, Equatable {
    let base: String
    let totalBase: Double
    let exposures: [CurrencyExposure]
    let concentration: CurrencyExposure?
    let unpriced: [String]
    nonisolated var hasFXRisk: Bool { concentration != nil }
}

enum StockSageCurrency {
    /// Roll holdings up by currency, converted to `base` via `ratesToBase` (units of base per
    /// 1 unit of the currency; base itself is implicitly 1). Flags the largest non-base
    /// currency when it exceeds `concentrationThreshold` of the book. nil if nothing convertible.
    nonisolated static func breakdown(holdings: [(value: Double, currency: String)],
                                      ratesToBase: [String: Double], base: String,
                                      concentrationThreshold: Double = 0.25) -> CurrencyBreakdown? {
        var byCcy: [String: Double] = [:]
        var unpriced: Set<String> = []
        for h in holdings {
            let v = Swift.max(0, h.value)
            let rate: Double? = (h.currency == base) ? 1.0 : ratesToBase[h.currency]
            guard let r = rate, r > 0 else { unpriced.insert(h.currency); continue }
            byCcy[h.currency, default: 0] += v * r
        }
        let total = byCcy.values.reduce(0, +)
        guard total > 0 else { return nil }

        let exposures = byCcy
            .map { CurrencyExposure(currency: $0.key, baseValue: $0.value, weight: $0.value / total) }
            .sorted { $0.baseValue != $1.baseValue ? $0.baseValue > $1.baseValue : $0.currency < $1.currency }
        let concentration = exposures.first { $0.currency != base && $0.weight > concentrationThreshold }
        return CurrencyBreakdown(base: base, totalBase: total, exposures: exposures,
                                 concentration: concentration, unpriced: unpriced.sorted())
    }

    private nonisolated static let minorUnitSuffixes: Set<String> = [".L", ".JO"]

    nonisolated static func majorUnitValue(symbol: String, rawValue: Double) -> Double {
        let s = symbol.uppercased()
        return minorUnitSuffixes.contains(where: { s.hasSuffix($0) }) ? rawValue / 100 : rawValue
    }

    nonisolated static func currencyForSymbol(_ symbol: String, base: String = "USD") -> String {
        let s = symbol.uppercased()
        if s.hasPrefix("^") || s.hasSuffix("-USD") { return base }

        if s.hasSuffix("=X") {
            let pair = String(s.dropLast(2))
            guard pair.count == 6 else { return base }
            let lead = String(pair.prefix(3)), trail = String(pair.suffix(3))
            if lead == base { return trail }
            if trail == base { return lead }
            return lead
        }
        guard let dot = s.lastIndex(of: "."), s.index(after: dot) < s.endIndex else { return base }
        let suffix = String(s[s.index(after: dot)...])
        return currencyForSuffix[suffix] ?? suffix
    }

    nonisolated static func conversionCurrencyForSymbol(_ symbol: String, base: String = "USD") -> String {
        let s = symbol.uppercased()
        if s.hasSuffix("=X") {
            let pair = String(s.dropLast(2))
            guard pair.count == 6 else { return base }
            return String(pair.suffix(3))
        }
        return currencyForSymbol(symbol, base: base)
    }

    nonisolated static func approxAmount(_ v: Double, symbol: String) -> String {
        let ccy = currencyForSymbol(symbol)

        let mv = majorUnitValue(symbol: symbol, rawValue: v)
        return ccy == "USD" ? String(format: "≈$%.0f", mv) : String(format: "≈%.0f %@", mv, ccy)
    }

    nonisolated static func signedAmount(_ v: Double, symbol: String) -> String {
        let ccy = currencyForSymbol(symbol)
        let mv = majorUnitValue(symbol: symbol, rawValue: v)
        return ccy == "USD" ? String(format: "%+.2f", mv) : String(format: "%+.2f %@", mv, ccy)
    }

    nonisolated static func adaptivePrice(_ v: Double) -> String {
        let a = abs(v)
        if a >= 1 || a == 0 { return String(format: "%.2f", v) }
        if a >= 0.01 { return String(format: "%.4f", v) }
        return String(format: "%.6f", v)
    }

    private nonisolated static let currencyForSuffix: [String: String] = [
        "SR": "SAR", "L": "GBP", "DE": "EUR", "PA": "EUR", "T": "JPY", "HK": "HKD",
        "SS": "CNY", "KS": "KRW", "NS": "INR", "AX": "AUD", "SA": "BRL", "TO": "CAD",
        "SW": "CHF", "AS": "EUR", "MC": "EUR", "MI": "EUR", "ST": "SEK", "AD": "AED",
        "DU": "AED", "AE": "AED", "QA": "QAR", "CA": "EGP", "JO": "ZAR", "TW": "TWD", "SI": "SGD", "MX": "MXN",
    ]
}
