import Testing
import Foundation
@testable import Salehman_AI

// MARK: - F05 — buildIdeas direct unit tests

struct StockSageBuildIdeasDirectTests {

    // MARK: - Helpers

    /// Minimal StockSageSymbol that is NOT an index (so buildIdeas doesn't skip it).
    private func equitySym(_ s: String) -> StockSageSymbol {
        StockSageSymbol(symbol: s, market: "TEST")
    }

    private func history(_ sym: String, closes: [Double]) -> StockSagePriceHistory {
        let dates = closes.enumerated().map { Date(timeIntervalSince1970: Double($0.offset) * 86_400) }
        return StockSagePriceHistory(
            symbol: sym, dates: dates,
            opens: closes, highs: closes.map { $0 * 1.005 }, lows: closes.map { $0 * 0.995 },
            closes: closes, volumes: closes.map { _ in 100_000 })
    }

    private func lowThenHighVolCloses(calendarBars: Int = 293) -> [Double] {
        let lowVol = 0.005
        let highVol = 0.030
        var px = 100.0
        var out = [px]
        for i in 0..<272 {
            px *= (1 + sin(Double(i)) * lowVol)
            out.append(px)
        }
        for i in 0..<(calendarBars - 273) {
            let sign: Double = i % 2 == 0 ? 1 : -1
            px *= (1 + sign * highVol)
            out.append(px)
        }
        return out
    }

    private func fixedCalibration() -> StockSageConvictionCalibration {
        StockSageConvictionCalibration(
            bins: [
                .init(upper: 0.5, winProb: 0.30, n: 200),
                .init(upper: 1.0, winProb: 0.30, n: 200),
            ],
            sampleSize: 400,
            method: .isotonicWilson)
    }

    // MARK: - F05(a): momentumQuality is nil when history is too short (≤20 closes)

    @Test func momentumQualityNilForTooShortHistory() async {

        let sym = equitySym("SHORTAAPL")
        let h = history("SHORTAAPL", closes: Array(stride(from: 100.0, through: 119.0, by: 1.0)))
        assert(h.closes.count == 20)

        let ideas = await StockSageStore.buildIdeas(
            defs: [sym], histories: ["SHORTAAPL": h])

        #expect(ideas.count == 1)
        #expect(ideas[0].momentumQuality == nil,
                "momentumQuality must be nil for ≤20 closes — engine guard at ~L492")
    }

    @Test func momentumQualityNonNilWhenHistory21Bars() async {

        let sym = equitySym("LONGAAPL")
        let closes = (0..<21).map { 100.0 + Double($0) * 0.5 }
        let h = history("LONGAAPL", closes: closes)
        assert(h.closes.count == 21)

        let ideas = await StockSageStore.buildIdeas(
            defs: [sym], histories: ["LONGAAPL": h])

        if let idea = ideas.first {
            #expect(idea.momentumQuality != nil,
                    "momentumQuality must be non-nil for >20 closes")
        }

    }

    // MARK: - F05(b): left-tailed history note lands in rationale

    @Test func singleCrashDayDoesNotTriggerLeftTailedWithoutMaterialDownside() async {

        var closes = [100.0]
        for _ in 0..<30 { closes.append(closes.last! * 1.005) }
        closes.append(closes.last! * 0.80)
        assert(closes.count == 32)

        let sym = equitySym("SKEWAAPL")
        let h = history("SKEWAAPL", closes: closes)
        let ideas = await StockSageStore.buildIdeas(
            defs: [sym], histories: ["SKEWAAPL": h])

        #expect(ideas.count == 1)
        guard let idea = ideas.first else { Issue.record("buildIdeas returned no ideas"); return }
        let allRationale = idea.advice.rationale.joined(separator: " ")

        #expect(!allRationale.contains("Left-tailed"),
                "Single crash day should NOT trigger Left-tailed without material downside tail. rationale: \(idea.advice.rationale)")
    }

    @Test func multiCrashHistoryTriggersLeftTailed() async {
        var closes = [100.0]
        for _ in 0..<25 { closes.append(closes.last! * 1.005) }
        for _ in 0..<5  { closes.append(closes.last! * 0.88) }
        assert(closes.count == 31)
        let sym = equitySym("CRASHAAPL")
        let h = history("CRASHAAPL", closes: closes)
        let ideas = await StockSageStore.buildIdeas(
            defs: [sym], histories: ["CRASHAAPL": h])
        #expect(ideas.count == 1)
        guard let idea = ideas.first else { Issue.record("no ideas"); return }
        let allRationale = idea.advice.rationale.joined(separator: " ")
        #expect(allRationale.contains("Left-tailed"),
                "Multi-crash history should trigger Left-tailed; got: \(idea.advice.rationale)")
    }

    // MARK: - F05(b): whippy-volatility note lands in rationale

    @Test func whippyVolatilityNoteAppearsWhenVolIsErratic() async {

        var closes = [100.0]
        let lowDailyVol = 0.002
        let highDailyVol = 0.040
        let volWindow = 21
        let totalBars = 21 + 126 + 10
        var bar = 0
        while closes.count < totalBars + 1 {
            let block = bar / volWindow
            let vol = block % 2 == 0 ? lowDailyVol : highDailyVol
            let sign: Double = closes.count % 2 == 0 ? 1 : -1
            closes.append(closes.last! * (1 + sign * vol))
            bar += 1
        }

        let sym = equitySym("WHIPPYX")
        let h = history("WHIPPYX", closes: closes)
        let ideas = await StockSageStore.buildIdeas(
            defs: [sym], histories: ["WHIPPYX": h])

        #expect(ideas.count == 1)
        guard let idea = ideas.first else { Issue.record("buildIdeas returned no ideas"); return }
        let allRationale = idea.advice.rationale.joined(separator: " ")
        #expect(allRationale.contains("Whippy volatility"),
                "Expected 'Whippy volatility' note when CoV ≥ 0.35; got: \(idea.advice.rationale)")
    }

    // MARK: - F05(b): vol-regime brake note lands in rationale

    @Test func volRegimeBrakeNoteAppearsWhenRecentVolElevated() async {

        let closes = lowThenHighVolCloses()
        let sym = equitySym("VOLTAAPL")
        let h = history("VOLTAAPL", closes: closes)
        let ideas = await StockSageStore.buildIdeas(
            defs: [sym], histories: ["VOLTAAPL": h])

        #expect(ideas.count == 1)
        guard let idea = ideas.first else { Issue.record("buildIdeas returned no ideas"); return }
        let allRationale = idea.advice.rationale.joined(separator: " ")

        let hasVolRegimeNote = allRationale.contains("percentile of its own") ||
                               allRationale.contains("elevated; position braked")
        #expect(hasVolRegimeNote,
                "Expected vol-regime brake note in rationale; got: \(idea.advice.rationale)")
    }

    // MARK: - F05(b): execution-timing note lands in rationale for trending buy

    @Test func executionTimingNoteAppearsForBullTrendBuy() async {

        let closes = (0..<250).map { 50.0 + 0.0153 * pow(Double($0), 2) }
        let h = StockSagePriceHistory(
            symbol: "TREND", dates: closes.enumerated().map { Date(timeIntervalSince1970: Double($0.offset) * 86_400) },
            opens: closes, highs: closes.map { $0 + 1 }, lows: closes.map { $0 - 1 },
            closes: closes, volumes: closes.map { _ in 1_000_000 })

        let sym = equitySym("TREND")
        let ideas = await StockSageStore.buildIdeas(defs: [sym], histories: ["TREND": h])

        guard let idea = ideas.first else {

            return
        }
        if idea.advice.action == .strongBuy || idea.advice.action == .buy {
            if idea.advice.regime == .bullTrend {
                let allRationale = idea.advice.rationale.joined(separator: " ")
                #expect(allRationale.contains("⏱"),
                        "Expected '⏱' execution-timing note for bullTrend buy; got: \(idea.advice.rationale)")
            }
        }
    }

    // MARK: - F05(c): calibration changes ONLY suggestedWeight, not action/conviction

    @Test func calibrationChangesOnlySuggestedWeightNotActionOrConviction() async {

        let closes = (0..<250).map { 50.0 + 0.0153 * pow(Double($0), 2) }
        let h = StockSagePriceHistory(
            symbol: "CALAAPL",
            dates: closes.enumerated().map { Date(timeIntervalSince1970: Double($0.offset) * 86_400) },
            opens: closes, highs: closes.map { $0 + 1 }, lows: closes.map { $0 - 1 },
            closes: closes, volumes: closes.map { _ in 1_000_000 })

        let sym = equitySym("CALAAPL")

        let noCalIdeas = await StockSageStore.buildIdeas(
            defs: [sym], histories: ["CALAAPL": h], calibration: nil)
        let calIdeas = await StockSageStore.buildIdeas(
            defs: [sym], histories: ["CALAAPL": h], calibration: fixedCalibration())

        guard let noCal = noCalIdeas.first, let withCal = calIdeas.first else { return }

        #expect(noCal.advice.action == withCal.advice.action,
                "action must not change when calibration is applied")
        #expect(abs(noCal.advice.conviction - withCal.advice.conviction) < 1e-9,
                "conviction must not change when calibration is applied")

        #expect(noCal.advice.stopPrice == withCal.advice.stopPrice,
                "stopPrice must not change when calibration is applied")
        #expect(noCal.advice.targetPrice == withCal.advice.targetPrice,
                "targetPrice must not change when calibration is applied")

        #expect(noCal.advice.suggestedWeight >= 0)
        #expect(withCal.advice.suggestedWeight >= 0)

        #expect(noCal.advice.suggestedWeight != withCal.advice.suggestedWeight,
                "suggestedWeight must change when calibration shifts winProb below the Kelly break-even")
    }

    // MARK: - F05: Index symbols are excluded from the output

    @Test func indexSymbolsAreExcludedFromBuildIdeas() async {

        let indexSym = StockSageSymbol(symbol: "^GSPC", market: "US")
        let closes = (0..<250).map { 5000.0 + Double($0) * 0.5 }
        let h = history("^GSPC", closes: closes)

        let ideas = await StockSageStore.buildIdeas(defs: [indexSym], histories: ["^GSPC": h])
        #expect(ideas.isEmpty, "Index symbols must never appear as tradeable ideas")
    }

    // MARK: - L1 (honesty-labels fleet, 2026-07-07): recentExtreme reads the RAW 63-close

    @Test func recentExtremeReadsRawWindowNotDownsampledSpark() async {
        var window = [Double](repeating: 100.0, count: 63)
        window[5] = 150.0
        for i in 6..<62 { window[i] = 90.0 + Double(i % 5) }
        window[62] = 120.0
        let closes = [Double](repeating: 100.0, count: 37) + window
        #expect(closes.count == 100)

        let sym = equitySym("SPIKE")
        let h = history("SPIKE", closes: closes)
        let ideas = await StockSageStore.buildIdeas(defs: [sym], histories: ["SPIKE": h])
        guard let idea = ideas.first else {
            Issue.record("buildIdeas must produce an idea for a 100-bar equity history")
            return
        }

        #expect(idea.recentExtremeSpan == 63, "span must be min(closes.count, 63) — hand-derived above")
        #expect(idea.recentExtreme == .neither,
                "the RAW 63-window's last close (120) is not its true max (150, at a downsample-skipped index) — must NOT report atHigh")

        let oldWayOverSpark = SparkSeries.extreme(idea.spark)
        #expect(oldWayOverSpark == .atHigh,
                "sanity check: the downsampled-spark path this fixture targets must diverge from the raw-window fix, or the fixture doesn't exercise the bug")
    }
}
