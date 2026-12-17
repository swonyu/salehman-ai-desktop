import Foundation

// MARK: - RuneScapeMarketService

enum RuneScapeMarketService {
    private static let base = "https://prices.runescape.wiki/api/v1/osrs"
    private static let ua = "Salehman study edition (offline)"

    static let featuredIDs: [Int] = [
        13190,
        20997,
        22486,
        21003,
        12817,
        11802,
        13652,
        11785,
        11832,
        11834,
        4151,
        6585,
        561,
        565,
        560,
        1515,
        1513,
        385,
        2357,
        453,
    ]

    // MARK: Fetch

    static func fetchLatest() async -> [Int: RuneScapePrice] {
        guard ToolPolicy.isExternalAllowed else { return [:] }
        guard let data = await get("\(base)/latest") else { return [:] }
        return parseLatest(data)
    }

    /// The full item mapping (~4k items). Fetched once, then cached by the store.
    static func fetchMapping() async -> [RuneScapeItem] {
        guard ToolPolicy.isExternalAllowed else { return [] }
        guard let data = await get("\(base)/mapping") else { return [] }
        return parseMapping(data)
    }

    // MARK: Parsing (pure — unit-tested without the network)

    static func parseLatest(_ data: Data) -> [Int: RuneScapePrice] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dict = root["data"] as? [String: Any] else { return [:] }
        var out: [Int: RuneScapePrice] = [:]
        out.reserveCapacity(dict.count)
        for (key, value) in dict {
            guard let id = Int(key), let v = value as? [String: Any] else { continue }
            out[id] = RuneScapePrice(high: intval(v["high"]),
                                     highTime: timeval(v["highTime"]),
                                     low: intval(v["low"]),
                                     lowTime: timeval(v["lowTime"]))
        }
        return out
    }

    static func parseMapping(_ data: Data) -> [RuneScapeItem] {
        guard let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr.compactMap { o in
            guard let id = intval(o["id"]), let name = o["name"] as? String else { return nil }
            return RuneScapeItem(id: id, name: name,
                                 examine: (o["examine"] as? String) ?? "",
                                 members: (o["members"] as? Bool) ?? false,
                                 buyLimit: intval(o["limit"]))
        }
    }

    // MARK: Internals

    private static func get(_ urlString: String) async -> Data? {
        nil
    }

    /// Coerce a JSON numeric (Int / Double / NSNumber / numeric String) to Int.
    private static func intval(_ any: Any?) -> Int? {
        switch any {
        case let i as Int: return i
        case let d as Double: return Int(d)
        case let n as NSNumber: return n.intValue
        case let s as String: return Int(s)
        default: return nil
        }
    }

    /// Unix-seconds timestamp → Date.
    private static func timeval(_ any: Any?) -> Date? {
        guard let i = intval(any) else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(i))
    }
}
