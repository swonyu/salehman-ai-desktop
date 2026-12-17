import Foundation
import Combine

// MARK: - Velocity history (is my opportunity set getting faster/fatter?)

struct VelocitySnapshot: Codable, Sendable, Equatable {
    let day: String
    let weeklyR: Double

    var bestSymbol: String? = nil
    var fastestSymbol: String? = nil
}

struct VelocityChange: Sendable, Equatable {
    let weeklyRDelta: Double
    let bestChangedTo: String?
    let fastestChangedTo: String?
}

struct VelocityHistoryTrend: Sendable, Equatable {
    enum Direction: String, Sendable { case rising, flat, fading }
    let earlyAvg: Double
    let recentAvg: Double
    let direction: Direction
    nonisolated var delta: Double { recentAvg - earlyAvg }
}

enum StockSageVelocityHistory {

    nonisolated static func record(_ series: [VelocitySnapshot], day: String, weeklyR: Double,
                                   bestSymbol: String? = nil, fastestSymbol: String? = nil,
                                   maxDays: Int = 60) -> [VelocitySnapshot] {
        var out = series.filter { $0.day != day }
        out.append(VelocitySnapshot(day: day, weeklyR: weeklyR, bestSymbol: bestSymbol, fastestSymbol: fastestSymbol))
        out.sort { $0.day < $1.day }
        if out.count > Swift.max(1, maxDays) { out = Array(out.suffix(Swift.max(1, maxDays))) }
        return out
    }

    nonisolated static func changeSinceLast(_ series: [VelocitySnapshot]) -> VelocityChange? {
        let s = series.sorted { $0.day < $1.day }
        guard s.count >= 2 else { return nil }
        let prev = s[s.count - 2], cur = s[s.count - 1]
        return VelocityChange(
            weeklyRDelta: cur.weeklyR - prev.weeklyR,
            bestChangedTo: (cur.bestSymbol != nil && cur.bestSymbol != prev.bestSymbol) ? cur.bestSymbol : nil,
            fastestChangedTo: (cur.fastestSymbol != nil && cur.fastestSymbol != prev.fastestSymbol) ? cur.fastestSymbol : nil)
    }

    nonisolated static func lastDelta(_ series: [VelocitySnapshot]) -> Double? {
        let s = series.sorted { $0.day < $1.day }
        guard s.count >= 2 else { return nil }
        return s[s.count - 1].weeklyR - s[s.count - 2].weeklyR
    }

    /// Recent-half mean vs first-half mean of weekly-R, with a flat band. nil under 4 days.
    nonisolated static func trend(_ series: [VelocitySnapshot], band: Double = 0.25) -> VelocityHistoryTrend? {
        let vals = series.sorted { $0.day < $1.day }.map(\.weeklyR)
        guard vals.count >= 4 else { return nil }
        let half = vals.count / 2
        let early = vals.prefix(half), recent = vals.suffix(vals.count - half)
        let ea = early.reduce(0, +) / Double(early.count)
        let ra = recent.reduce(0, +) / Double(recent.count)
        let dir: VelocityHistoryTrend.Direction = (ra - ea) > band ? .rising : ((ra - ea) < -band ? .fading : .flat)
        return VelocityHistoryTrend(earlyAvg: ea, recentAvg: ra, direction: dir)
    }
}

@MainActor
final class StockSageVelocityHistoryStore: ObservableObject {
    static let shared = StockSageVelocityHistoryStore()
    @Published private(set) var series: [VelocitySnapshot] = []
    private let key: String
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, key: String = "velocityHistory.v1") {
        self.defaults = defaults
        self.key = key
        load()
    }

    func record(weeklyR: Double, bestSymbol: String? = nil, fastestSymbol: String? = nil) {
        series = StockSageVelocityHistory.record(series, day: Self.dayKey(Date()), weeklyR: weeklyR,
                                                 bestSymbol: bestSymbol, fastestSymbol: fastestSymbol)
        save()
    }

    var trend: VelocityHistoryTrend? { StockSageVelocityHistory.trend(series) }
    var lastDelta: Double? { StockSageVelocityHistory.lastDelta(series) }
    var change: VelocityChange? { StockSageVelocityHistory.changeSinceLast(series) }

    nonisolated static func dayKey(_ date: Date) -> String {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    private func load() {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([VelocitySnapshot].self, from: data) else { return }
        series = decoded
    }

    private func save() {
        if let data = defaults.data(forKey: key),
           let disk = try? JSONDecoder().decode([VelocitySnapshot].self, from: data) {
            let mine = Set(series.map(\.day))
            var merged = series
            for d in disk where !mine.contains(d.day) { merged.append(d) }
            merged.sort { $0.day < $1.day }
            if merged.count > 60 { merged = Array(merged.suffix(60)) }
            series = merged
        }
        if let data = try? JSONEncoder().encode(series) { defaults.set(data, forKey: key) }
    }
}
