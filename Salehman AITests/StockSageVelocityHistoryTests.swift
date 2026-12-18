import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Velocity history (pure)

struct StockSageVelocityHistoryTests {

    private func snaps(_ rs: [Double]) -> [VelocitySnapshot] {
        rs.enumerated().map { VelocitySnapshot(day: String(format: "2026-06-%02d", $0.offset + 1), weeklyR: $0.element) }
    }

    @Test func recordReplacesSameDayAndCaps() {
        var s = StockSageVelocityHistory.record([], day: "2026-06-01", weeklyR: 2.0)
        s = StockSageVelocityHistory.record(s, day: "2026-06-01", weeklyR: 3.0)
        #expect(s.count == 1)
        #expect(s[0].weeklyR == 3.0)
        s = StockSageVelocityHistory.record(s, day: "2026-06-02", weeklyR: 4.0, maxDays: 2)
        s = StockSageVelocityHistory.record(s, day: "2026-06-03", weeklyR: 5.0, maxDays: 2)
        #expect(s.count == 2)
        #expect(s.map(\.day) == ["2026-06-02", "2026-06-03"])
    }

    @Test func changeSinceLastNamesTheMover() {
        let prev = VelocitySnapshot(day: "2026-06-01", weeklyR: 1.0, bestSymbol: "AAPL", fastestSymbol: "AAPL")
        let cur = VelocitySnapshot(day: "2026-06-02", weeklyR: 2.5, bestSymbol: "BTC-USD", fastestSymbol: "AAPL")
        let c = StockSageVelocityHistory.changeSinceLast([prev, cur])!
        #expect(abs(c.weeklyRDelta - 1.5) < 1e-9)
        #expect(c.bestChangedTo == "BTC-USD")
        #expect(c.fastestChangedTo == nil)
        #expect(StockSageVelocityHistory.changeSinceLast([prev]) == nil)
    }

    @Test func snapshotDecodesLegacyJSONWithoutSymbols() throws {

        let legacy = #"{"day":"2026-06-01","weeklyR":2.0}"#.data(using: .utf8)!
        let s = try JSONDecoder().decode(VelocitySnapshot.self, from: legacy)
        #expect(s.weeklyR == 2.0)
        #expect(s.bestSymbol == nil)
        #expect(s.fastestSymbol == nil)
    }

    @Test func lastDeltaIsLatestMinusPrevious() {
        #expect(abs(StockSageVelocityHistory.lastDelta(snaps([1, 3]))! - 2) < 1e-9)
        #expect(abs(StockSageVelocityHistory.lastDelta(snaps([3, 1]))! - (-2)) < 1e-9)
        #expect(StockSageVelocityHistory.lastDelta(snaps([5])) == nil)
    }

    @Test func trendComparesRecentHalfToEarly() {
        #expect(StockSageVelocityHistory.trend(snaps([1, 1, 3, 3]))?.direction == .rising)
        #expect(StockSageVelocityHistory.trend(snaps([3, 3, 1, 1]))?.direction == .fading)
        #expect(StockSageVelocityHistory.trend(snaps([2, 2, 2, 2]))?.direction == .flat)
        #expect(StockSageVelocityHistory.trend(snaps([1, 2, 3])) == nil)

        #expect(StockSageVelocityHistory.trend(snaps([1, 1, 3, 3, 3]))?.direction == .rising)
        let t = StockSageVelocityHistory.trend(snaps([1, 1, 3, 3]))!
        #expect(abs(t.earlyAvg - 1) < 1e-9)
        #expect(abs(t.recentAvg - 3) < 1e-9)
        #expect(abs(t.delta - 2) < 1e-9)
    }

    // MARK: store save() day-key union (2026-07-09 C8 — a second app instance's stale

    @Test func staleProcessSaveCannotDeleteAnotherDaysSnapshot() throws {
        let suite = "velocity.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let b = StockSageVelocityHistoryStore(defaults: defaults, key: "velocityHistory.v1")

        let old = [VelocitySnapshot(day: "2026-07-01", weeklyR: 1.5, bestSymbol: "OLD", fastestSymbol: nil)]
        defaults.set(try JSONEncoder().encode(old), forKey: "velocityHistory.v1")

        b.record(weeklyR: 2.0)
        let final = StockSageVelocityHistoryStore(defaults: defaults, key: "velocityHistory.v1")
        #expect(final.series.contains { $0.day == "2026-07-01" && $0.weeklyR == 1.5 })
        #expect(final.series.contains { $0.day == StockSageVelocityHistoryStore.dayKey(Date()) && $0.weeklyR == 2.0 })
        #expect(final.series == final.series.sorted { $0.day < $1.day })
    }
}
