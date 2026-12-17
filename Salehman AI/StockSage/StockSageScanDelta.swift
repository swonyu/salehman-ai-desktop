import Foundation

// MARK: - Scan deltas ("New" / "was <Action>" chips)

enum ScanDelta: Sendable, Equatable {
    case new
    case actionChanged(previous: String)
}

enum StockSageScanDelta {

    nonisolated static func deltas(current: [StockSageIdea], previous: [String: String]) -> [String: ScanDelta] {
        guard !previous.isEmpty else { return [:] }
        let prevByUpper = Dictionary(uniqueKeysWithValues: previous.map { ($0.key.uppercased(), $0.value) })
        var out: [String: ScanDelta] = [:]
        for idea in current {
            let sym = idea.symbol.uppercased()
            guard let prevAction = prevByUpper[sym] else { out[idea.symbol] = .new; continue }
            let curAction = idea.advice.action.rawValue
            if prevAction != curAction { out[idea.symbol] = .actionChanged(previous: prevAction) }
        }
        return out
    }

    nonisolated static func nextBaseline(ranked: [StockSageIdea], missingButTracked: [String],
                                         previous: [String: String]) -> [String: String] {
        var out = Dictionary(uniqueKeysWithValues: ranked.map { ($0.symbol, $0.advice.action.rawValue) })
        let prevByUpper = Dictionary(uniqueKeysWithValues: previous.map { ($0.key.uppercased(), $0.value) })
        for sym in missingButTracked {
            if let prevAction = prevByUpper[sym.uppercased()] { out[sym] = prevAction }
        }
        return out
    }
}

struct ScanSnapshot: Codable, Sendable, Equatable {
    static let currentSchemaVersion = 1
    let schemaVersion: Int
    let scanDate: Date
    let entries: [String: String]
}

@MainActor
final class StockSageScanSnapshotStore {
    static let shared = StockSageScanSnapshotStore()
    private let key = "stocksage.prevscan.v1"
    private let defaults: UserDefaults

    /// Injectable for test isolation (mirrors StockSagePaperTradeStore's pattern) — never
    /// share a UserDefaults key across parallel tests.
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        load()
    }

    private(set) var entries: [String: String] = [:]

    /// Persist `entries` as the next baseline. Called by performRefreshIdeas only.
    func save(entries: [String: String], scanDate: Date = Date()) {
        self.entries = entries
        let snapshot = ScanSnapshot(schemaVersion: Self.schemaVersionForSave, scanDate: scanDate, entries: entries)
        if let data = try? JSONEncoder().encode(snapshot) { defaults.set(data, forKey: key) }
    }
    private static let schemaVersionForSave = ScanSnapshot.currentSchemaVersion

    func qaSeed(_ seeded: [String: String]) {
        entries = seeded
    }

    private func load() {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(ScanSnapshot.self, from: data),
              decoded.schemaVersion == Self.schemaVersionForSave else { return }
        entries = decoded.entries
    }
}
