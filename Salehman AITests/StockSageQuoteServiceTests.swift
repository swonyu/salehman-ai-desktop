import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Quote feed parsing — only-real-data validity guards

struct StockSageQuoteServiceParsingTests {

    @Test func parseChartCapturesMarketTimeWhenPresent() {
        let withTime = #"{"chart":{"result":[{"meta":{"symbol":"AAPL","regularMarketPrice":150,"previousClose":148,"regularMarketTime":1700000000}}]}}"#
        let q = StockSageQuoteService.parseChart(Data(withTime.utf8))
        #expect(q?.price == 150)
        #expect(q?.marketTime == Date(timeIntervalSince1970: 1_700_000_000))

        let noTime = #"{"chart":{"result":[{"meta":{"symbol":"AAPL","regularMarketPrice":150,"previousClose":148}}]}}"#
        let q2 = StockSageQuoteService.parseChart(Data(noTime.utf8))
        #expect(q2?.price == 150 && q2?.marketTime == nil)
    }

    @Test func parseChartFlagsANewListingOnlyWhenTheFallbackActuallyFired() {

        let noClose = #"{"chart":{"result":[{"meta":{"symbol":"IPOX","regularMarketPrice":42}}]}}"#
        let q = StockSageQuoteService.parseChart(Data(noClose.utf8))
        #expect(q?.previousClose == 42 && q?.isNewListing == true)

        let genuinelyFlat = #"{"chart":{"result":[{"meta":{"symbol":"AAPL","regularMarketPrice":150,"previousClose":150}}]}}"#
        let q2 = StockSageQuoteService.parseChart(Data(genuinelyFlat.utf8))
        #expect(q2?.previousClose == 150 && q2?.isNewListing == false)

        let indexFallback = #"{"chart":{"result":[{"meta":{"symbol":"^GSPC","regularMarketPrice":5000,"chartPreviousClose":4950}}]}}"#
        let q3 = StockSageQuoteService.parseChart(Data(indexFallback.utf8))
        #expect(q3?.previousClose == 4950 && q3?.isNewListing == false)
    }

    @Test func parseChartTreatsNonPositivePreviousCloseAsMissing() {

        let zeroClose = #"{"chart":{"result":[{"meta":{"symbol":"ZERO","regularMarketPrice":88,"previousClose":0}}]}}"#
        let qZero = StockSageQuoteService.parseChart(Data(zeroClose.utf8))
        #expect(qZero?.previousClose == 88 && qZero?.isNewListing == true)

        let negClose = #"{"chart":{"result":[{"meta":{"symbol":"NEG","regularMarketPrice":30,"previousClose":-5}}]}}"#
        let qNeg = StockSageQuoteService.parseChart(Data(negClose.utf8))
        #expect(qNeg?.previousClose == 30 && qNeg?.isNewListing == true)

        let nanClose = #"{"chart":{"result":[{"meta":{"symbol":"NANX","regularMarketPrice":15,"previousClose":"nan"}}]}}"#
        let qNan = StockSageQuoteService.parseChart(Data(nanClose.utf8))
        #expect(qNan?.previousClose == 15 && qNan?.isNewListing == true)

        let normal = #"{"chart":{"result":[{"meta":{"symbol":"OK","regularMarketPrice":100,"previousClose":95}}]}}"#
        let qOk = StockSageQuoteService.parseChart(Data(normal.utf8))
        #expect(qOk?.previousClose == 95 && qOk?.isNewListing == false)
    }

    @Test func parseHistoryRejectsNonPositiveBars() {

        let json = """
        {"chart":{"result":[{"timestamp":[1,2,3,4],
          "indicators":{"quote":[{
            "open":[10,11,12,13],
            "high":[11,12,13,14],
            "low":[9,10,11,-1],
            "close":[10,0,12,13],
            "volume":[100,100,100,100]}]}}]}}
        """
        let h = StockSageQuoteService.parseHistory(Data(json.utf8), symbol: "TEST")
        #expect(h != nil)
        if let h {
            #expect(h.closes.count == 2)
            #expect(h.closes.allSatisfy { $0 > 0 })
            #expect(h.closes == [10, 12])
        }

        let bad = """
        {"chart":{"result":[{"timestamp":[1,2],
          "indicators":{"quote":[{"open":[1,1],"high":[1,1],"low":[1,1],"close":[0,-5],"volume":[0,0]}]}}]}}
        """
        #expect(StockSageQuoteService.parseHistory(Data(bad.utf8), symbol: "X") == nil)
    }
}
