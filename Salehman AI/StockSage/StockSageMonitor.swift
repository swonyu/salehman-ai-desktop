import Foundation
import UserNotifications

// MARK: - StockSageMonitor

@MainActor
final class StockSageMonitor {
    static let shared = StockSageMonitor()
    private init() {}

    private var task: Task<Void, Never>?
    private(set) var isRunning = false

    static let watchlistOnlyKey = "marketsWatchlistOnly"

    private var lastAlerted: [String: StockSageRecommendation] = [:]

    private var lastIdeaPrice: [String: Double] = [:]

    enum MonitorError: LocalizedError {
        case alreadyRunning
        var errorDescription: String? {
            switch self {
            case .alreadyRunning: return "StockSage monitor is already running."
            }
        }
    }

    func start(interval: TimeInterval = 45, firstCycleDelay: TimeInterval = 20) throws {
        guard !isRunning else { throw MonitorError.alreadyRunning }
        isRunning = true
        requestNotificationPermission()

        task = Task { [weak self] in

            try? await Task.sleep(for: .seconds(Int(firstCycleDelay)))
            while !Task.isCancelled {

                let watch = StockSageStore.shared.userSymbols
                let scoped = UserDefaults.standard.bool(forKey: StockSageMonitor.watchlistOnlyKey) && !watch.isEmpty
                if scoped {
                    await self?.runWatchlistCycle(watch)
                } else {

                    await StockSageStore.shared.refresh(scope: .core)

                    guard !Task.isCancelled else { break }
                    await self?.runCycle()
                }

                let stressed = await MemoryManager.shared.concurrencyLimit() <= 1
                let delay = stressed ? interval * 2 : interval
                try? await Task.sleep(for: .seconds(Int(delay)))
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        isRunning = false
    }

    deinit { task?.cancel() }

    @discardableResult
    func runCycle(notify: Bool = true) async -> [StockSageSignal] {

        let store = StockSageStore.shared
        let liveNotify = notify && !store.isSampleData && !store.loadedFromCache
        var strong: [StockSageSignal] = []
        var nowStrong: [String: StockSageRecommendation] = [:]
        for symbol in store.fetchAllSymbols() {

            guard !Task.isCancelled else { break }
            guard let signal = StockSageSignalEngine.generateSignal(for: symbol) else { continue }
            guard signal.recommendation == .strongBuy || signal.recommendation == .strongSell else { continue }
            strong.append(signal)

            let fresh = !symbol.isStale()
            if fresh { nowStrong[signal.symbol] = signal.recommendation }

            if liveNotify, Self.shouldPushStrongSignal(recommendation: signal.recommendation,
                                                        lastAlerted: lastAlerted[signal.symbol],
                                                        isFresh: fresh) {
                await sendAlert(signal: signal, market: symbol.market)
            }
        }

        if liveNotify, !Task.isCancelled { for (sym, rec) in nowStrong { lastAlerted[sym] = rec } }
        if notify, !Task.isCancelled {
            await checkPriceAlerts()

            if liveNotify {
                var freshPrices: [String: Double] = [:]
                for symbol in store.fetchAllSymbols() {
                    guard !symbol.isStale(), let p = symbol.latest?.price, p > 0 else { continue }
                    freshPrices[symbol.symbol.uppercased()] = p
                }
                await checkIdeaAlerts(prices: freshPrices)
            }
        }
        return strong
    }

    @discardableResult
    func runWatchlistCycle(_ watch: [String], notify: Bool = true) async -> [StockSageSignal] {
        let quotes = await StockSageQuoteService.fetchQuotes(for: watch)
        var strong: [StockSageSignal] = []
        var nowStrong: [String: StockSageRecommendation] = [:]
        var freshPrices: [String: Double] = [:]
        for ticker in watch {

            guard !Task.isCancelled else { break }
            guard let q = quotes[ticker.uppercased()], q.price > 0, q.previousClose > 0 else { continue }
            let sym = StockSageSymbol(symbol: ticker, market: "★ My watchlist", quotes: [
                StockSageQuote(price: q.previousClose, previousPrice: q.previousClose,
                               time: Date(timeIntervalSinceNow: -86_400)),

                StockSageQuote(price: q.price, previousPrice: q.previousClose, marketTime: q.marketTime),
            ])

            let fresh = !sym.isStale()
            if fresh { freshPrices[ticker.uppercased()] = q.price }
            guard let signal = StockSageSignalEngine.generateSignal(for: sym) else { continue }
            guard signal.recommendation == .strongBuy || signal.recommendation == .strongSell else { continue }
            strong.append(signal)
            if fresh { nowStrong[signal.symbol] = signal.recommendation }
            if notify, Self.shouldPushStrongSignal(recommendation: signal.recommendation,
                                                    lastAlerted: lastAlerted[signal.symbol],
                                                    isFresh: fresh) {
                await sendAlert(signal: signal, market: sym.market)
            }
        }
        if notify, !Task.isCancelled { for (s, r) in nowStrong { lastAlerted[s] = r } }

        StockSageStore.shared.mergeLiveQuotes(quotes)
        if notify, !Task.isCancelled {
            await checkPriceAlerts()
            await checkIdeaAlerts(prices: freshPrices)
        }
        return strong
    }

    private func checkPriceAlerts() async {
        let store = StockSageStore.shared
        let armed = store.priceAlerts.filter { $0.isArmed }
        guard !armed.isEmpty else { return }
        let q = await StockSageQuoteService.fetchQuotes(for: Array(Set(armed.map { $0.symbol })))

        guard !Task.isCancelled else { return }
        var prices: [String: Double] = [:]
        for (k, v) in q where v.price > 0 && !StockSageQuoteFreshness.isStale(symbol: k, marketTime: v.marketTime) {
            prices[k.uppercased()] = v.price
        }
        let fired = StockSagePriceAlertEngine.newlyTriggered(armed, prices: prices)
        guard !fired.isEmpty else { return }
        for a in fired { await sendPriceAlert(a, price: prices[a.symbol] ?? a.target) }
        store.markPriceAlertsTriggered(fired.map(\.id))
    }

    private func checkIdeaAlerts(prices: [String: Double]) async {
        guard !prices.isEmpty else { return }
        let ideas = StockSageStore.shared.ideas
        guard !ideas.isEmpty else { return }

        let holdingBySymbol = StockSagePortfolio.holdingBySymbol(in: StockSagePortfolio.shared.positions)
        for idea in ideas {
            guard let price = prices[idea.symbol.uppercased()], price > 0 else { continue }

            let priorPrice = lastIdeaPrice[idea.symbol] ?? price
            lastIdeaPrice[idea.symbol] = price
            guard let alert = StockSageAlertDecision.evaluate(
                symbol: idea.symbol,
                recommendation: Self.ideaAlertRecommendation(for: idea.advice.action),
                price: price, priorPrice: priorPrice,
                stop: idea.advice.stopPrice, target: idea.advice.targetPrice,
                lastAlertedRecommendation: nil
            ), Self.isPushableIdeaAlert(alert) else { continue }
            await sendIdeaAlert(alert, held: holdingBySymbol[idea.symbol.uppercased()])
        }
    }

    private func sendIdeaAlert(_ alert: StockSageAlert, held: AggregatedHolding?) async {
        let content = UNMutableNotificationContent()
        content.title = "\(alert.kind.rawValue): \(alert.symbol)"

        if let held, held.shares > 0 {

            let shares = held.shares == held.shares.rounded() ? String(format: "%.0f", held.shares)
                : (held.shares >= 0.01 ? String(format: "%.2f", held.shares) : String(format: "%.4f", held.shares))
            content.body = "\(alert.reason) — you hold \(shares) sh"
        } else {
            content.body = alert.reason
        }
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    private func sendPriceAlert(_ alert: PriceAlert, price: Double) async {
        let content = UNMutableNotificationContent()

        content.title = "Price alert: \(alert.symbol) \(alert.direction.symbol) \(StockSageCurrency.adaptivePrice(alert.target))"
        content.body = "Now \(StockSageCurrency.adaptivePrice(price))."
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    private func sendAlert(signal: StockSageSignal, market: String) async {
        let content = UNMutableNotificationContent()
        content.title = "\(signal.recommendation.rawValue): \(signal.symbol) (\(market))"
        content.body = signal.reason
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    private func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    // MARK: - Pure decision helpers (testable without the async I/O / @MainActor state above)

    nonisolated static func shouldPushStrongSignal(recommendation: StockSageRecommendation,
                                                    lastAlerted: StockSageRecommendation?,
                                                    isFresh: Bool) -> Bool {
        isFresh && recommendation != lastAlerted
    }

    nonisolated static func ideaAlertRecommendation(for action: TradeAdvice.Action) -> StockSageRecommendation {
        (action == .sell || action == .reduce) ? .strongSell : .strongBuy
    }

    nonisolated static func isPushableIdeaAlert(_ alert: StockSageAlert?) -> Bool {
        alert?.kind == .stopBreach || alert?.kind == .targetHit
    }
}
