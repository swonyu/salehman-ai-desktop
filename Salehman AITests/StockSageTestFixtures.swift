import Foundation
@testable import Salehman_AI

// MARK: - SageFix — shared, RNG-free StockSage test fixtures

enum SageFix {

    // MARK: Series — closed-form price patterns

    enum Series {
        case cleanUptrend
        case momentumCrash
        case rangeBound
        case approaching52wHigh
        case fallingKnife
        case flat

        func close(_ i: Int) -> Double {
            switch self {
            case .cleanUptrend:       return 100.0 + 1.0 * Double(i)
            case .momentumCrash:      return i <= 200 ? 100.0 + Double(i)
                                                      : 300.0 - 2.0 * Double(i - 200)
            case .rangeBound:         return 100.0 + 5.0 * sin(2.0 * Double.pi * Double(i) / 20.0)
            case .approaching52wHigh: return 100.0 + 0.2 * Double(i)
            case .fallingKnife:       return 300.0 - 0.5 * Double(i)
            case .flat:               return 100.0
            }
        }
    }

    static func history(_ pattern: Series, bars: Int) -> StockSagePriceHistory {
        precondition(bars >= 0, "bars must be non-negative")
        let closes = (0..<bars).map { pattern.close($0) }

        let highs: [Double] = closes.enumerated().map { i, c in
            let delta = i == 0 ? 0.0 : abs(c - closes[i - 1])
            return c + Swift.max(0.5, delta)
        }
        let lows: [Double] = closes.enumerated().map { i, c in
            let delta = i == 0 ? 0.0 : abs(c - closes[i - 1])
            return c - Swift.max(0.5, delta)
        }
        let opens = closes
        let volumes = Array(repeating: 1_000_000.0, count: bars)

        let anchor = Date(timeIntervalSince1970: 1_735_689_600)
        let dates = (0..<bars).map { anchor.addingTimeInterval(Double($0) * 86_400) }
        return StockSagePriceHistory(symbol: "FIX",
                                     dates: dates, opens: opens, highs: highs,
                                     lows: lows, closes: closes, volumes: volumes)
    }

    // MARK: idea — closed-form per-idea builder

    static func idea(_ symbol: String,
                     conviction: Double,
                     action: TradeAdvice.Action = .buy,
                     regime: TradeAdvice.Regime = .bullTrend,
                     rr: Double? = 2.0,
                     price: Double = 100.0,
                     riskDistance: Double = 10.0) -> StockSageIdea {
        let stop: Double?
        let target: Double?
        if let rr {
            let isShort = (action == .sell || action == .reduce)
            if isShort {

                stop   = price + riskDistance
                target = price - rr * riskDistance
            } else {

                stop   = price - riskDistance
                target = price + rr * riskDistance
            }
        } else {
            stop = nil
            target = nil
        }
        return StockSageIdea(
            symbol: symbol, market: symbol, price: price,
            advice: TradeAdvice(action: action, conviction: conviction, regime: regime,
                                rationale: [], stopPrice: stop, targetPrice: target,
                                suggestedWeight: 0.05, caveat: "x"),
            spark: [])
    }
}
