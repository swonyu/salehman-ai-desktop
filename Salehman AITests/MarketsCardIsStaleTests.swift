import Testing
import Foundation
@testable import Salehman_AI

// MARK: - cardIsStale per-card staleness predicate (POST2420-COPY item 1, 2026-07-08;

struct MarketsCardIsStaleTests {
    typealias M = MarketsView
    private static let now = Date(timeIntervalSince1970: 1_000_000)

    @Test func straddlesTheFourHourBoundary() {

        let threeH59m = Self.now.addingTimeInterval(-(3 * 3600 + 59 * 60))
        #expect(M.cardIsStale(generatedAt: threeH59m, now: Self.now) == false)

        let exactly4h = Self.now.addingTimeInterval(-(4 * 3600))
        #expect(M.cardIsStale(generatedAt: exactly4h, now: Self.now) == false)

        let fourH01m = Self.now.addingTimeInterval(-(4 * 3600 + 1 * 60))
        #expect(M.cardIsStale(generatedAt: fourH01m, now: Self.now) == true)
    }

    @Test func nilGeneratedAtIsNeverStale() {

        #expect(M.cardIsStale(generatedAt: nil, now: Self.now) == false)
    }

    @Test func veryOldAndVeryFreshAreUnambiguous() {

        #expect(M.cardIsStale(generatedAt: Self.now.addingTimeInterval(-60), now: Self.now) == false)

        #expect(M.cardIsStale(generatedAt: Self.now.addingTimeInterval(-24 * 3600), now: Self.now) == true)
    }

    // MARK: priceAsOf axis (derive_priceasof.swift: now dayKey == 11; a same-UTC-day priceAsOf

    @Test func todayLivePriceAsOfIsNotStaleViaThatAxis() {

        let freshGeneratedAt = Self.now.addingTimeInterval(-60)

        let todayAsOf = Self.now.addingTimeInterval(-3600)
        #expect(M.cardIsStale(generatedAt: freshGeneratedAt, now: Self.now, priceAsOf: todayAsOf) == false)
    }

    @Test func severalDaysOldPriceAsOfIsStaleEvenWithFreshGeneratedAt() {

        let freshGeneratedAt = Self.now.addingTimeInterval(-60)
        let staleAsOf = Self.now.addingTimeInterval(-5 * 24 * 3600)
        #expect(M.cardIsStale(generatedAt: freshGeneratedAt, now: Self.now, priceAsOf: staleAsOf) == true)
    }

    @Test func nilPriceAsOfIsNeverStaleViaThatAxis() {

        let freshGeneratedAt = Self.now.addingTimeInterval(-60)
        #expect(M.cardIsStale(generatedAt: freshGeneratedAt, now: Self.now, priceAsOf: nil) == false)

        #expect(M.cardIsStale(generatedAt: freshGeneratedAt, now: Self.now) == false)
    }

    @Test func staleGeneratedAtStillStalesEvenWithLivePriceAsOf() {

        let staleGeneratedAt = Self.now.addingTimeInterval(-24 * 3600)
        let todayAsOf = Self.now.addingTimeInterval(-3600)
        #expect(M.cardIsStale(generatedAt: staleGeneratedAt, now: Self.now, priceAsOf: todayAsOf) == true)
    }
}
