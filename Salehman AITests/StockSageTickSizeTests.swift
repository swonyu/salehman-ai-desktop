import Testing
import Foundation
@testable import Salehman_AI

@MainActor
struct StockSageTickSizeTests {
    typealias T = StockSageTickSize

    @Test func tickBandsMatchTheSourcedTableAtEveryBoundary() {
        #expect(T.tadawulTick(forPrice: 24.99) == 0.01)
        #expect(T.tadawulTick(forPrice: 25.00) == 0.02)
        #expect(T.tadawulTick(forPrice: 49.98) == 0.02)
        #expect(T.tadawulTick(forPrice: 50.00) == 0.05)
        #expect(T.tadawulTick(forPrice: 99.95) == 0.05)
        #expect(T.tadawulTick(forPrice: 100.00) == 0.10)
        #expect(T.tadawulTick(forPrice: 249.90) == 0.10)
        #expect(T.tadawulTick(forPrice: 250.00) == 0.20)
        #expect(T.tadawulTick(forPrice: 499.80) == 0.20)
        #expect(T.tadawulTick(forPrice: 500.00) == 0.50)
    }

    @Test func roundsToTheNearestPlaceableTick() {
        #expect(abs(T.tadawulRounded(28.63) - 28.64) < 1e-9)
        #expect(abs(T.tadawulRounded(101.37) - 101.4) < 1e-9)
        #expect(abs(T.tadawulRounded(9.876) - 9.88) < 1e-9)
        #expect(T.tadawulAligned(28.64))
        #expect(!T.tadawulAligned(28.63))
        #expect(T.tadawulAligned(101.4))
    }

    @Test func placeabilityNoteFiresOnlyForMisalignedTadawulLegs() {

        #expect(T.placeabilityNote(symbol: "AAPL", entry: 187.334, stop: 180.111, target: 200.999) == nil)

        #expect(T.placeabilityNote(symbol: "2222.SR", entry: 28.64, stop: 27.50, target: 31.20) == nil)

        let note = T.placeabilityNote(symbol: "2222.SR", entry: 29.00, stop: 28.63, target: 31.20)
        #expect(note != nil)
        #expect(note!.contains("stop 28.63 → place as 28.64 (0.02 tick)"))
        #expect(!note!.contains("target 31.20 →"))
    }

    @Test func evaluatesLegsAtDisplayPrecisionWithPerLegTicks() {
        #expect(T.placeabilityNote(symbol: "4001.SR", entry: 23.456, stop: 19.784, target: 24.999) == nil)
        let one = T.placeabilityNote(symbol: "2222.SR", entry: 29.00, stop: 28.634, target: 31.20)
        #expect(one != nil)
        #expect(one!.contains("stop 28.63 → place as 28.64 (0.02 tick)"))
        let cross = T.placeabilityNote(symbol: "1120.SR", entry: 49.97, stop: nil, target: 52.03)
        #expect(cross != nil)
        #expect(cross!.contains("entry 49.97 → place as 49.98 (0.02 tick)"))
        #expect(cross!.contains("target 52.03 → place as 52.05 (0.05 tick)"))
    }

    @Test func tadawulSessionLineAppearsForTrendingSRNames() {
        let sr = StockSageExecutionTiming.sessionNote(action: .buy, regime: .bullTrend, symbol: "2222.SR")
        #expect(sr != nil)
        #expect(sr!.contains("Sun–Thu"))
        #expect(sr!.contains("10:00–15:00"))
        let usSession = StockSageExecutionTiming.sessionNote(action: .buy, regime: .bullTrend, symbol: "AAPL")
        #expect(usSession != nil && !usSession!.contains("Sun–Thu"))
        #expect(StockSageExecutionTiming.sessionNote(action: .buy, regime: .range, symbol: "2222.SR") == nil)
    }

    @Test func exitPlaceabilityNoteFiresOnlyForOffGridSRExits() {
        #expect(T.exitPlaceabilityNote(symbol: "AAPL", exit: 33.01) == nil)
        #expect(T.exitPlaceabilityNote(symbol: "2222.SR", exit: 33.00) == nil)
        #expect(T.exitPlaceabilityNote(symbol: "2222.SR", exit: 23.456) == nil)
        let n1 = T.exitPlaceabilityNote(symbol: "2222.SR", exit: 33.01)
        #expect(n1 != nil)
        #expect(n1!.contains("33.01") && n1!.contains("33.00") && n1!.contains("0.02 tick"))
        let n2 = T.exitPlaceabilityNote(symbol: "2222.SR", exit: 100.07)
        #expect(n2 != nil)
        #expect(n2!.contains("100.07") && n2!.contains("100.10") && n2!.contains("0.10 tick"))
    }
}
