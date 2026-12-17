import Foundation

// MARK: - RuneScape Grand Exchange models

/// One tradeable OSRS item, from the GE item mapping.
struct RuneScapeItem: Sendable, Equatable, Identifiable {
    /// The Grand Exchange item id (stable across updates).
    let id: Int
    let name: String
    /// The in-game "examine" flavor text.
    let examine: String
    /// Members-only item (vs free-to-play).
    let members: Bool
    /// 4-hour GE buy limit, when the mapping knows it.
    let buyLimit: Int?

    /// Official OSRS item sprite — a reliable per-id thumbnail.
    var iconURL: URL? {
        URL(string: "https://secure.runescape.com/m=itemdb_oldschool/obj_sprite.gif?id=\(id)")
    }
}

struct RuneScapePrice: Sendable, Equatable {
    let high: Int?
    let highTime: Date?
    let low: Int?
    let lowTime: Date?

    /// GE flip margin: buy-now minus sell-now (gross, before the 2% GE sell tax).
    var margin: Int? {
        guard let high, let low else { return nil }
        return high - low
    }

    nonisolated func oldestLegAge(asOf now: Date) -> TimeInterval? {

        if high != nil, low != nil, (highTime == nil) != (lowTime == nil) { return nil }
        let ts = [highTime, lowTime].compactMap { $0 }
        guard let oldest = ts.min() else { return nil }
        return Swift.max(0, now.timeIntervalSince(oldest))
    }

    nonisolated func isStale(maxAge: TimeInterval = 3600, asOf now: Date) -> Bool {

        if high != nil, low != nil, (highTime == nil) != (lowTime == nil) { return true }
        guard let age = oldestLegAge(asOf: now) else { return false }
        return age > maxAge
    }

    /// Margin as a percentage of the sell price — the "return" on a flip.
    var marginPercent: Double? {
        guard let high, let low, low > 0 else { return nil }
        return Double(high - low) / Double(low) * 100
    }

    /// Best single price to show when only one side is wanted (buy, else sell).
    var displayPrice: Int? { high ?? low }
}

/// An item joined with its current price — the row the UI renders.
struct RuneScapeListing: Sendable, Equatable, Identifiable {
    let item: RuneScapeItem
    let price: RuneScapePrice
    var id: Int { item.id }
}
