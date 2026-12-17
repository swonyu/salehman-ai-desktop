import Testing
import Foundation
@testable import Salehman_AI

// MARK: - sourceTagLabel per-idea provenance tag (F-round-j FIX 2, 2026-07-09)

struct MarketsSourceTagLabelTests {
    typealias M = MarketsView
    private static let now = Date(timeIntervalSince1970: 1_000_000)

    @Test func sampleWinsOverEverything() {

        #expect(M.sourceTagLabel(isSampleData: true, loadedFromCache: true, priceAsOf: Self.now, now: Self.now) == "sample")
        #expect(M.sourceTagLabel(isSampleData: true, loadedFromCache: false, priceAsOf: nil, now: Self.now) == "sample")
    }

    @Test func cachedWinsOverLivePriceAsOf() {

        #expect(M.sourceTagLabel(isSampleData: false, loadedFromCache: true, priceAsOf: Self.now, now: Self.now) == "cached")
        #expect(M.sourceTagLabel(isSampleData: false, loadedFromCache: true, priceAsOf: nil, now: Self.now) == "cached")
    }

    @Test func nilPriceAsOfOnALiveBoardRendersNothing() {

        #expect(M.sourceTagLabel(isSampleData: false, loadedFromCache: false, priceAsOf: nil, now: Self.now) == nil)
    }

    @Test func liveAgeStraddlesTheMinuteBoundary() {

        let fiftyNineS = Self.now.addingTimeInterval(-59)
        #expect(M.sourceTagLabel(isSampleData: false, loadedFromCache: false, priceAsOf: fiftyNineS, now: Self.now) == "Yahoo · just now")

        let sixtyS = Self.now.addingTimeInterval(-60)
        #expect(M.sourceTagLabel(isSampleData: false, loadedFromCache: false, priceAsOf: sixtyS, now: Self.now) == "Yahoo · 1m")

        let twelveMin = Self.now.addingTimeInterval(-12 * 60)
        #expect(M.sourceTagLabel(isSampleData: false, loadedFromCache: false, priceAsOf: twelveMin, now: Self.now) == "Yahoo · 12m")
    }

    @Test func liveAgeStraddlesTheHourBoundary() {

        let justUnderHour = Self.now.addingTimeInterval(-3599)
        #expect(M.sourceTagLabel(isSampleData: false, loadedFromCache: false, priceAsOf: justUnderHour, now: Self.now) == "Yahoo · 59m")

        let exactlyHour = Self.now.addingTimeInterval(-3600)
        #expect(M.sourceTagLabel(isSampleData: false, loadedFromCache: false, priceAsOf: exactlyHour, now: Self.now) == "Yahoo · 1h")
    }

    @Test func liveAgeStraddlesTheDayBoundary() {

        let justUnderDay = Self.now.addingTimeInterval(-86_399)
        #expect(M.sourceTagLabel(isSampleData: false, loadedFromCache: false, priceAsOf: justUnderDay, now: Self.now) == "Yahoo · 23h")

        let exactlyDay = Self.now.addingTimeInterval(-86_400)
        #expect(M.sourceTagLabel(isSampleData: false, loadedFromCache: false, priceAsOf: exactlyDay, now: Self.now) == "Yahoo · 1d")
    }
}
