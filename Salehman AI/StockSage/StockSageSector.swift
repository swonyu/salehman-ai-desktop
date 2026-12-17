import Foundation

// MARK: - Sector tags

enum StockSageSector {
    nonisolated static func sector(_ symbol: String) -> String {
        if let s = map[symbol.uppercased()] { return s }
        switch StockSageAllocation.assetClass(symbol) {
        case "Crypto": return "Crypto"
        case "Forex":  return "Forex"
        case "Index":  return "Index"
        default:       return "Other"
        }
    }

    private nonisolated static let map: [String: String] = [

        "AAPL": "Technology", "MSFT": "Technology", "NVDA": "Technology", "GOOGL": "Technology",
        "GOOG": "Technology", "META": "Technology", "AVGO": "Technology", "ORCL": "Technology",
        "CRM": "Technology", "ADBE": "Technology", "AMD": "Technology", "INTC": "Technology",
        "CSCO": "Technology", "QCOM": "Technology", "TXN": "Technology", "IBM": "Technology",

        "AMZN": "Consumer", "TSLA": "Consumer", "HD": "Consumer", "MCD": "Consumer", "NKE": "Consumer",
        "SBUX": "Consumer", "WMT": "Consumer", "COST": "Consumer", "PG": "Consumer", "KO": "Consumer",
        "PEP": "Consumer", "TGT": "Consumer",

        "JPM": "Financials", "BAC": "Financials", "WFC": "Financials", "GS": "Financials",
        "MS": "Financials", "C": "Financials", "BRK-B": "Financials", "V": "Financials",
        "MA": "Financials", "AXP": "Financials", "BLK": "Financials",

        "JNJ": "Healthcare", "UNH": "Healthcare", "LLY": "Healthcare", "PFE": "Healthcare",
        "MRK": "Healthcare", "ABBV": "Healthcare", "TMO": "Healthcare", "ABT": "Healthcare",

        "XOM": "Energy", "CVX": "Energy", "COP": "Energy", "SLB": "Energy",

        "BA": "Industrials", "CAT": "Industrials", "GE": "Industrials", "HON": "Industrials", "UPS": "Industrials",

        "NFLX": "Communication", "T": "Communication", "VZ": "Communication", "CMCSA": "Communication", "DIS": "Communication",
    ]
}
