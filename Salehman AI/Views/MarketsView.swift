import SwiftUI
import AppKit

/// The Markets tab — now wired to the live `StockSage` subsystem: per-symbol
/// rule-based momentum signals (`StockSageSignalEngine`, deterministic
/// |Δ%| thresholds) + an on-device daily briefing (`StockSageBriefingService`,
/// routed through `LocalLLM.generateOnDevice`). Data comes from `StockSageStore`
/// (sample seed until a live feed lands — honestly flagged). Sections not yet
/// built show a clear "coming soon".
struct MarketsView: View {

    private static let worldwideEquityCount = StockSageUniverse.worldwide
        .filter { StockSageAllocation.assetClass($0.symbol) == "Equity" }.count

    @State private var section: MarketSection
    @AppStorage("marketsWatchSort") private var sort: MarketSort = .feed
    @State private var showBrowseMarkets = false

    typealias IdeaSort = StockSageIdeaProjection.Sort

    @AppStorage("marketsIdeaSort") private var ideaSort: IdeaSort = .velocity
    /// Hide ideas below this conviction (0 = show all).
    @AppStorage("marketsIdeaMinConv") private var ideaMinConv = 0.0

    typealias IdeaFilter = StockSageIdeaProjection.Filter
    @AppStorage("marketsIdeaFilter") private var ideaFilter: IdeaFilter = .all
    /// Live name filter over the ideas list (by symbol / market).
    @State private var ideaSearch = ""

    @AppStorage("velocityCryptoHoldDays") private var cryptoHoldDays = VelocityHoldDays.defaults.crypto
    @AppStorage("velocityEquityHoldDays") private var equityHoldDays = VelocityHoldDays.defaults.equity
    private var velocityHolds: VelocityHoldDays { VelocityHoldDays(crypto: cryptoHoldDays, equity: equityHoldDays) }
    /// FASTMONEY_BACKLOG #7 — which fast-lane board(s) to show. Defaults to Both (the new
    /// split-board layout replaces the old single blended top-3 list, per the backlog's intent).
    enum FastLaneBoard: String, CaseIterable, Identifiable {
        case both = "Both", crypto = "Crypto", equities = "Equities"
        var id: String { rawValue }
    }
    @AppStorage("marketsFastLaneBoard") private var fastLaneBoard: FastLaneBoard = .both
    @ObservedObject private var velocityHistory = StockSageVelocityHistoryStore.shared

    @ScaledMetric(relativeTo: .caption2) private var mvFont7: CGFloat = 7
    @ScaledMetric(relativeTo: .caption2) private var mvFont8: CGFloat = 8
    @ScaledMetric(relativeTo: .caption2) private var mvFont9: CGFloat = 9
    @ScaledMetric(relativeTo: .caption2) private var mvFont10: CGFloat = 10
    @ScaledMetric(relativeTo: .caption2) private var mvFont11: CGFloat = 11

    @ScaledMetric(relativeTo: .caption2) private var mvFont11_5: CGFloat = 11.5
    @ScaledMetric(relativeTo: .caption2) private var mvFont12: CGFloat = 12

    @ScaledMetric(relativeTo: .caption2) private var mvFont12_5: CGFloat = 12.5
    @ScaledMetric(relativeTo: .caption2) private var mvFont13: CGFloat = 13
    @ScaledMetric(relativeTo: .caption2) private var mvFont14: CGFloat = 14
    @ScaledMetric(relativeTo: .caption2) private var mvFont15: CGFloat = 15
    @ScaledMetric(relativeTo: .caption2) private var mvFont16: CGFloat = 16
    @ScaledMetric(relativeTo: .caption2) private var mvFont17: CGFloat = 17
    @ScaledMetric(relativeTo: .caption2) private var mvFont18: CGFloat = 18
    @ScaledMetric(relativeTo: .caption2) private var mvFont20: CGFloat = 20
    @ScaledMetric(relativeTo: .caption2) private var mvFont22: CGFloat = 22

    private var fontSheetTitle: CGFloat { mvFont20 }
    private var fontCardTitle: CGFloat { mvFont15 }
    private var fontSectionHeader: CGFloat { mvFont13 }
    private var fontMetricValue: CGFloat { mvFont12_5 }
    private var fontBody: CGFloat { mvFont11_5 }
    private var fontChipLabel: CGFloat { mvFont10 }
    private var fontMetricLabel: CGFloat { mvFont9 }
    private var fontCaption: CGFloat { mvFont9 }
    private var fontMicro: CGFloat { mvFont8 }

    private enum IdeaSpace {
        static let chipH: CGFloat = 8
        static let chipV: CGFloat = 3
        static let chipGap: CGFloat = 8
        static let stack: CGFloat = 8
        static let cardPad: CGFloat = 12
        static let section: CGFloat = 12
    }

    @ObservedObject private var store = StockSageStore.shared
    @ObservedObject private var portfolio = StockSagePortfolio.shared
    @ObservedObject private var journal = StockSageJournalStore.shared
    @ObservedObject private var paperStore = StockSagePaperTradeStore.shared
    @State private var briefing = ""
    @State private var briefingGeneratedAt: Date? = nil
    @State private var loadingBriefing = false
    @State private var newSymbol = ""
    @State private var newShares = ""
    @State private var newCost = ""
    /// Watchlist add-symbol field (track any global ticker beyond the universe).
    @State private var newWatchSymbol = ""

    @State private var watchlistAddError: String? = nil
    /// Tapped idea → per-symbol detail sheet (full advice + larger sparkline + backtest).
    @State private var selectedIdea: StockSageIdea?
    @State private var ideasCopied = false

    @State private var planCopied = false
    /// Kelly position-sizer inputs (interactive, no fetch).
    @State private var kellyWinRate = "55"
    @State private var kellyPayoff = "2.0"
    @State private var kellyAccount = "10000"
    /// Trade-journal add form (inline; no sheet to avoid presentation races).
    @State private var showAddTrade = false
    @State private var draftSymbol = ""
    @State private var draftSide: TradeRecord.Side = .long
    @State private var draftEntry = ""
    @State private var draftStop = ""
    @State private var draftTarget = ""
    @State private var draftShares = ""
    @State private var draftNote = ""

    @State private var draftConviction: Double? = nil

    @State private var draftPlannedEntry = ""
    @State private var draftEntryFill = ""
    /// Inline close-a-trade: the open trade being closed + its exit-price field.
    @State private var closingTradeID: UUID?
    @State private var closeExitText = ""

    @State private var closePlannedExitText = ""
    @State private var closeExitFillText = ""
    @State private var pendingJournalDeleteID: UUID?
    /// Detail-sheet position sizer inputs.

    @AppStorage("marketsSizerAccount") private var sizerAccount = ""
    @AppStorage("marketsSizerRiskPct") private var sizerRiskPct = ""

    private var parsedAccount: Double? { StockSageInput.positiveAmount(sizerAccount) }

    private var parsedRiskFraction: Double? { StockSageInput.percent(sizerRiskPct).map { $0 / 100 } }
    /// Focus identity for the three add-holding fields → accent focus glow,
    /// matching the app's other primary inputs.
    private enum AddField: Hashable { case symbol, shares, cost }
    @FocusState private var focusedAddField: AddField?

    @State private var monitoring = false

    @AppStorage("marketsWatchlistOnly") private var watchlistOnly = false

    @State private var paSymbol = ""
    @State private var paTarget = ""
    @State private var paDirection: PriceAlert.Direction = .above
    @State private var paError = ""
    @State private var alertSignals: [StockSageSignal] = []
    @State private var checkingAlerts = false
    @State private var monitorError = ""
    /// True once the user has tapped "Check now" at least once, so the empty-state copy is
    /// honest ("no strong signals found") rather than pre-emptive ("no signals right now").
    @State private var hasScanned = false

    @State private var hoveredSignalID: UUID?
    @State private var hoveredPositionID: UUID?
    @State private var hoveredAlertSymbol: String?
    @State private var hoveredHeatID: UUID?
    @State private var hoveredIdeaID: String?

    @State private var appeared = ProcessInfo.processInfo.arguments.contains("--qa")

    @State private var mtfFetchCompleted: Set<String> = []

    @State private var lastSheetSymbol: String? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let qaDetailSymbol: String?
    init(qaSection: MarketSection = .ideas, qaDetailSymbol: String? = nil) {
        _section = State(initialValue: qaSection)
        self.qaDetailSymbol = qaDetailSymbol
    }

    var body: some View {
        if let sym = qaDetailSymbol {
            if let idea = store.ideas.first(where: { $0.symbol.uppercased() == sym.uppercased() }) {
                ideaDetailSheet(idea)
            } else {
                Text("QA: no such idea — \(sym)").foregroundStyle(.red)
            }
        } else {
            normalBody
        }
    }

    @ViewBuilder private var normalBody: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: DS.Space.lg) {
                    header
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared ? 0 : 10)
                        .animation(DS.Motion.lux, value: appeared)
                    feedBanner
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared ? 0 : 8)
                        .animation(DS.Motion.lux.delay(0.05), value: appeared)
                        .transition(.opacity.combined(with: .offset(y: -4)))
                    regimeCard
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared ? 0 : 8)
                        .animation(DS.Motion.lux.delay(0.06), value: appeared)
                    moneyVelocityCard
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared ? 0 : 8)
                        .animation(DS.Motion.lux.delay(0.07), value: appeared)

                    if section != .ideas {
                        bestOpportunityCTA
                            .opacity(appeared ? 1 : 0)
                            .offset(y: appeared ? 0 : 8)
                            .animation(DS.Motion.lux.delay(0.075), value: appeared)
                    }
                    sectionPicker
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared ? 0 : 8)
                        .animation(DS.Motion.lux.delay(0.08), value: appeared)
                    content
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared ? 0 : 6)
                        .animation(DS.Motion.lux.delay(0.12), value: appeared)
                }
                .animation(DS.Motion.smooth, value: store.isSampleData)
                .padding(DS.Space.xl)

                .frame(maxWidth: 780, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            MarketDisclaimerFooter()
        }

        .background(DS.Palette.codeSurface.ignoresSafeArea())
        .onAppear {
            appeared = true

            monitoring = StockSageMonitor.shared.isRunning
        }
        .task {

            guard !ProcessInfo.processInfo.arguments.contains("--qa") else { return }
            await store.refresh()

            if store.ideas.isEmpty { await store.refreshIdeas() }

            if store.regime == nil { await store.refreshRegime() }

            if !store.lastScanCancelled && !store.scanThrottled {
                let snap = StockSageExpectedValue.summary(store.ideas, trades: journal.trades, holds: velocityHolds, regime: store.regime, earnings: store.earnings, liquidity: store.liquidity, seasonality: store.seasonality, calibration: store.convictionCalibration)
                if let wk = snap.weeklyR {

                    velocityHistory.record(weeklyR: wk, bestSymbol: snap.bestSymbol, fastestSymbol: snap.fastestSymbol)
                }
            }
        }
        .sheet(item: $selectedIdea) { ideaDetailSheet($0) }

        .onChange(of: selectedIdea) { oldVal, newVal in
            if oldVal?.id != newVal?.id { planCopied = false }

            if newVal == nil { lastSheetSymbol = nil }
        }
    }

    @ViewBuilder private var feedBanner: some View {
        if store.isSampleData { sampleBanner }
        else if store.loadedFromCache { cachedBanner }
        else { liveBanner }
    }

    private var cachedBanner: some View {
        HStack(spacing: DS.Space.sm) {
            Image(systemName: "clock.arrow.circlepath").font(.system(size: mvFont11))
                .foregroundStyle(DS.Palette.warningSoft)
            Text(cachedBannerText)
                .font(.caption).foregroundStyle(.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(.horizontal, DS.Space.sm).padding(.vertical, DS.Space.sm)
        .background(DS.Palette.warningSoft.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous)
            .stroke(DS.Palette.warningSoft.opacity(0.45), lineWidth: 1))
    }

    private var cachedBannerText: String {
        let age: String = {
            guard let saved = store.cacheSavedAt else { return "" }
            let secs = Date().timeIntervalSince(saved)
            if secs < 3600 { return " (\(Int(secs / 60))m old)" }
            if secs < 86_400 { return " (\(Int(secs / 3600))h old)" }
            return " (\(Int(secs / 86_400))d old)"
        }()
        let reason = store.feedError.map { " \($0)" } ?? " Refreshing live quotes…"
        return "Last-good (cached) prices\(age) — NOT live.\(reason)"
    }

    private var liveBanner: some View {

        let asOf = store.closeableQuoteAsOf ?? store.quoteAsOf
        let stale = asOf.map { Date().timeIntervalSince($0) > 3600 } ?? false
        let tint = stale ? DS.Palette.warningSoft : DS.Palette.successSoft
        let text = (stale && asOf != nil)
            ? "Prices are the last close as of \(asOf!.formatted(date: .abbreviated, time: .shortened)) — markets may be closed; NOT live. Educational, not financial advice."
            : "Live Tadawul + NASDAQ quotes across \(StockSageUniverse.marketCount) market groups (\(StockSageUniverse.worldwide.count) names). Prices may be delayed ~15 min — educational, not financial advice."
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: DS.Space.sm) {
                Circle().fill(tint).frame(width: 7, height: 7)
                    .shadow(color: stale ? .clear : tint.opacity(0.7), radius: 4)
                Text(text)
                    .font(.caption).foregroundStyle(.white.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
            }
            if let err = store.feedError {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft)
                    Text(err).font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, DS.Space.sm).padding(.vertical, DS.Space.sm)
        .background(tint.opacity(0.10),
                    in: RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous)
            .stroke(LinearGradient(colors: [tint.opacity(0.45), tint.opacity(0.10)],
                                   startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }

    // MARK: Market regime gauge

    @ViewBuilder private var regimeCard: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: 10) {
                Image(systemName: store.regime.map { regimeIcon($0.state) } ?? "speedometer")
                    .font(.system(size: mvFont16))
                    .foregroundStyle(store.regime.map { regimeColor($0.state) } ?? DS.Palette.accent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(store.regime?.state.rawValue ?? "Market regime")
                        .font(.system(size: mvFont14, weight: .semibold)).foregroundStyle(.white)
                        .help(StockSageGlossary.regimeHelp)
                    if let r = store.regime {
                        Text(String(format: "Suggested sizing: ×%.2f of normal", r.sizingBias))
                            .font(.caption2).foregroundStyle(.secondary)
                    } else {
                        Text("Risk-on / risk-off gauge — biases how much to size.")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button { Task { await store.refreshRegime() } } label: {
                    HStack(spacing: 6) {
                        Group {
                            if store.isLoadingRegime { ProgressView().controlSize(.small).tint(.white) }
                            else { Image(systemName: "speedometer").font(.system(size: mvFont11, weight: .semibold)) }
                        }
                        Text(store.isLoadingRegime ? "Gauging…" : (store.regime == nil ? "Gauge" : "Refresh"))
                            .font(.system(size: mvFont11, weight: .semibold)).contentTransition(.opacity)
                    }
                    .foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 5)
                    .background(DS.Palette.accent, in: Capsule())
                }
                .buttonStyle(LuxPressStyle()).disabled(store.isLoadingRegime)
                .help("Gauge the market regime (S&P 500 trend, momentum/RSI, breadth, VIX)")
            }
            if let r = store.regime {
                convictionMeter((r.riskScore + 1) / 2, color: regimeColor(r.state))
                    .accessibilityLabel("Risk gauge")
                    .accessibilityValue(String(format: "%@ %.0f percent", r.riskScore >= 0 ? "risk-on" : "risk-off", abs(r.riskScore) * 100))
                ForEach(Array(r.signals.prefix(4).enumerated()), id: \.offset) { _, s in
                    Text("· \(s)").font(.caption2).foregroundStyle(DS.Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(r.caveat).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let at = store.regimeGaugedAt {
                    Text(store.regimeIsStale
                         ? "⚠︎ Gauged \(at.formatted(.relative(presentation: .named))) — stale, re-gauge."
                         : "Gauged \(at.formatted(.relative(presentation: .named))).")
                        .font(.system(size: mvFont9)).foregroundStyle(store.regimeIsStale ? DS.Palette.warningSoft : DS.Palette.textSecondary)
                }
            }
            if let e = store.regimeError {
                Text(e).font(.caption2).foregroundStyle(DS.Palette.warningSoft)
            }
        }
        .padding(DS.Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).fill(DS.Bezel.cardFill)
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
            }
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(store.regime.map { regimeColor($0.state).opacity(0.35) } ?? DS.Palette.surfaceStroke, lineWidth: 1))
        .animation(DS.Motion.smooth, value: store.regime)
    }

    private func regimeColor(_ s: MarketRegime.State) -> Color {
        switch s {
        case .trendingBull:          return DS.Palette.successSoft
        case .ranging:               return DS.Palette.warningSoft
        case .trendingBear, .crisis: return DS.Palette.danger
        }
    }
    private func regimeIcon(_ s: MarketRegime.State) -> String {
        switch s {
        case .trendingBull: return "arrow.up.right.circle.fill"
        case .ranging:      return "arrow.left.and.right.circle.fill"
        case .trendingBear: return "arrow.down.right.circle.fill"
        case .crisis:       return "exclamationmark.triangle.fill"
        }
    }

    static func regimeWarningNeeded(regime: MarketRegime?, isStale: Bool) -> Bool {
        regime == nil || isStale
    }

    static func firstScanProgressCaption(isLoadingIdeas: Bool, ideasUpdated: Date?, progress: (current: Int, total: Int)?) -> String? {
        guard isLoadingIdeas, ideasUpdated == nil, let p = progress, p.total > 0 else { return nil }
        return "First scan in progress — \(p.current) of \(p.total) names analyzed; best-so-far, order may change."
    }

    static func deployEffectiveBets(positions: [AllocatedPosition], ideas: [StockSageIdea]) -> EffectiveBets? {
        let sparkBy: [String: [Double]] = Dictionary(ideas.map { ($0.symbol, $0.spark) }, uniquingKeysWith: { a, _ in a })
        let symbols: [String] = positions.map(\.symbol)
        let returns: [[Double]] = symbols.map { StockSagePortfolioAnalytics.dailyReturns(sparkBy[$0] ?? []) }
        return StockSageCorrelationCluster.effectiveBets(symbols: symbols, returns: returns)
    }

    static func effectiveBetsCaption(_ eb: EffectiveBets) -> String {
        String(format: "Effective bets ≈ %.1f of %d — correlated positions count less", eb.nEff, eb.n)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: DS.Space.sm) {
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous)
                    .fill(DS.Gradient.brand)
                    .frame(width: 36, height: 36)
                    .dsShadow(DS.Elevation.accentGlow(0.35))
                    .overlay(
                        RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous)
                            .stroke(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.02)],
                                                   startPoint: .top, endPoint: .bottom),
                                    lineWidth: 0.75)
                    )
                if reduceMotion {

                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .font(.system(size: mvFont14, weight: .bold))
                        .foregroundStyle(.white)
                } else {
                    KeyframeAnimator(initialValue: CGFloat(1.0), trigger: appeared) { scale in
                        Image(systemName: "chart.line.uptrend.xyaxis")
                            .font(.system(size: mvFont14, weight: .bold))
                            .foregroundStyle(.white)
                            .scaleEffect(scale)
                    } keyframes: { _ in
                        KeyframeTrack {
                            LinearKeyframe(0.60, duration: 0.07)
                            SpringKeyframe(1.18, duration: 0.28, spring: .snappy)
                            SpringKeyframe(1.0, duration: 0.22, spring: .bouncy)
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text("Markets")
                        .font(.system(size: mvFont17, weight: .semibold)).foregroundStyle(.white)
                    Eyebrow(text: "Signals & Portfolio")
                }
                Text(headerSubtitle)
                    .font(.system(size: mvFont11)).foregroundStyle(.secondary)
                    .contentTransition(.opacity)
                    .animation(DS.Motion.smooth, value: headerSubtitle)
            }
            Spacer()
            refreshButton
        }
    }

    private var headerSubtitle: String {
        if !store.isSampleData, let when = store.lastUpdated {

            let asOf = store.closeableQuoteAsOf ?? store.quoteAsOf
            let stale = asOf.map { Date().timeIntervalSince($0) > 3600 } ?? false
            if stale, let asOf {
                return "Last close · \(StockSageUniverse.marketCount) market groups · as of \(asOf.formatted(date: .abbreviated, time: .shortened))"
            }
            return "Live · \(StockSageUniverse.marketCount) market groups · updated \(Self.timeFormatter.string(from: when))"
        }
        if store.loadedFromCache, let saved = store.cacheSavedAt {

            return "Last-good (cached) as of \(saved.formatted(date: .abbreviated, time: .shortened)) · refresh for live"
        }
        if store.isSampleData {

            return "⚠︎ SAMPLE prices (not real) — tap ↻ to load live data"
        }
        return "Rule-based momentum signals · educational, not financial advice"
    }

    private var refreshButton: some View {
        Button { Task { await store.refresh() } } label: {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: mvFont12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .rotationEffect(.degrees(store.isRefreshing ? 360 : 0))
                .animation(store.isRefreshing
                           ? .linear(duration: 0.9).repeatForever(autoreverses: false)
                           : .default, value: store.isRefreshing)
                .frame(width: 30, height: 30)
                .background(Color.white.opacity(0.08), in: Circle())
                .overlay(Circle().stroke(
                    LinearGradient(colors: [Color.white.opacity(0.20), Color.white.opacity(0.04)],
                                   startPoint: .top, endPoint: .bottom), lineWidth: 1))

                .padding(7)
                .contentShape(Circle())
        }
        .buttonStyle(LuxPressStyle())
        .disabled(store.isRefreshing)
        .help("Refresh live quotes")
        .accessibilityLabel("Refresh live quotes")
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()

    private var sampleBanner: some View {
        HStack(spacing: DS.Space.sm) {
            Image(systemName: "info.circle.fill").foregroundStyle(DS.Palette.warningSoft)

            Text("Sample data — connecting to the live Tadawul + NASDAQ feed… The signals show the engine running on illustrative prices."
                 + (store.feedError.map { " \($0)" } ?? ""))
                .font(.caption).foregroundStyle(.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding(.horizontal, DS.Space.sm).padding(.vertical, DS.Space.sm)
        .background(DS.Palette.warningSoft.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous)
            .stroke(LinearGradient(colors: [DS.Palette.warningSoft.opacity(0.52),
                                            DS.Palette.warningSoft.opacity(0.12)],
                                   startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }

    private var sectionPicker: some View {
        DSSegmentPicker(cases: Array(MarketSection.allCases), selection: $section) { $0.title }
            .frame(maxWidth: 520)
    }

    @ViewBuilder private var content: some View {
        switch section {
        case .watchlist: signalListView(watchlistOnly: true)
        case .all:       signalListView(watchlistOnly: false)
        case .ideas:           ideasSection
        case .heatmap:         heatmap
        case .portfolio:       portfolioSection
        case .alerts:          alertsSection
        case .briefing:        briefingSection
        }
    }

    // MARK: Alerts

    private var alertsSection: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                HStack(spacing: DS.Space.sm) {
                    Image(systemName: "bell.badge.fill").font(.system(size: mvFont18)).foregroundStyle(DS.Palette.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Strong-signal alerts").font(.system(size: mvFont15, weight: .semibold)).foregroundStyle(.white)

                        Text("Get a Mac notification when a Strong Buy or Strong Sell appears among the \(StockSageUniverse.core.count)-name curated core + your watchlist.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(get: { monitoring }, set: { toggleMonitoring($0) }))
                        .labelsHidden().tint(DS.Palette.accent)
                        .accessibilityLabel("Strong-signal monitoring")
                }
                HStack(spacing: DS.Space.sm) {
                    Image(systemName: "star.circle").font(.system(size: mvFont12)).foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Watch only my watchlist").font(.system(size: mvFont12, weight: .medium)).foregroundStyle(.white.opacity(0.9))
                        Text(store.userSymbols.isEmpty
                             ? "Add tickers to your watchlist to use this — alerts scan the curated \(StockSageUniverse.core.count)-name core + your watchlist — not the full \(StockSageUniverse.worldwide.count)-name analyzed universe (that runs on Find ideas)."
                             : "Alerts scan only your \(store.userSymbols.count) watchlist name\(store.userSymbols.count == 1 ? "" : "s") (faster). The full board won't auto-refresh — tap Refresh for it.")
                            .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Toggle("", isOn: $watchlistOnly).labelsHidden().tint(DS.Palette.accent)
                        .disabled(store.userSymbols.isEmpty)
                        .accessibilityLabel("Watch only my watchlist")
                }
                if !monitorError.isEmpty {
                    Text(monitorError).font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                        .transition(.opacity.combined(with: .offset(y: -4)))
                }
                Button { Task { await checkAlertsNow() } } label: {
                    HStack(spacing: 6) {
                        Group {
                            if checkingAlerts { ProgressView().controlSize(.small).tint(DS.Palette.accent) }
                            else { Image(systemName: "arrow.clockwise").font(.system(size: mvFont11, weight: .semibold)) }
                        }
                        .transition(.opacity)
                        .animation(DS.Motion.smooth, value: checkingAlerts)
                        Text(checkingAlerts ? "Checking…" : "Check now")
                            .font(.system(size: mvFont11_5, weight: .semibold))
                            .contentTransition(.opacity)
                            .animation(DS.Motion.smooth, value: checkingAlerts)
                    }
                    .foregroundStyle(.white.opacity(0.85))
                    .padding(.horizontal, 11).padding(.vertical, 5)
                    .background(Color.white.opacity(0.08), in: Capsule())
                    .overlay(Capsule().stroke(
                        LinearGradient(colors: [Color.white.opacity(0.20), Color.white.opacity(0.04)],
                                       startPoint: .top, endPoint: .bottom), lineWidth: 1))
                }
                .buttonStyle(LuxPressStyle()).disabled(checkingAlerts)
            }
            .animation(DS.Motion.smooth, value: monitorError.isEmpty)
            .padding(DS.Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                        .fill(DS.Bezel.cardFill)
                    RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                        .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
                }
            )
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                .stroke(DS.Palette.surfaceStroke, lineWidth: 1))

            if alertSignals.isEmpty {
                Text(hasScanned
                     ? "No strong signals found — mostly Hold. Tap Check now to scan again."
                     : "Not scanned yet — tap Check now to find strong signals.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
                    .transition(.opacity)
            } else {
                VStack(spacing: 1) {
                    ForEach(alertSignals, id: \.symbol) {
                        signalAlertRow($0)
                            .transition(.opacity.combined(with: .move(edge: .leading)))
                    }
                }
                .animation(DS.Motion.smooth, value: alertSignals.count)
                .background(
                    ZStack {
                        RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                            .fill(DS.Bezel.cardFill)
                        RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                            .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
                    }
                )
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
                .transition(.opacity)
            }

            priceAlertsPanel
        }
        .animation(DS.Motion.smooth, value: alertSignals.isEmpty)
    }

    // MARK: Price alerts (user-set levels)

    private var priceAlertsPanel: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "target").font(.system(size: mvFont16)).foregroundStyle(DS.Palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Price alerts").font(.system(size: mvFont14, weight: .semibold)).foregroundStyle(.white)
                    Text("Notify me once when a symbol reaches a level I set — at or through it (needs alerts on).")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            HStack(spacing: 6) {
                journalField("Ticker", text: $paSymbol, width: 78)
                Picker("", selection: $paDirection) {
                    Text("≥").tag(PriceAlert.Direction.above)
                    Text("≤").tag(PriceAlert.Direction.below)
                }.pickerStyle(.segmented).frame(width: 74).labelsHidden()
                journalField("Price", text: $paTarget, width: 78)
                Button { addPriceAlert() } label: {
                    Text("Add").font(.system(size: mvFont11_5, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .background(DS.Palette.accent, in: Capsule())
                }.buttonStyle(LuxPressStyle())
                Spacer()
            }
            if !paError.isEmpty {
                Text(paError).font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                    .transition(.opacity)
            }
            if !store.priceAlerts.isEmpty {
                VStack(spacing: 1) {
                    ForEach(store.priceAlerts) { priceAlertRow($0) }
                }
                .animation(DS.Motion.smooth, value: store.priceAlerts.count)
            }
        }
        .padding(DS.Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).fill(DS.Bezel.cardFill)
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
            }
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
    }

    private func priceAlertRow(_ a: PriceAlert) -> some View {

        let onBoard = store.symbols.contains { $0.symbol.uppercased() == a.symbol.uppercased() }
        let noQuote = !store.isSampleData && !store.loadedFromCache && onBoard && currentPrice(a.symbol) == nil
        return HStack(spacing: 10) {
            Text(a.symbol).font(.system(size: mvFont13, weight: .bold, design: .rounded)).foregroundStyle(.white)

            Text("\(a.direction.symbol) \(adaptivePrice(a.target))").font(.caption).foregroundStyle(.secondary)
            Spacer()
            if a.triggeredAt != nil {
                Text("triggered").font(.caption2.weight(.semibold)).foregroundStyle(DS.Palette.warningSoft)
                Button { store.resetPriceAlert(a.id) } label: {
                    Text("Re-arm").font(.caption2.weight(.semibold)).foregroundStyle(DS.Palette.accent)
                }.buttonStyle(.plain).help("Re-arm this alert")
            } else if noQuote {

                Text("no quote")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(DS.Palette.warningSoft)
                    .help("No live price found for \(a.symbol) — alert cannot fire until a quote is available. Check the ticker spelling.")
            } else {
                Text("armed").font(.caption2.weight(.semibold)).foregroundStyle(.green.opacity(0.85))
            }
            Button { store.removePriceAlert(a.id) } label: {
                Image(systemName: "trash").font(.system(size: mvFont11)).foregroundStyle(.secondary)
            }.buttonStyle(.plain).help("Remove alert")
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
    }

    private func addPriceAlert() {
        let sym = paSymbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !sym.isEmpty, !sym.contains(" "), sym.count <= 20 else { paError = "Enter a valid ticker."; return }
        let (price, err) = StockSagePriceAlertEngine.validateTarget(paTarget)
        guard let p = price else { paError = err ?? "Enter a price."; return }

        if store.priceAlerts.contains(where: { $0.isArmed && $0.symbol == sym && $0.target == p && $0.direction == paDirection }) {
            paError = "Already armed — this alert is already active."
            return
        }
        store.addPriceAlert(symbol: sym, target: p, direction: paDirection)
        paSymbol = ""; paTarget = ""; paError = ""
    }

    private func signalAlertRow(_ s: StockSageSignal) -> some View {
        let hovered = hoveredAlertSymbol == s.symbol
        return HStack(spacing: 10) {
            Text(s.symbol).font(.system(size: mvFont14, weight: .bold, design: .rounded)).foregroundStyle(.white)
            Text(s.reason).font(.caption).foregroundStyle(.secondary).lineLimit(1).help(s.reason)
            Spacer(minLength: 8)
            Text(s.recommendation.rawValue)
                .font(.system(size: mvFont11, weight: .bold)).foregroundStyle(recTextColor(s.recommendation))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(recColor(s.recommendation), in: Capsule())
        }
        .padding(.horizontal, DS.Space.sm).padding(.vertical, 10)
        .background(hovered ? DS.Palette.accent.opacity(0.06) : Color.clear)
        .contentShape(Rectangle())
        .onHover { over in
            withAnimation(DS.Motion.smooth) {
                if over { hoveredAlertSymbol = s.symbol }
                else if hoveredAlertSymbol == s.symbol { hoveredAlertSymbol = nil }
            }
        }
    }

    private func toggleMonitoring(_ on: Bool) {
        monitorError = ""
        if on {
            do {
                try StockSageMonitor.shared.start()
                monitoring = true
            } catch StockSageMonitor.MonitorError.alreadyRunning {

                monitoring = true
            } catch {
                monitorError = error.localizedDescription
                monitoring = false
            }
        } else {
            StockSageMonitor.shared.stop(); monitoring = false
        }
    }

    private func checkAlertsNow() async {
        checkingAlerts = true

        if watchlistOnly && !store.userSymbols.isEmpty {

            alertSignals = await StockSageMonitor.shared.runWatchlistCycle(store.userSymbols, notify: false)
        } else {

            await store.refresh()
            alertSignals = await StockSageMonitor.shared.runCycle(notify: false)
        }
        hasScanned = true
        checkingAlerts = false
    }

    // MARK: Portfolio

    private func currentPrice(_ symbol: String) -> Double? {
        store.symbols.first { $0.symbol.uppercased() == symbol.uppercased() }?.latest?.price
    }

    private func holdingValue(_ symbol: String, perShare: Double, shares: Double) -> Double {
        StockSageCurrency.majorUnitValue(symbol: symbol, rawValue: perShare * shares)
    }

    /// ALERT-FMT-1: thin alias onto the single shared formatter (`StockSageCurrency.adaptivePrice`,
    /// pure, tested there) — keeps call sites below unchanged in shape.
    private func adaptivePrice(_ v: Double) -> String { StockSageCurrency.adaptivePrice(v) }

    private func approxAmount(_ v: Double, symbol: String) -> String {
        StockSageCurrency.approxAmount(v, symbol: symbol)
    }

    private func fxRateToUSD(_ ccy: String) -> Double? {
        if ccy == "USD" { return 1 }
        if let r = currentPrice("\(ccy)USD=X"), r > 0 { return r }
        if let inv = currentPrice("USD\(ccy)=X"), inv > 0 { return 1 / inv }
        if let r = store.infraFX["\(ccy)USD=X".uppercased()], r > 0 { return r }
        if let inv = store.infraFX["USD\(ccy)=X".uppercased()], inv > 0 { return 1 / inv }
        return nil
    }

    /// CCY→USD rates for every currency held (via `fxRateToUSD`; USD = 1). Currencies with no
    /// rate keep the honest degradation (excluded from USD totals via `untrackedFXCurrencies`).
    private var fxRatesToUSD: [String: Double] {
        var rates: [String: Double] = ["USD": 1]
        for ccy in Set(portfolio.positions.map { StockSageCurrency.currencyForSymbol($0.symbol) }) where ccy != "USD" {
            if let r = fxRateToUSD(ccy) { rates[ccy] = r }
        }
        return rates
    }

    /// Currencies in the book with NO tracked FX rate — EXCLUDED from the USD total (never summed 1:1).
    private var untrackedFXCurrencies: [String] {
        let rates = fxRatesToUSD
        return Set(portfolio.positions.map { StockSageCurrency.currencyForSymbol($0.symbol) })
            .filter { rates[$0] == nil }.sorted()
    }

    private static let maxFXAgeSeconds: TimeInterval = 72 * 3600

    private func fxRateAge(_ ccy: String, asOf now: Date) -> TimeInterval? {
        let times = ["\(ccy)USD=X", "USD\(ccy)=X"].compactMap { sym in
            store.symbols.first { $0.symbol.uppercased() == sym.uppercased() }?.latest?.marketTime
        }
        guard let freshest = times.max() else { return nil }
        return Swift.max(0, now.timeIntervalSince(freshest))
    }

    /// Held currencies whose FX rate EXISTS but is STALE (older than maxFXAge): the USD total still
    /// converts them, but at an old rate — surfaced so the headline value is not silently overstated.
    private var staleFXCurrencies: [String] {
        let now = Date()
        let rates = fxRatesToUSD
        return Set(portfolio.positions.map { StockSageCurrency.currencyForSymbol($0.symbol) })
            .filter { $0 != "USD" && rates[$0] != nil }
            .filter { (fxRateAge($0, asOf: now) ?? 0) > Self.maxFXAgeSeconds }
            .sorted()
    }

    /// For an FX pair symbol (ending "=X"), returns the QUOTE (trailing) currency, which is the
    /// denomination of price×shares. When the quote leg is USD the position is already in USD and
    /// needs no conversion (rate = 1). This differs from currencyForSymbol's EXPOSURE leg, which
    /// is correct for risk semantics but wrong as a USD-conversion key for …USD=X pairs (using
    /// the exposure leg there would multiply an already-USD amount by the rate again — rate²).
    /// Non-=X symbols fall back to currencyForSymbol as before.
    private func conversionCurrencyForSymbol(_ symbol: String, base: String = "USD") -> String {

        StockSageCurrency.conversionCurrencyForSymbol(symbol, base: base)
    }

    private func usdAmount(_ raw: Double, symbol: String) -> Double? {
        let ccy = conversionCurrencyForSymbol(symbol)
        if ccy == "USD" { return raw }
        guard let rate = fxRateToUSD(ccy) else { return nil }
        return StockSageCurrency.majorUnitValue(symbol: symbol, rawValue: raw) * rate
    }

    private func realizedProfitText(_ s: JournalStats) -> String {
        guard let sym = s.profitSymbol else { return "mixed" }
        return StockSageCurrency.signedAmount(s.totalProfit, symbol: sym)
    }

    private func pctOfAccountUSD(_ ps: PositionSize, symbol: String, account: Double) -> Double {
        guard account > 0 else { return ps.pctOfAccount }
        guard let notionalUSD = usdAmount(ps.notional, symbol: symbol) else { return ps.pctOfAccount }
        return notionalUSD / account * 100
    }

    private func sizedPosition(account: Double, riskFraction: Double, symbol: String,
                               entry: Double, stop: Double) -> PositionSize? {
        let ccy = conversionCurrencyForSymbol(symbol)
        if ccy != "USD", let rate = fxRateToUSD(ccy) {
            let rawUnitToUSD = StockSageCurrency.majorUnitValue(symbol: symbol, rawValue: 1) * rate
            return StockSagePositionSizer.size(accountUSD: account, riskFraction: riskFraction,
                                               entry: entry, stop: stop, rawUnitToUSD: rawUnitToUSD)
        }
        return StockSagePositionSizer.size(account: account, riskFraction: riskFraction,
                                           entry: entry, stop: stop)
    }

    private func sizingFXRates(for symbols: [String]) -> [String: Double] {
        var rates: [String: Double] = [:]
        for ccy in Set(symbols.map { conversionCurrencyForSymbol($0) }) where ccy != "USD" {
            if let r = fxRateToUSD(ccy) { rates[ccy] = r }
        }
        return rates
    }

    private var portfolioTotals: (cost: Double, value: Double) {
        var cost = 0.0, value = 0.0
        let rates = fxRatesToUSD
        for p in portfolio.positions {

            let ccyKey = conversionCurrencyForSymbol(p.symbol)
            guard let rate = rates[ccyKey], let px = currentPrice(p.symbol) else { continue }
            cost += holdingValue(p.symbol, perShare: p.costBasis, shares: p.shares) * rate
            value += holdingValue(p.symbol, perShare: px, shares: p.shares) * rate
        }
        return (cost, value)
    }

    private var unpricedHoldings: [String] {
        portfolio.positions.filter { currentPrice($0.symbol) == nil }.map(\.symbol)
    }

    private var portfolioSection: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            portfolioSummary
            addPositionForm
            if portfolio.positions.isEmpty {
                Text("No holdings yet — add one above to track value & P&L.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 18)
                    .transition(.opacity)
            } else {
                VStack(spacing: 1) {
                    ForEach(portfolio.positions) {
                        positionRow($0)
                            .transition(.opacity.combined(with: .move(edge: .leading)))
                    }
                }
                .animation(DS.Motion.smooth, value: portfolio.positions.count)
                .background(
                    ZStack {
                        RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                            .fill(DS.Bezel.cardFill)
                        RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                            .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
                    }
                )
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
                .transition(.opacity)
            }
            if !portfolio.positions.isEmpty { allocationPanel }
            if !portfolio.positions.isEmpty { riskParityPanel }
            if !portfolio.positions.isEmpty { portfolioAnalyticsPanel }
            correlationHeatmapPanel
            forwardScoreboardPanel
            tradeJournalPanel
            kellySizerPanel
        }
        .animation(DS.Motion.smooth, value: portfolio.positions.isEmpty)
    }

    private var portfolioSummary: some View {
        let t = portfolioTotals
        let pl = t.value - t.cost
        let plPct = t.cost > 0 ? pl / t.cost * 100 : 0
        let up = pl >= 0
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Portfolio value (USD)").font(.caption).foregroundStyle(.secondary)
                    Text(String(format: "$%.2f", t.value))
                        .font(.system(size: mvFont22, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        .contentTransition(.numericText())
                        .animation(DS.Motion.smooth, value: t.value)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Total P&L (USD)").font(.caption).foregroundStyle(.secondary)
                    if t.value == 0, t.cost == 0, !portfolio.positions.isEmpty {

                        Text("— no priced holdings").font(.system(size: mvFont15, weight: .semibold)).foregroundStyle(.secondary)
                    } else {

                        Text((up ? "+" : "") + String(format: "$%.2f", pl)
                             + (t.cost > 0 ? String(format: " (%+.1f%%)", plPct) : " (—%)"))
                            .font(.system(size: mvFont15, weight: .semibold))
                            .foregroundStyle(up ? DS.Palette.successSoft : DS.Palette.danger)
                            .contentTransition(.numericText())
                            .animation(DS.Motion.smooth, value: pl)
                    }
                }
            }
            if !unpricedHoldings.isEmpty {
                Text("\(unpricedHoldings.count) holding\(unpricedHoldings.count == 1 ? "" : "s") with no live price (\(unpricedHoldings.prefix(3).joined(separator: ", "))) — excluded; value/P&L is priced holdings only.")
                    .font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !untrackedFXCurrencies.isEmpty {
                Text("Excludes \(untrackedFXCurrencies.joined(separator: ", ")) holdings — no FX rate to convert to USD (track \(untrackedFXCurrencies.first ?? "")USD=X). P&L uses today's FX, so it blends asset + currency moves.")
                    .font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !staleFXCurrencies.isEmpty {
                Text("FX rate for \(staleFXCurrencies.joined(separator: ", ")) is over \(Int(Self.maxFXAgeSeconds / 3600))h old — those holdings convert to USD at a stale rate, so the total may be off.")
                    .font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(DS.Space.sm)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .fill(DS.Bezel.cardFill)
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
            }
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
    }

    private var addPositionForm: some View {
        HStack(spacing: DS.Space.sm) {
            field($newSymbol, "Symbol", width: 84, focus: .symbol)
            field($newShares, "Shares", width: 66, focus: .shares)
            field($newCost, "Cost/sh", width: 72, focus: .cost)
            Button {

                guard let sh = StockSageInput.positiveAmount(newShares),
                      let cost = StockSageInput.nonNegativeAmount(newCost) else { return }
                portfolio.add(symbol: newSymbol, shares: sh, costBasis: cost)
                newSymbol = ""; newShares = ""; newCost = ""
            } label: {
                Image(systemName: "plus.circle.fill").font(.system(size: mvFont20)).foregroundStyle(DS.Palette.accent)
            }
            .buttonStyle(LuxPressStyle())
            .help("Add holding").accessibilityLabel("Add holding")
            .disabled(newSymbol.trimmingCharacters(in: .whitespaces).isEmpty
                      || StockSageInput.positiveAmount(newShares) == nil
                      || StockSageInput.nonNegativeAmount(newCost) == nil)
            Spacer()
        }
    }

    private func field(_ text: Binding<String>, _ placeholder: String, width: CGFloat, focus: AddField) -> some View {
        let active = focusedAddField == focus
        return TextField(placeholder, text: text)
            .textFieldStyle(.plain).font(.system(size: mvFont13))
            .focused($focusedAddField, equals: focus)
            .padding(.horizontal, 8).padding(.vertical, 6).frame(width: width)
            .background(Color.white.opacity(active ? 0.11 : 0.09), in: RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous)
                .stroke(active
                        ? AnyShapeStyle(LinearGradient(colors: [DS.Palette.accent.opacity(0.55), DS.Palette.accent.opacity(0.15)],
                                                       startPoint: .top, endPoint: .bottom))
                        : AnyShapeStyle(DS.Palette.surfaceStroke), lineWidth: 1))
            .shadow(color: DS.Palette.accent.opacity(active ? 0.15 : 0.0), radius: 8, y: 2)
            .animation(DS.Motion.lux, value: active)
            .accessibilityLabel(placeholder)
    }

    private func positionRow(_ p: PortfolioPosition) -> some View {
        let price = currentPrice(p.symbol)
        let value = holdingValue(p.symbol, perShare: price ?? p.costBasis, shares: p.shares)

        let pl = value - holdingValue(p.symbol, perShare: p.costBasis, shares: p.shares)
        let up = pl >= 0
        let hovered = hoveredPositionID == p.id
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(p.symbol).font(.system(size: mvFont14, weight: .bold, design: .rounded)).foregroundStyle(.white)
                Text("\(numString(p.shares)) sh @ \(adaptivePrice(p.costBasis))")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(price == nil ? "— no price" : adaptivePrice(value))
                    .font(.system(size: mvFont14, weight: .semibold)).foregroundStyle(.white)
                    .contentTransition(.numericText())
                    .animation(DS.Motion.smooth, value: value)
                if price != nil {
                    Text((up ? "+" : "") + adaptivePrice(pl))
                        .font(.caption).foregroundStyle(up ? DS.Palette.successSoft : DS.Palette.danger)
                        .contentTransition(.numericText())
                        .animation(DS.Motion.smooth, value: pl)
                }
            }
            .animation(DS.Motion.smooth, value: up)
            Button { portfolio.remove(p.id) } label: {
                Image(systemName: "trash").font(.system(size: mvFont12))
                    .foregroundStyle(hovered ? DS.Palette.danger.opacity(0.7) : Color.secondary)
            }
            .buttonStyle(LuxPressStyle()).help("Remove holding").accessibilityLabel("Remove \(p.symbol)")
        }
        .padding(.horizontal, DS.Space.sm).padding(.vertical, 10)
        .background(hovered ? DS.Palette.accent.opacity(0.06) : Color.clear)
        .contentShape(Rectangle())
        .onHover { over in
            withAnimation(DS.Motion.smooth) {
                if over { hoveredPositionID = p.id }
                else if hoveredPositionID == p.id { hoveredPositionID = nil }
            }
        }
    }

    private func numString(_ d: Double) -> String {

        d == d.rounded() ? String(format: "%.0f", d) : String(format: "%.2f", d)
    }

    // MARK: Risk parity

    private var riskParityPanel: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "scalemass.fill").font(.system(size: mvFont16)).foregroundStyle(DS.Palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Risk-parity weights").font(DS.Typography.titleM).foregroundStyle(.white)
                    Text("Size each holding by 1 ÷ volatility so they contribute equal risk.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button { Task { await store.refreshRiskParity() } } label: {
                    HStack(spacing: 6) {
                        Group {
                            if store.isComputingParity { ProgressView().controlSize(.small).tint(.white) }
                            else { Image(systemName: "scalemass").font(.system(size: mvFont11, weight: .semibold)) }
                        }
                        Text(store.isComputingParity ? "Sizing…" : "Balance by risk")
                            .font(.system(size: mvFont11_5, weight: .semibold)).contentTransition(.opacity)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .background(DS.Palette.accent, in: Capsule())
                }
                .buttonStyle(LuxPressStyle()).disabled(store.isComputingParity)
            }
            if let err = store.parityError {
                Text(err).font(.caption2).foregroundStyle(DS.Palette.warningSoft)
            }
            if !store.riskParityDropped.isEmpty {
                Text("⚠︎ \(store.riskParityDropped.joined(separator: ", ")) excluded — no usable vol data; risk-parity covers only what was assessable.")
                    .font(.caption2).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
            }
            if !store.riskParity.isEmpty {

                let aggregatedParity: [RiskParityTarget] = {
                    var bySymbol: [String: RiskParityTarget] = [:]
                    var lotCount: [String: Int] = [:]
                    for t in store.riskParity {
                        if let existing = bySymbol[t.symbol] {
                            bySymbol[t.symbol] = RiskParityTarget(
                                symbol: t.symbol,
                                currentWeight: existing.currentWeight + t.currentWeight,
                                targetWeight: existing.targetWeight + t.targetWeight,
                                volatility: existing.volatility + t.volatility
                            )
                            lotCount[t.symbol, default: 1] += 1
                        } else {
                            bySymbol[t.symbol] = t
                            lotCount[t.symbol] = 1
                        }
                    }

                    var seen = Set<String>()
                    return store.riskParity.compactMap { t -> RiskParityTarget? in
                        guard seen.insert(t.symbol).inserted, let agg = bySymbol[t.symbol] else { return nil }
                        let n = Double(lotCount[t.symbol] ?? 1)
                        return RiskParityTarget(symbol: agg.symbol, currentWeight: agg.currentWeight,
                                               targetWeight: agg.targetWeight, volatility: agg.volatility / n)
                    }
                }()
                VStack(spacing: 1) { ForEach(aggregatedParity) { parityRow($0) } }
                if let vs = StockSageRiskParity.vsEqualWeight(store.riskParity) {
                    Text(vs.note).font(.caption2).foregroundStyle(DS.Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("Equalizes risk, not a profit promise. Risk parity can suffer in correlation shocks — keep a cash sleeve.")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

                let liveSymbols = Set(portfolio.positions.map { $0.symbol.uppercased() })
                let sizedSymbols = Set(store.riskParity.map { $0.symbol.uppercased() })
                    .union(store.riskParityDropped.map { $0.uppercased() })
                if liveSymbols != sizedSymbols {
                    Text("⚠︎ Holdings changed since the last risk sizing — tap “Balance by risk” again before trading on these targets.")
                        .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    rebalancePlanView
                }
            }
        }
        .padding(DS.Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).fill(DS.Bezel.cardFill)
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
            }
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
    }

    /// The concrete rebalance-trades block, computed ONLY over symbols that are BOTH
    /// FX-convertible AND actually sized by risk parity (see the scoping comment at the call
    /// site). Split out so the set-intersection logic stays readable and independently checkable.
    @ViewBuilder private var rebalancePlanView: some View {

        let rebalBand: Double = 0.02
        let rebalFX = fxRatesToUSD
        let targetSymbols = Set(store.riskParity.map { $0.symbol.uppercased() })

        let rebalHoldings = portfolio.positions.compactMap { p -> (symbol: String, value: Double)? in
            guard targetSymbols.contains(p.symbol.uppercased()),
                  let price = currentPrice(p.symbol),

                  let rate = rebalFX[conversionCurrencyForSymbol(p.symbol)] else { return nil }
            return (symbol: p.symbol,
                    value: holdingValue(p.symbol, perShare: price, shares: p.shares) * rate)
        }
        let holdingSymbols = Set(rebalHoldings.map { $0.symbol.uppercased() })

        let rebalTargets = Dictionary(store.riskParity.filter { holdingSymbols.contains($0.symbol.uppercased()) }
                                        .map { ($0.symbol, $0.targetWeight) },
                                      uniquingKeysWith: +)
        let fxExcluded = store.riskParity.map(\.symbol).filter { !holdingSymbols.contains($0.uppercased()) }
        if !fxExcluded.isEmpty {
            Text("⚠︎ \(fxExcluded.joined(separator: ", ")) excluded from the trade plan — no tracked FX rate to convert to USD.")
                .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let plan = StockSageRebalance.plan(holdings: rebalHoldings, targets: rebalTargets, band: rebalBand) {
                    if plan.isBalanced {
                        Text("✓ Within \(Int(rebalBand * 100))% of target — no rebalance needed.")
                            .font(.caption2).foregroundStyle(DS.Palette.successSoft)
                    } else {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("To rebalance (≈$ trades, ignores costs/taxes):")
                                .font(.system(size: mvFont9, weight: .semibold)).foregroundStyle(.secondary)
                            ForEach(plan.trades) { t in
                                Text("\(t.action) \(String(format: "$%.0f", abs(t.deltaValue))) of \(t.symbol)  (\(String(format: "%.0f%%→%.0f%%", t.currentWeight * 100, t.targetWeight * 100)))")
                                    .font(.system(size: mvFont9, design: .monospaced))
                                    .foregroundStyle(t.deltaValue > 0 ? DS.Palette.successSoft : DS.Palette.danger)
                            }
                        }
                    }
                }
    }

    private func parityRow(_ t: RiskParityTarget) -> some View {

        let targetPct = String(format: "%.0f%%", t.targetWeight * 100)
        return HStack(spacing: 10) {
            Text(t.symbol).font(.system(size: mvFont13, weight: .bold, design: .rounded))
                .foregroundStyle(.white).frame(width: 70, alignment: .leading).lineLimit(1)
            Text(String(format: "vol %.0f%%", t.volatility * 100)).font(.caption2).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text("target \(targetPct)")
                .font(.system(size: mvFont12, weight: .semibold)).foregroundStyle(.white)
                .contentTransition(.numericText())
        }
        .padding(.horizontal, DS.Space.sm).padding(.vertical, 7)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(t.symbol), vol \(Int((t.volatility * 100).rounded())) percent, target \(Int((t.targetWeight * 100).rounded())) percent")
    }

    // MARK: Allocation breakdown

    private var allocationPanel: some View {

        let allocFX = fxRatesToUSD

        let holdings = portfolio.positions.compactMap { p -> (symbol: String, value: Double)? in
            guard let price = currentPrice(p.symbol),

                  let rate = allocFX[conversionCurrencyForSymbol(p.symbol)] else { return nil }
            return (symbol: p.symbol,
                    value: holdingValue(p.symbol, perShare: price, shares: p.shares) * rate)
        }
        let alloc = StockSageAllocation.breakdown(holdings)
        return VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "chart.bar.doc.horizontal.fill").font(.system(size: mvFont16)).foregroundStyle(DS.Palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Allocation").font(DS.Typography.titleM).foregroundStyle(.white)
                    Text("Where the money sits — by asset class, region and sector.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            allocationGroup("By asset class", alloc.byClass)
            allocationGroup("By region", alloc.byRegion)
            allocationGroup("By sector", StockSageAllocation.slices(holdings, by: StockSageSector.sector))
            if alloc.topClassConcentration > 0.6 {
                Text("⚠︎ \(Int(alloc.topClassConcentration * 100))% in one asset class — concentrated.")
                    .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
            }

            let ccyHoldings = portfolio.positions.compactMap { pos -> (value: Double, currency: String)? in
                guard let price = currentPrice(pos.symbol) else { return nil }
                let raw = price * pos.shares

                return (value: StockSageCurrency.majorUnitValue(symbol: pos.symbol, rawValue: raw),
                        currency: conversionCurrencyForSymbol(pos.symbol))
            }
            let fxRates: [String: Double] = Dictionary(uniqueKeysWithValues:
                Set(ccyHoldings.map(\.currency)).subtracting(["USD"]).compactMap { ccy -> (String, Double)? in

                    fxRateToUSD(ccy).map { (ccy, $0) }
                })

            if let cb = StockSageCurrency.breakdown(holdings: ccyHoldings, ratesToBase: fxRates, base: "USD"),
               cb.hasFXRisk || cb.exposures.count > 1 || !cb.unpriced.isEmpty {
                Text("Currency exposure (base USD)").font(.system(size: mvFont10, weight: .semibold)).foregroundStyle(.secondary)
                ForEach(cb.exposures) { e in
                    HStack(spacing: DS.Space.sm) {
                        Text(e.currency).font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white).frame(width: 46, alignment: .leading)
                        Text(String(format: "%.0f%%", e.weight * 100)).font(.caption2).foregroundStyle(.secondary)
                        Spacer()
                        Text(e.baseValue.formatted(.number.precision(.fractionLength(0)))).font(.caption2).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(e.currency): \(Int((e.weight * 100).rounded())) percent of the priced book")
                }
                if let c = cb.concentration {
                    Text("⚠︎ \(Int(c.weight * 100))% in \(c.currency) — FX risk (currency moves swing your USD value).")
                        .font(.caption2).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                }
                if !cb.unpriced.isEmpty {
                    Text("Unpriced (track \(cb.unpriced.first ?? "")USD=X to convert): \(cb.unpriced.joined(separator: ", ")) — excluded from the split.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Text("Local prices assumed in each market's currency (London .L in pence may distort). Rates are snapshots; FX moves are real, un-modeled risk.")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(DS.Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).fill(DS.Bezel.cardFill)
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
            }
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
    }

    private func allocationGroup(_ title: String, _ slices: [AllocationBreakdown.Slice]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: mvFont10, weight: .semibold)).foregroundStyle(.secondary)
            ForEach(slices) { s in
                HStack(spacing: DS.Space.sm) {
                    Text(s.label).font(.system(size: mvFont11)).foregroundStyle(.white)
                        .frame(width: 92, alignment: .leading).lineLimit(1)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.08)).frame(height: 6)
                            Capsule().fill(DS.Palette.accent)
                                .frame(width: max(4, geo.size.width * s.fraction), height: 6)
                        }
                    }
                    .frame(height: 6)
                    Text(String(format: "%.0f%%", s.fraction * 100))
                        .font(.caption2).foregroundStyle(.secondary).frame(width: 36, alignment: .trailing)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(s.label) \(Int((s.fraction * 100).rounded())) percent")
            }
        }
    }

    // MARK: Correlation heatmap

    @ViewBuilder private var correlationHeatmapPanel: some View {
        if let c = store.correlation, c.symbols.count >= 2 {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                HStack(spacing: DS.Space.sm) {
                    Image(systemName: "square.grid.3x3.fill").font(.system(size: mvFont16)).foregroundStyle(DS.Palette.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Correlation heatmap").font(DS.Typography.titleM).foregroundStyle(.white)
                            .help(StockSageGlossary.heatmapHelp)
                        Text("Green = independent · red = moves together (concentration risk).")
                            .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    VStack(spacing: 2) {
                        ForEach(c.symbols.indices, id: \.self) { i in
                            HStack(spacing: 2) {
                                Text(String(c.symbols[i].prefix(6)))
                                    .font(.system(size: mvFont8, weight: .semibold)).foregroundStyle(.secondary)
                                    .frame(width: 46, alignment: .leading).lineLimit(1)
                                ForEach(c.symbols.indices, id: \.self) { j in
                                    let v = c.matrix[i][j]

                                    let defined = c.isDefined(i, j)
                                    Rectangle().fill(defined ? correlationColor(v) : DS.Palette.surfaceAlt)
                                        .frame(width: 26, height: 18)
                                        .overlay(Text(defined ? String(format: "%.1f", v) : "—")
                                            .font(.system(size: mvFont7, weight: .bold)).foregroundStyle(.white.opacity(defined ? 0.92 : 0.5)))
                                        .accessibilityElement(children: .ignore)
                                        .accessibilityLabel(defined
                                            ? "\(c.symbols[i]) vs \(c.symbols[j]), correlation \(String(format: "%.1f", v))"
                                            : "\(c.symbols[i]) vs \(c.symbols[j]), correlation undefined — one series has no price variation over the window")
                                }
                            }
                        }
                    }
                }
                if let cluster = StockSageCorrelationCluster.largest(c) {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "link").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.danger)
                        Text(cluster.note).font(.caption2).foregroundStyle(DS.Palette.danger)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Text("Pairwise daily-return correlation over the overlapping window — lower (greener) off-diagonal = better diversified. Computed on as few as ~5 overlapping days for a freshly-added name, so a few-point cell is a weak estimate, not a settled relationship; a “—” cell is undefined (a series with no price variation).")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(DS.Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).fill(DS.Bezel.cardFill)
                    RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                        .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
                }
            )
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                .stroke(DS.Palette.surfaceStroke, lineWidth: 1))

            .accessibilityElement(children: .contain)
            .accessibilityLabel("Correlation heatmap, \(c.symbols.count) symbols")
        }
    }

    private func correlationColor(_ v: Double) -> Color {
        if v > 0 { return DS.Palette.danger.opacity(0.22 + min(v, 1) * 0.55) }
        return DS.Palette.successSoft.opacity(0.22 + min(-v, 1) * 0.55)
    }

    // MARK: Trade journal

    private func rTxt(_ r: Double) -> String { String(format: "%+.2fR", r) }

    private var forwardScoreboardPanel: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "gauge.with.dots.needle.33percent").font(.system(size: mvFont16)).foregroundStyle(DS.Palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Forward scoreboard").font(DS.Typography.titleM).foregroundStyle(.white)
                    Text("The engine's paper track, marked forward — vs the trades you actually take.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }

            if let sb = paperStore.scoreboard {

                HStack(spacing: 1) {
                    scoreCell(title: "Closed only", value: sb.realizedN > 0 ? rTxt(sb.realizedAvgR) : "—",
                              sub: "\(sb.realizedN) resolved", tint: sb.realizedAvgR < 0 ? DS.Palette.danger : .white)
                    scoreCell(title: "Full book", value: rTxt(sb.fullAvgR),
                              sub: "\(sb.fullN) marked", tint: sb.fullAvgR < 0 ? DS.Palette.danger : DS.Palette.successSoft)
                    scoreCell(title: "Resolved", value: String(format: "%.0f%%", sb.resolvedFrac * 100),
                              sub: "\(sb.openMarked) open", tint: .white)
                }
                .clipShape(RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous))
                Text("The truth sits between the two. Only \(String(format: "%.0f%%", sb.resolvedFrac * 100)) has closed, and stops resolve before targets, so “closed only” over-states the loss; the full-book mark counts open positions at their current price (unrealized — they can still reverse). Both are typically ≈0 — the engine's value is risk-discipline, not a proven edge.")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(paperStore.trades.isEmpty
                     ? "No paper trades yet — the engine opens one per long idea on each scan."
                     : "Run a scan to update — the scoreboard needs current prices to mark the open book.")
                    .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 10)
            }

            let ownEdge = journal.edgeStats
            if ownEdge.closedWithR > 0 {
                Text("Your own realized track: \(rTxt(ownEdge.expectancyR)) over \(ownEdge.closedWithR) closed — \(paperStore.scoreboard.map { ownEdge.expectancyR > $0.realizedAvgR ? "ahead of the engine so far" : "behind the engine so far" } ?? "logged"). Both small; read at ~100 each.")
                    .font(.caption2).foregroundStyle(DS.Palette.accent).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Your own journal is empty — log the trades you actually take (below) to measure YOUR edge against the engine's track. That's the one experiment no dataset can run for you.")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            Text(StockSagePaperTrader.caveat)
                .font(.system(size: mvFont10)).foregroundStyle(.secondary.opacity(0.8)).fixedSize(horizontal: false, vertical: true)
        }
        .padding(DS.Space.md)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).fill(DS.Bezel.cardFill)
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
            }
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).stroke(DS.Palette.surfaceStroke, lineWidth: 1))
    }

    private func scoreCell(title: String, value: String, sub: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased()).font(.system(size: mvFont10, weight: .semibold)).foregroundStyle(.secondary).tracking(0.5)
            Text(value).font(.system(size: mvFont16, weight: .bold, design: .rounded)).foregroundStyle(tint)
                .contentTransition(.numericText())
            Text(sub).font(.system(size: mvFont10)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(DS.Palette.surfaceAlt)
    }

    private var tradeJournalPanel: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "book.closed.fill").font(.system(size: mvFont16)).foregroundStyle(DS.Palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Trade journal").font(DS.Typography.titleM).foregroundStyle(.white)
                        .help(StockSageGlossary.journalHelp)
                    Text("Log the trades you actually take, then close them to build your realized track record.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if !journal.trades.isEmpty {
                    Button {
                        let csv = StockSageJournalCSV.csv(journal.trades)
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(csv, forType: .string)
                    } label: {
                        Text("Copy CSV").font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Copy the whole journal as CSV (Excel / Sheets / Python-ready)")
                }
                Button { withAnimation(.easeOut(duration: 0.15)) { showAddTrade.toggle() } } label: {
                    HStack(spacing: 5) {
                        Image(systemName: showAddTrade ? "xmark" : "plus").font(.system(size: mvFont10, weight: .bold))
                        Text(showAddTrade ? "Close" : "Log trade").font(.system(size: mvFont11, weight: .semibold))
                    }
                    .foregroundStyle(.white).padding(.horizontal, 11).padding(.vertical, 6)
                    .background(DS.Palette.accent, in: Capsule())
                }.buttonStyle(LuxPressStyle())
            }

            lossLimitBanner

            if let health = journal.systemHealth {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: healthIcon(health.verdict)).font(.system(size: mvFont11)).foregroundStyle(healthColor(health.verdict))
                    Text(health.verdict.rawValue).font(.system(size: mvFont11, weight: .bold)).foregroundStyle(healthColor(health.verdict))
                    Text(health.reason).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }

            if showAddTrade { addTradeForm }

            let s = journal.stats
            if s.closed > 0 {
                HStack(spacing: DS.Space.sm) {
                    ideaMetric("Closed", "\(s.closed)")
                    ideaMetric("Win", String(format: "%.0f%%", s.winRate * 100),
                               color: s.winRate >= 0.5 ? DS.Palette.successSoft : DS.Palette.danger)
                    ideaMetric("Total R", String(format: "%+.2f", s.totalR),
                               color: s.totalR >= 0 ? DS.Palette.successSoft : DS.Palette.danger)
                    ideaMetric("Avg R", String(format: "%+.2f", s.avgR),
                               color: s.avgR >= 0 ? DS.Palette.successSoft : DS.Palette.danger)

                    ideaMetric("Realized P&L", realizedProfitText(s),
                               color: s.profitSymbol == nil ? DS.Palette.warningSoft
                                    : (s.totalProfit >= 0 ? DS.Palette.successSoft : DS.Palette.danger))
                        .help(s.profitSymbol == nil
                            ? "Closed trades span multiple currencies — a single total can't be summed honestly; see each trade's own P&L below."
                            : "Closed trades only — a record, not a promise of future results.")
                    Spacer(minLength: 0)
                }
                let edge = journal.edgeStats
                if edge.closedWithR > 0 {
                    HStack(spacing: DS.Space.sm) {
                        ideaMetric("Expectancy", String(format: "%+.2fR", edge.expectancyR),
                                   color: edge.expectancyR >= 0 ? DS.Palette.successSoft : DS.Palette.danger)
                        ideaMetric("Avg win", String(format: "+%.2fR", edge.avgWinR), color: DS.Palette.successSoft)
                        ideaMetric("Avg loss", String(format: "−%.2fR", edge.avgLossR), color: DS.Palette.danger)
                        ideaMetric("Payoff", edge.payoffRatio > 0 ? String(format: "%.2f", edge.payoffRatio) : "—")
                        ideaMetric("PF", edge.profitFactor.map { String(format: "%.2f", $0) } ?? "—",

                                   color: edge.profitFactor.map { $0 >= 1 } ?? true ? DS.Palette.successSoft : DS.Palette.danger)
                        Spacer(minLength: 0)
                    }
                    if let pf = edge.profitFactor {
                        Text(String(format: "Profit factor %.2f — for every 1R you lost, you won %.2fR (>1 = net positive). R-based; a record, not a promise.", pf, pf))
                            .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Text("Expectancy = R you make per trade on average. Positive = the system has paid you so far; it's a record, not a promise.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    let excludedNoR = journal.closed.count - edge.closedWithR
                    if excludedNoR > 0 {
                        Text("\(excludedNoR) closed trade\(excludedNoR == 1 ? "" : "s") excluded from the edge — logged with entry == stop, so R is undefined (no risk to measure against).")
                            .font(.caption2).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                    }
                    if let ci = journal.expectancyCI {
                        Text(ci.note).font(.caption2)
                            .foregroundStyle(ci.isSignificant ? DS.Palette.successSoft : DS.Palette.warningSoft)
                            .fixedSize(horizontal: false, vertical: true)
                        if let sig = journal.tradesToSignificance, sig.more > 0 {
                            Text("≈ \(sig.more) more trades to confirm the edge at 2σ (95%).")
                                .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        if let trend = journal.expectancyTrend {
                            Text(String(format: "Recent %+.2fR vs early %+.2fR — %@.", trend.recentR, trend.earlyR, trend.direction.rawValue))
                                .font(.caption2)
                                .foregroundStyle(trend.direction == .improving ? DS.Palette.successSoft
                                                 : (trend.direction == .fading ? DS.Palette.danger : .secondary))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if let streak = journal.streakSummary {
                    let run = streak.streakCount == 0 ? "—"
                        : "\(streak.streakCount) \(streak.streakIsWin ? "win" : "loss")\(streak.streakCount == 1 ? "" : (streak.streakIsWin ? "s" : "es"))"
                    Text(String(format: "Best %+.2fR (%@) · worst %+.2fR (%@) · current run: %@",
                                streak.bestR, streak.bestSymbol, streak.worstR, streak.worstSymbol, run))
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if let hp = journal.holdingPeriod {
                    Text(hp.note).font(.caption2)
                        .foregroundStyle(hp.ridingLosers ? DS.Palette.warningSoft : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let risk = journal.equityRisk {
                    Text(String(format: "Worst losing run: %d · max drawdown −%.2fR (your realized path so far).",
                                risk.maxConsecutiveLosses, risk.maxDrawdownR))
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

                    if let riskFrac = parsedRiskFraction {
                        if let dd = StockSageRiskOfRuin.scenario(losses: risk.maxConsecutiveLosses, fraction: riskFrac) {
                            Text(String(format: "Stay in the game: %d 1R stops in a row at %g%%/trade ≈ −%.1f%% to the account — %@",
                                        dd.losses, riskFrac * 100, dd.drawdownPct * 100,
                                        dd.isSteep ? "size down; surviving variance is how velocity compounds."
                                                   : "survivable — staying in the game is what lets velocity pay off."))
                                .font(.caption2)
                                .foregroundStyle(dd.isSteep ? DS.Palette.warningSoft : .secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .help(StockSageGlossary.explain(.drawdownSurvival))
                        }

                        if let mc = StockSageMonteCarloRuin.simulate(journal.trades, riskFraction: riskFrac) {
                            Text(String(format: "Forward ruin risk (%d sims @ %g%%/trade): P(ruin) %.1f%% · P(>20%% drawdown) %.0f%% · max drawdown ~%.0f%% typical, %.0f%% 95th-pct — bootstrapped from your %d closed trades.",
                                        mc.sims, riskFrac * 100, mc.pRuin * 100, mc.p20DrawdownProb * 100,
                                        mc.medianMaxDD * 100, mc.p95MaxDD * 100, mc.sampleSize))
                                .font(.caption2)
                                .foregroundStyle(mc.pRuin > 0.05 ? DS.Palette.warningSoft : .secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .help(StockSageMonteCarloRuin.caveat)

                                .accessibilityLabel(String(format: "Forward ruin risk from %d simulations at %g percent risk per trade. Probability of ruin %.1f percent. Probability of a drawdown over 20 percent, %.0f percent. Typical maximum drawdown %.0f percent, 95th percentile %.0f percent. Bootstrapped from your %d closed trades.",
                                        mc.sims, riskFrac * 100, mc.pRuin * 100, mc.p20DrawdownProb * 100,
                                        mc.medianMaxDD * 100, mc.p95MaxDD * 100, mc.sampleSize))
                                .accessibilityHint(StockSageMonteCarloRuin.caveat)
                        }
                    } else {
                        Text("Enter risk % to estimate drawdown survival.")
                            .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let comp = journal.compounding, comp.multiples.count >= 2 {
                    let up = comp.finalMultiple >= 1
                    VStack(alignment: .leading, spacing: 3) {
                        Text(comp.isRuined
                             ? String(format: "Wiped out at %.0f%%/trade — the account hit ruin on this or an earlier trade.", comp.fraction * 100)
                             : String(format: "Compounded to ×%.2f at %.0f%%/trade", comp.finalMultiple, comp.fraction * 100))
                            .font(.system(size: mvFont11, weight: .semibold))
                            .foregroundStyle(up ? DS.Palette.successSoft : DS.Palette.danger)
                        Sparkline(values: comp.multiples)
                            .stroke(up ? DS.Palette.successSoft : DS.Palette.danger,
                                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                            .frame(height: 26).opacity(0.9)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(comp.isRuined
                                ? "Compounding curve, wiped out"
                                : String(format: "Compounding curve, currently ×%.2f", comp.finalMultiple))
                        Text("Your OWN logged R compounded at a fixed risk % — the past path of your trades, NOT a projection of future returns.")
                            .font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    .help(StockSageGlossary.explain(.compounding))
                }
                if journal.closed.count >= 20,
                   let proj = StockSageJournal.projectGrowth(expectancyR: journal.edgeStats.expectancyR, trades: 100, fraction: 0.01) {
                    Text(String(format: "What-if (HYPOTHETICAL): at your measured %+.2fR/trade & 1%%/trade, 100 trades ≈ ×%.2f. %@",
                                proj.expectancyR, proj.multiple, MoneyVelocityCopy.growthProjection))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .help("A deterministic compounding of your measured average R — it ignores variance and drawdown, which make the real path lower and bumpier. Not advice, not a forecast.")
                }
                if let dist = journal.rDistribution, dist.total >= 3 {
                    let maxC = max(dist.bins.map(\.count).max() ?? 1, 1)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("R-multiple distribution").font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white)
                        HStack(alignment: .bottom, spacing: DS.Space.sm) {
                            ForEach(dist.bins.indices, id: \.self) { i in
                                let bin = dist.bins[i]
                                VStack(spacing: 2) {
                                    Text("\(bin.count)").font(.system(size: mvFont8)).foregroundStyle(.secondary)
                                    RoundedRectangle(cornerRadius: 2)
                                        .fill(i < 2 ? DS.Palette.danger : DS.Palette.successSoft)
                                        .frame(width: 26, height: max(2, CGFloat(bin.count) / CGFloat(maxC) * 26))
                                    Text(bin.label).font(.system(size: mvFont7)).foregroundStyle(.secondary)
                                }
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("\(bin.label): \(bin.count) trades")
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
                let months = journal.monthlyPnL
                if months.count >= 2 {
                    Text("By month").font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white)
                    ForEach(months.prefix(6)) { mo in
                        HStack(spacing: DS.Space.sm) {
                            Text(mo.month).font(.system(size: mvFont11)).foregroundStyle(.white).frame(width: 72, alignment: .leading)
                            Text("\(mo.trades) tr").font(.caption2).foregroundStyle(.secondary)
                            Spacer()
                            Text(String(format: "%+.2fR", mo.totalR)).font(.system(size: mvFont11, weight: .semibold))
                                .foregroundStyle(mo.totalR >= 0 ? DS.Palette.successSoft : DS.Palette.danger)
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .frame(minWidth: 60, alignment: .trailing)
                        }
                    }
                }
                let years = journal.yearlyPnL
                if !years.isEmpty {
                    Text("By year (realized — record-keeping, not tax advice)")
                        .font(.system(size: mvFont10, weight: .semibold)).foregroundStyle(.secondary)
                    ForEach(years) { yr in
                        HStack(spacing: DS.Space.sm) {
                            Text(yr.year).font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white).frame(width: 48, alignment: .leading)
                            Text("\(yr.trades) tr · \(Int(yr.winRate * 100))% win").font(.caption2).foregroundStyle(.secondary)
                            Spacer()

                            Text(yr.profitSymbol.map { StockSageCurrency.signedAmount(yr.realizedDollars, symbol: $0) } ?? "mixed")
                                .font(.system(size: mvFont11, weight: .semibold))
                                .foregroundStyle(yr.profitSymbol == nil ? DS.Palette.warningSoft
                                     : (yr.realizedDollars >= 0 ? DS.Palette.successSoft : DS.Palette.danger))
                                .help(yr.profitSymbol == nil ? "This year's trades span multiple currencies — a single total can't be summed honestly." : "")

                            Text(String(format: "%+.1fR", yr.totalR)).font(.caption2).foregroundStyle(.secondary)
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .frame(width: 56, alignment: .trailing)
                        }
                    }
                }
                let sides = journal.sideStats
                if sides.count == 2 {
                    Text("By side").font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white)
                    ForEach(sides) { s in
                        let rel = StockSageJournal.reliability(s)
                        HStack(spacing: DS.Space.sm) {
                            Text(s.side.rawValue).font(.system(size: mvFont11)).foregroundStyle(.white).frame(width: 60, alignment: .leading)
                            Text(rel.isReliable
                                 ? "\(s.trades) tr · \(Int(s.winRate * 100))% win · \(String(format: "%+.2f", s.avgR))R avg"
                                 : "\(s.trades) tr · \(rel.tooFewLabel)")
                                .font(.caption2).foregroundStyle(rel.isReliable ? Color.secondary : DS.Palette.warningSoft)
                            Spacer()
                            Text(String(format: "%+.2fR", s.totalR)).font(.system(size: mvFont11, weight: .semibold))
                                .foregroundStyle(s.totalR >= 0 ? DS.Palette.successSoft : DS.Palette.danger)
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .frame(minWidth: 60, alignment: .trailing)
                        }
                    }
                }
                let sectors = journal.sectorPnL
                if sectors.count >= 2 {
                    Text("By sector").font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white)
                    ForEach(sectors) { sec in
                        let rel = StockSageJournal.reliability(sec)
                        HStack(spacing: DS.Space.sm) {
                            Text(sec.sector).font(.system(size: mvFont11)).foregroundStyle(.white)
                                .frame(width: 96, alignment: .leading).lineLimit(1)
                            Text(rel.isReliable ? "\(sec.trades) tr · \(Int(sec.winRate * 100))% win"
                                                : "\(sec.trades) tr · \(rel.tooFewLabel)")
                                .font(.caption2).foregroundStyle(rel.isReliable ? Color.secondary : DS.Palette.warningSoft)
                            Spacer()
                            Text(String(format: "%+.2fR", sec.totalR)).font(.system(size: mvFont11, weight: .semibold))
                                .foregroundStyle(sec.totalR >= 0 ? DS.Palette.successSoft : DS.Palette.danger)
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .frame(minWidth: 60, alignment: .trailing)
                        }
                    }
                }
                if sides.count == 2 || sectors.count >= 2 {
                    Text(StockSageJournal.attributionCaveat)
                        .font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }

            if journal.trades.isEmpty {
                Text("No trades logged yet. \"Log trade\" records a decision you made — the journal tracks it, it doesn't endorse it.")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                if !journal.open.isEmpty {

                    if let acct = StockSageInput.positiveAmount(sizerAccount),
                       let heat = StockSagePortfolioHeat.compute(
                            openTrades: journal.open.compactMap { t -> (shares: Double, entry: Double, stop: Double)? in

                                let ccy = conversionCurrencyForSymbol(t.symbol)

                                guard let rate = fxRateToUSD(ccy) else { return nil }
                                let e = StockSageCurrency.majorUnitValue(symbol: t.symbol, rawValue: t.entry) * rate
                                let s = StockSageCurrency.majorUnitValue(symbol: t.symbol, rawValue: t.stop) * rate
                                return (shares: t.shares, entry: e, stop: s)
                            },
                            accountSize: acct) {
                        let hc: Color = heat.level == .hot ? DS.Palette.danger
                            : (heat.level == .warm ? DS.Palette.warningSoft : DS.Palette.successSoft)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Image(systemName: "flame.fill").font(.system(size: mvFont11)).foregroundStyle(hc)
                                Text("Portfolio heat — \(heat.verdict)")
                                    .font(.system(size: mvFont9, weight: .medium)).foregroundStyle(hc)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Text(heat.caveat).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("Portfolio heat: \(Int(heat.heatPct * 100)) percent of account at open risk across \(heat.openCount) trades")
                    }
                    Text("Open").font(.system(size: mvFont10, weight: .semibold)).foregroundStyle(.secondary)

                    let urgentActs = StockSageJournal.openActions(journal.open, mark: { currentPrice($0) })
                        .filter(\.isUrgent)
                    ForEach(urgentActs) { act in
                        Text("⚠︎ \(act.symbol) — \(act.kind.rawValue): \(act.detail)")
                            .font(.system(size: mvFont9, weight: .semibold))
                            .foregroundStyle(act.kind == .stopHit ? DS.Palette.danger : DS.Palette.successSoft)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel("\(act.symbol) \(act.kind.rawValue). \(act.detail)")
                    }
                    ForEach(journal.open) { journalOpenRow($0) }
                }
                if !journal.closed.isEmpty {
                    Text("Closed").font(.system(size: mvFont10, weight: .semibold)).foregroundStyle(.secondary)
                    ForEach(journal.closed) { journalClosedRow($0) }
                }
            }

            measuredSlippageLine
            Text(StockSageJournal.caveat).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(DS.Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).fill(DS.Bezel.cardFill)
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
            }
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
    }

    private var measuredSlippageLine: some View {
        let slip = StockSageJournal.measuredSlippage(journal.trades)
        let text: String
        if let slip, slip.meetsFloor {
            text = String(format: "Measured slippage: median %+.1f bps/leg over %d legs (your fills) — assumed: %.1f bps/leg (half the asset-class round-trip table).",
                          slip.medianBps, slip.legs, slip.assumedMedianBpsPerLeg)
        } else {
            let n = slip?.legs ?? 0
            text = "Not enough fill data — enter fill prices to measure your real costs (\(n) of 5 legs)."
        }
        return Text(text).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func healthColor(_ v: SystemHealth.Verdict) -> Color {
        switch v {
        case .strong: return DS.Palette.successSoft
        case .developing: return DS.Palette.accent
        case .unproven: return DS.Palette.textSecondary
        case .negative: return DS.Palette.danger
        }
    }
    private func healthIcon(_ v: SystemHealth.Verdict) -> String {
        switch v {
        case .strong: return "checkmark.seal.fill"
        case .developing: return "chart.line.uptrend.xyaxis"
        case .unproven: return "questionmark.circle"
        case .negative: return "exclamationmark.triangle.fill"
        }
    }

    private var tomTiltDisclosureSuffix: String {

        MoneyVelocityCopy.tomTiltSuffix(seasonalityPopulated: !store.seasonality.isEmpty)
    }

    private func weeklyGrossHelp(_ base: String, tradingDays: Double? = nil, netFigure: Bool = false) -> String {
        var s = base
        let days = tradingDays ?? StockSageExpectedValue.tradingDaysForLane(store.ideas, holds: velocityHolds, calibration: store.convictionCalibration)
        if var note = StockSageExpectedValue.weeklyTurnoverNote(
            store.ideas, tradingDays: days, holds: velocityHolds, calibration: store.convictionCalibration) {
            if netFigure {
                note = note.replacingOccurrences(
                    of: "every re-entry pays the est. round-trip costs this gross figure excludes",
                    with: "every re-entry pays the est. round-trip costs — already charged in this net figure")
            }
            s += "\n\n" + note
        }
        s += "\n\n" + StockSageRefuseList.policyNote
        return s
    }

    @ViewBuilder private var lossLimitBanner: some View {
        let state = StockSageLossLimit.evaluate(
            closedTrades: journal.trades,
            policy: LossLimitPolicy(maxDailyLossR: 3, maxWeeklyLossR: 6, standDownLossRun: 3),
            now: Date())
        switch state.status {
        case .ok:
            EmptyView()
        case .halted:
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "hand.raised.fill").font(.system(size: mvFont13, weight: .bold)).foregroundStyle(.white)
                    Text("STOP TRADING").font(.system(size: mvFont12, weight: .heavy)).foregroundStyle(.white)
                    Spacer()
                }
                if let reason = state.haltReason {
                    Text(reason).font(.system(size: mvFont11, weight: .semibold))
                        .foregroundStyle(.white).fixedSize(horizontal: false, vertical: true)
                }
                Text(state.caveat).font(.system(size: mvFont9))
                    .foregroundStyle(.white.opacity(0.82)).fixedSize(horizontal: false, vertical: true)
            }
            .padding(DS.Space.sm).frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.Palette.danger.opacity(0.85), in: RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous).stroke(DS.Palette.danger, lineWidth: 1.5))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Stop trading. \(state.haltReason ?? ""). \(state.caveat)")
        case .warn:

            let dailyR    = state.dailyRealizedR
            let weeklyUsd = state.weeklyRealized
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.warningSoft)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Approaching your loss limit \u{2014} ease off and size down.")
                        .font(.caption2).foregroundStyle(.secondary)
                    Text(String(format: "Today: %@%.1fR (daily limit 3R) \u{B7} This week: %@$%.0f (weekly limit varies by account).",
                                dailyR < 0 ? "\u{2212}" : "+", abs(dailyR), weeklyUsd < 0 ? "\u{2212}" : "+", abs(weeklyUsd)))
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 4)
            .accessibilityLabel(String(format: "Approaching loss limit. %@ %.1fR today and %@ $%.0f this week. Ease off and size down.",
                                       dailyR < 0 ? "Down" : "Up", abs(dailyR), weeklyUsd < 0 ? "down" : "up", abs(weeklyUsd)))
        }
    }

    private var addTradeForm: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: DS.Space.sm) {
                journalField("Symbol", text: $draftSymbol, width: 90)
                Picker("", selection: $draftSide) {
                    ForEach(TradeRecord.Side.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.segmented).frame(width: 130)
                Spacer(minLength: 0)
            }
            HStack(spacing: DS.Space.sm) {
                journalField("Entry", text: $draftEntry)
                journalField("Stop", text: $draftStop)
                journalField("Target", text: $draftTarget)
                journalField("Shares", text: $draftShares)
            }
            HStack(spacing: DS.Space.sm) {
                journalField("Planned px (opt)", text: $draftPlannedEntry, width: 100)
                    .help("What the plan quoted when you decided to enter. Measures your real execution cost vs. the plan — never changes P&L.")
                journalField("Fill px (opt)", text: $draftEntryFill, width: 100)
                    .help("Your actual entry fill price. Measures your real execution cost vs. the plan — never changes P&L.")
                Spacer(minLength: 0)
            }
            journalField("Note (optional)", text: $draftNote, width: 280)

            if let e = StockSageInput.positiveAmount(draftEntry),
               let st = StockSageInput.positiveAmount(draftStop),
               let tg = StockSageInput.positiveAmount(draftTarget),
               let rr = StockSageRewardRisk.assess(entry: e, stop: st, target: tg) {
                Text(rr.note).font(.system(size: mvFont9))
                    .foregroundStyle(rr.quality == .poor ? DS.Palette.warningSoft : .secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let tickNote = StockSageTickSize.placeabilityNote(
                symbol: draftSymbol,
                entry: StockSageInput.positiveAmount(draftEntry),
                stop: StockSageInput.positiveAmount(draftStop),
                target: StockSageInput.positiveAmount(draftTarget)) {
                Text("⚠ " + tickNote).font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                Button { saveDraftTrade() } label: {
                    Text("Save").font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 6).background(DS.Palette.accent, in: Capsule())
                }.buttonStyle(LuxPressStyle()).disabled(!draftIsValid)
                if !draftIsValid {
                    Text("Symbol, entry, stop, shares required — protective stop (below entry for Long, above for Short); optional target must be on the profit side.")
                        .font(.system(size: mvFont9)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.04)))
    }

    private func journalField(_ placeholder: String, text: Binding<String>, width: CGFloat = 70) -> some View {
        TextField(placeholder, text: text)
            .textFieldStyle(.plain).font(.system(size: mvFont12))
            .padding(.horizontal, 8).padding(.vertical, 6).frame(width: width)
            .background(RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous).fill(Color.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous).stroke(DS.Palette.surfaceStroke, lineWidth: 1))
    }

    private var draftIsValid: Bool {

        guard !draftSymbol.trimmingCharacters(in: .whitespaces).isEmpty,
              let e = StockSageInput.positiveAmount(draftEntry),
              let st = StockSageInput.positiveAmount(draftStop),
              let sh = StockSageInput.positiveAmount(draftShares),
              e != st,

              (draftSide == .long ? st < e : st > e) else { return false }

        if let tgt = StockSageInput.positiveAmount(draftTarget) {
            guard draftSide == .long ? tgt > e : tgt < e else { return false }
        }

        let plannedEntryOK = draftPlannedEntry.trimmingCharacters(in: .whitespaces).isEmpty
            || StockSageInput.positiveAmount(draftPlannedEntry) != nil
        let entryFillOK = draftEntryFill.trimmingCharacters(in: .whitespaces).isEmpty
            || StockSageInput.positiveAmount(draftEntryFill) != nil
        guard plannedEntryOK, entryFillOK else { return false }
        return true
    }

    private func saveDraftTrade() {
        guard draftIsValid,
              let e = StockSageInput.positiveAmount(draftEntry),
              let st = StockSageInput.positiveAmount(draftStop),
              let sh = StockSageInput.positiveAmount(draftShares) else { return }
        let trimmedNote = draftNote.trimmingCharacters(in: .whitespaces)
        let trade = TradeRecord(symbol: draftSymbol.trimmingCharacters(in: .whitespaces).uppercased(),
                                side: draftSide, entry: e, stop: st, target: StockSageInput.positiveAmount(draftTarget),
                                shares: sh, openedAt: Date(),
                                note: trimmedNote.isEmpty ? nil : trimmedNote, conviction: draftConviction,
                                plannedEntry: StockSageInput.positiveAmount(draftPlannedEntry),
                                entryFill: StockSageInput.positiveAmount(draftEntryFill))
        journal.add(trade)
        draftSymbol = ""; draftEntry = ""; draftStop = ""; draftTarget = ""; draftShares = ""; draftNote = ""
        draftConviction = nil
        draftPlannedEntry = ""; draftEntryFill = ""
        draftSide = .long
        withAnimation(.easeOut(duration: 0.15)) { showAddTrade = false }
    }

    private func isLoggableIdea(_ action: TradeAdvice.Action) -> Bool {
        switch action {
        case .strongBuy, .buy, .sell, .reduce: return true
        case .hold, .avoid: return false
        }
    }

    private func prefillTradeFromIdea(_ idea: StockSageIdea) {
        let bearish = idea.advice.action == .sell || idea.advice.action == .reduce
        draftSymbol = idea.symbol
        draftEntry = adaptivePrice(idea.price)

        draftStop = idea.advice.stopPrice.map { adaptivePrice($0) } ?? ""
        draftTarget = idea.advice.targetPrice.map { adaptivePrice($0) } ?? ""
        draftShares = ""

        draftNote = "From idea: \(idea.advice.action.rawValue), signal strength \(Int(idea.advice.conviction * 100))/100"
        draftConviction = idea.advice.conviction
        draftSide = bearish ? .short : .long
        showAddTrade = true
        selectedIdea = nil
        section = .portfolio
    }

    private func journalOpenRow(_ trade: TradeRecord) -> some View {
        let mark = currentPrice(trade.symbol)
        let pnl = mark.map { trade.profit(at: $0) }
        let r = mark.flatMap { trade.rMultiple(at: $0) }

        let act = StockSageJournal.openActions([trade], mark: { currentPrice($0) }).first

        var a11y = "\(trade.side.rawValue) \(trade.symbol), entry \(adaptivePrice(trade.entry))"
        a11y += pnl.map { ", unrealized \(StockSageCurrency.signedAmount($0, symbol: trade.symbol))" } ?? ", no live price"
        if let r { a11y += String(format: ", %+.2f R", r) }
        if let act { a11y += ", \(act.kind.rawValue): \(act.detail)" }
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: DS.Space.sm) {
                Text(trade.symbol).font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white).frame(width: 64, alignment: .leading).lineLimit(1)
                Text(trade.side.rawValue).font(.system(size: mvFont9, weight: .semibold))
                    .foregroundStyle(trade.side == .long ? DS.Palette.successSoft : DS.Palette.danger)
                Text("@ \(adaptivePrice(trade.entry))").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                if let pnl, let r {

                    Text(StockSageCurrency.signedAmount(pnl, symbol: trade.symbol)).font(.system(size: mvFont11, weight: .semibold))
                        .foregroundStyle(pnl >= 0 ? DS.Palette.successSoft : DS.Palette.danger)
                    Text(String(format: "%+.2fR", r)).font(.caption2).foregroundStyle(.secondary).frame(width: 48, alignment: .trailing)
                } else {
                    Text("no live px").font(.caption2).foregroundStyle(.secondary)
                }
                Button {
                    closeExitText = mark.map { adaptivePrice($0) } ?? ""
                    closePlannedExitText = ""; closeExitFillText = ""
                    withAnimation(.easeOut(duration: 0.12)) { closingTradeID = (closingTradeID == trade.id) ? nil : trade.id }
                } label: {
                    Text(closingTradeID == trade.id ? "Cancel" : "Close").font(.system(size: mvFont10, weight: .semibold)).foregroundStyle(.secondary)
                }.buttonStyle(.plain)
                .accessibilityLabel(closingTradeID == trade.id ? "Cancel closing \(trade.symbol)" : "Close \(trade.symbol) position")
            }
            if let note = trade.note, !note.isEmpty {
                Text(note).font(.system(size: mvFont9)).foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }

            let plannedHold = StockSageAllocation.assetClass(trade.symbol) == "Crypto" ? Int(cryptoHoldDays) : Int(equityHoldDays)
            if let ts = StockSageTimeStop.suggest(openedAt: trade.openedAt, now: Date(), daysToHold: plannedHold), ts.shouldExit {
                Text("⏳ \(ts.rationale)").font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel("Time stop: held \(ts.daysHeld) days, past the \(plannedHold) day plan")
            }
            if let act {
                Text("\(act.kind.rawValue) — \(act.detail)")
                    .font(.system(size: mvFont9, weight: act.isUrgent ? .semibold : .regular))
                    .foregroundStyle(openActionColor(act.kind))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if closingTradeID == trade.id {
                HStack(spacing: DS.Space.sm) {
                    journalField("Exit px", text: $closeExitText, width: 80)
                    journalField("Plan px (opt)", text: $closePlannedExitText, width: 100)
                        .help("What the plan quoted when you decided to exit. Measures your real execution cost vs. the plan — never changes P&L.")
                    journalField("Fill px (opt)", text: $closeExitFillText, width: 100)
                        .help("Your actual exit fill price. Measures your real execution cost vs. the plan — never changes P&L.")
                    Button {
                        guard let exit = StockSageInput.positiveAmount(closeExitText) else { return }
                        journal.close(trade.id, exitPrice: exit,
                                     plannedExit: StockSageInput.positiveAmount(closePlannedExitText),
                                     exitFill: StockSageInput.positiveAmount(closeExitFillText))
                        closingTradeID = nil
                        closePlannedExitText = ""; closeExitFillText = ""
                    } label: {
                        Text("Confirm close").font(.system(size: mvFont10, weight: .semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 10).padding(.vertical, 5).background(DS.Palette.danger, in: Capsule())
                    }.buttonStyle(LuxPressStyle()).disabled(!closeIsValid)
                    Spacer(minLength: 0)
                }

                if let exit = StockSageInput.positiveAmount(closeExitText) {
                    let pnl = trade.profit(at: exit)
                    let rStr = trade.rMultiple(at: exit).map { String(format: " · %+.2fR", $0) } ?? ""
                    Text("Closing here: \(StockSageCurrency.signedAmount(pnl, symbol: trade.symbol))\(rStr)")
                        .font(.system(size: mvFont9, weight: .semibold))
                        .foregroundStyle(pnl >= 0 ? DS.Palette.successSoft : DS.Palette.danger)
                        .accessibilityLabel("Closing at \(adaptivePrice(exit)) realizes \(StockSageCurrency.signedAmount(pnl, symbol: trade.symbol))"
                            + (trade.rMultiple(at: exit).map { String(format: ", %+.2f R", $0) } ?? ""))

                    if let tickNote = StockSageTickSize.exitPlaceabilityNote(symbol: trade.symbol, exit: exit) {
                        Text("⚠ " + tickNote).font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(a11y)
    }

    /// Confirm-close gate: exit price required + parseable; the two optional realized-cost
    /// fields may be blank but block close if typed-and-unparseable (never silently drop to nil).
    private var closeIsValid: Bool {
        guard StockSageInput.positiveAmount(closeExitText) != nil else { return false }
        let plannedOK = closePlannedExitText.trimmingCharacters(in: .whitespaces).isEmpty
            || StockSageInput.positiveAmount(closePlannedExitText) != nil
        let fillOK = closeExitFillText.trimmingCharacters(in: .whitespaces).isEmpty
            || StockSageInput.positiveAmount(closeExitFillText) != nil
        return plannedOK && fillOK
    }

    private func openActionColor(_ kind: OpenAction.Kind) -> Color {
        switch kind {
        case .stopHit:              return DS.Palette.danger
        case .nearStop:             return DS.Palette.warningSoft
        case .targetHit, .inProfit: return DS.Palette.successSoft
        case .holding:              return .secondary
        }
    }

    private func journalClosedRow(_ trade: TradeRecord) -> some View {

        let exitStr = trade.exitPrice.map { adaptivePrice($0) } ?? "—"
        let pnlText: String
        let pnlColor: Color
        if let pnl = trade.realizedProfit {
            pnlText = StockSageCurrency.signedAmount(pnl, symbol: trade.symbol)
            pnlColor = pnl >= 0 ? DS.Palette.successSoft : DS.Palette.danger
        } else {
            pnlText = "—"
            pnlColor = .secondary
        }

        let slipLine: String? = {
            guard trade.entrySlippageBps != nil || trade.exitSlippageBps != nil else { return nil }
            let entryStr = trade.entrySlippageBps.map { String(format: "%+.1f bps", $0) } ?? "—"
            let exitStr = trade.exitSlippageBps.map { String(format: "%+.1f bps", $0) } ?? "—"
            return "slip: entry \(entryStr) · exit \(exitStr)"
        }()
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: DS.Space.sm) {
                Text(trade.symbol).font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white.opacity(0.85)).frame(width: 64, alignment: .leading).lineLimit(1)
                Text("\(adaptivePrice(trade.entry))→\(exitStr)").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Text(pnlText).font(.system(size: mvFont11, weight: .semibold))
                    .foregroundStyle(pnlColor)
                if let r = trade.realizedR {
                    Text(String(format: "%+.2fR", r)).font(.caption2).foregroundStyle(.secondary).frame(width: 48, alignment: .trailing)
                }
                Button { pendingJournalDeleteID = trade.id } label: {
                    Image(systemName: "trash").font(.system(size: mvFont9)).foregroundStyle(.secondary)
                }.buttonStyle(.plain)
                .accessibilityLabel("Delete \(trade.symbol) from journal")
            }
            if let slipLine {
                Text(slipLine).font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(trade.symbol), \(adaptivePrice(trade.entry)) to \(exitStr), realized \(pnlText)"
            + (trade.realizedR.map { String(format: ", %+.2f R", $0) } ?? ""))
        .confirmationDialog("Delete this logged trade?",
                            isPresented: Binding(get: { pendingJournalDeleteID == trade.id },
                                                 set: { if !$0 { pendingJournalDeleteID = nil } })) {
            Button("Delete \(trade.symbol)", role: .destructive) { journal.remove(trade.id); pendingJournalDeleteID = nil }
            Button("Cancel", role: .cancel) { pendingJournalDeleteID = nil }
        } message: { Text("Removes it from your realized P&L and edge stats. This can't be undone.") }
    }

    // MARK: Kelly position sizer

    private var kellySizerPanel: some View {

        let acct = StockSageInput.positiveAmount(kellyAccount)
        let payoff = StockSageInput.positiveAmount(kellyPayoff)
        let winPct = StockSageInput.percent(kellyWinRate)
        let k: KellyResult? = {
            guard let acct, let payoff, let winPct else { return nil }
            return StockSageKelly.compute(winRate: winPct / 100, payoffRatio: payoff, accountSize: acct)
        }()
        return VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "percent").font(.system(size: mvFont16)).foregroundStyle(DS.Palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Position sizer (Kelly)").font(DS.Typography.titleM).foregroundStyle(.white)
                        .help(StockSageGlossary.kellyHelp)
                    Text("Suggested fraction of capital to ALLOCATE (lose-the-whole-bet Kelly sizing) — NOT the ~1% stop-risk the position sizer uses.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            HStack(spacing: DS.Space.sm) {
                kellyField($kellyWinRate, "Win %", width: 56)
                kellyField($kellyPayoff, "Payoff R", width: 64)
                kellyField($kellyAccount, "Account $", width: 92)
                Spacer(minLength: 0)
            }
            if let bt = store.backtest, bt.isSignificant,
               let inp = StockSageKelly.inputs(winRate: bt.winRate, avgWinR: bt.avgWinR, avgLossR: bt.avgLossR) {
                Button {
                    kellyWinRate = String(format: "%.0f", inp.winRate * 100)
                    kellyPayoff = String(format: "%.2f", inp.payoffRatio)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.down.doc.fill").font(.system(size: mvFont10, weight: .semibold))
                        Text("Use \(store.backtestSymbol ?? "symbol") backtest (\(bt.trades) trades)")
                            .font(.system(size: mvFont10, weight: .semibold))
                    }
                    .foregroundStyle(DS.Palette.accent)
                }
                .buttonStyle(.plain)
                .help("Fill Win% and Payoff from the backtested win-rate and avg-win÷avg-loss — still a backward-looking estimate.")
            }
            if let ji = journal.kellyInputs {
                Button {
                    kellyWinRate = String(format: "%.0f", ji.winRate * 100)
                    kellyPayoff = String(format: "%.2f", ji.payoffRatio)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "book.closed.fill").font(.system(size: mvFont10, weight: .semibold))
                        Text("Use my journal (\(ji.n) trades)").font(.system(size: mvFont10, weight: .semibold))
                    }
                    .foregroundStyle(DS.Palette.accent)
                }
                .buttonStyle(.plain)
                .help("Fill Win% and Payoff from your OWN logged trades (≥10 closed, with wins and losses) — your real edge, not a backtest.")
            }
            if let k {
                HStack(spacing: 18) {
                    ideaMetric("Full Kelly", String(format: "%.1f%%", k.fullKelly * 100))
                    ideaMetric("Half", String(format: "%.1f%%", k.halfKelly * 100), color: DS.Palette.successSoft)
                    ideaMetric("Suggested", String(format: "%.1f%%", k.suggestedFraction * 100), color: DS.Palette.accent)
                    ideaMetric("Allocate $", String(format: "%.0f", k.dollarsToAllocate))
                    Spacer(minLength: 0)
                }
                Text(k.note).font(.caption2)

                    .foregroundStyle((k.fullKelly > 0 && k.halfKelly < StockSageKelly.maxFraction) ? DS.Palette.successSoft : DS.Palette.warningSoft)
                Text(k.caveat).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {

                Text("Enter a valid Win %, Payoff R, and Account $ to see a Kelly suggestion.")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(DS.Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).fill(DS.Bezel.cardFill)
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
            }
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
    }

    private func kellyField(_ text: Binding<String>, _ label: String, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: mvFont9, weight: .semibold)).foregroundStyle(.secondary)
            TextField("", text: text)
                .textFieldStyle(.plain).font(.system(size: mvFont13)).frame(width: width)
                .padding(.horizontal, 8).padding(.vertical, 5)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous)
                    .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
                .accessibilityLabel(label)
        }
    }

    // MARK: Portfolio risk analytics

    private var portfolioAnalyticsPanel: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "chart.pie.fill").font(.system(size: mvFont16)).foregroundStyle(DS.Palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Risk analytics").font(DS.Typography.titleM).foregroundStyle(.white)
                        .help(StockSageGlossary.analyticsHelp)
                    Text("Sharpe · drawdown · VaR · correlation across your holdings.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button { Task { await store.refreshPortfolioAnalytics() } } label: {
                    HStack(spacing: 6) {
                        Group {
                            if store.isLoadingAnalytics { ProgressView().controlSize(.small).tint(.white) }
                            else { Image(systemName: "function").font(.system(size: mvFont11, weight: .semibold)) }
                        }
                        Text(store.isLoadingAnalytics ? "Analyzing…" : "Analyze")
                            .font(.system(size: mvFont11_5, weight: .semibold)).contentTransition(.opacity)
                    }
                    .foregroundStyle(.white).padding(.horizontal, 11).padding(.vertical, 6)
                    .background(DS.Palette.accent, in: Capsule())
                }
                .buttonStyle(LuxPressStyle()).disabled(store.isLoadingAnalytics)
            }
            if let e = store.analyticsError {
                Text(e).font(.caption2).foregroundStyle(DS.Palette.warningSoft)
            }
            if let a = store.analytics {

                if store.analyticsError != nil {
                    Text("Showing previous analysis — re-run Analyze for updated numbers.")
                        .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if store.analyticsWeightsApproximate {
                    Text("⚠︎ Multi-currency book — these stats weight holdings by local-currency value without FX conversion, so the blend is approximate. Single-currency books are exact.")
                        .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 18) {
                    ideaMetric("Ann. return", String(format: "%+.1f%%", a.annualizedReturn),
                               color: a.annualizedReturn >= 0 ? DS.Palette.successSoft : DS.Palette.danger)
                    ideaMetric("Volatility", String(format: "%.1f%%", a.annualizedVolatility))
                    ideaMetric("Sharpe", a.sharpe.map { String(format: "%.2f", $0) } ?? "n/a",
                               color: a.sharpe == nil ? .secondary : (a.sharpe! >= 1 ? DS.Palette.successSoft : (a.sharpe! >= 0.3 ? .white : DS.Palette.danger)))
                    ideaMetric("Sortino", a.sortino.map { String(format: "%.2f", $0) } ?? "n/a")
                    Spacer(minLength: 0)
                }
                HStack(spacing: 18) {
                    ideaMetric("Max DD", String(format: "−%.1f%%", a.maxDrawdown), color: DS.Palette.danger)
                    ideaMetric("Calmar", a.calmar.map { String(format: "%.2f", $0) } ?? "n/a")
                    ideaMetric("VaR 95%", String(format: "−%.1f%%", a.valueAtRisk95), color: DS.Palette.danger)
                    ideaMetric("Avg corr", String(format: "%.2f", a.avgCorrelation))
                    if let beta = store.portfolioBeta {
                        ideaMetric("β vs S&P", String(format: "%.2f", beta),
                                   color: beta > 1.15 ? DS.Palette.warningSoft : (beta < 0 ? DS.Palette.accent : .white))
                            .help(StockSageGlossary.betaHelp)
                    }
                    Spacer(minLength: 0)
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text("Diversification").font(.caption2).foregroundStyle(.secondary)
                        Spacer()
                        Text(String(format: "%.0f / 100", a.diversificationScore)).font(.caption2).foregroundStyle(.white)
                    }
                    convictionMeter(a.diversificationScore / 100,
                                    color: a.diversificationScore >= 60 ? DS.Palette.successSoft
                                         : (a.diversificationScore >= 30 ? DS.Palette.warningSoft : DS.Palette.danger))
                }

                if store.analyticsError != nil {
                    Text("\(a.observations) days · \(a.holdingsAnalyzed) holdings (previous analysis) · \(a.caveat)")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else {
                    let totalPositions = StockSagePortfolio.shared.positions.count
                    let excludedCount = max(0, totalPositions - a.holdingsAnalyzed)
                    Text("\(a.observations) days · \(a.holdingsAnalyzed) of \(totalPositions) holdings\(excludedCount > 0 ? " — \(excludedCount) had no history and are excluded" : "") · \(a.caveat)")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(DS.Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).fill(DS.Bezel.cardFill)
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
            }
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
    }

    // MARK: Heatmap

    private var heatmap: some View {
        Group {
            if store.symbols.isEmpty {
                emptyState
                    .transition(.opacity)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
                    ForEach(store.symbols) { sym in
                        let change = sym.latest?.changePercent ?? 0
                        let heatHovered = hoveredHeatID == sym.id

                        let stale = sym.isStale()

                        let isNew = store.newListings.contains(sym.symbol.uppercased())
                        VStack(spacing: 3) {
                            Text(sym.symbol)
                                .font(.system(size: mvFont13, weight: .bold, design: .rounded))
                                .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                            Text(isNew ? "N/A (new)" : String(format: "%+.1f%%", change))
                                .font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white.opacity(0.92))
                                .contentTransition(.numericText())
                                .animation(DS.Motion.smooth, value: change)
                        }

                        .shadow(color: .black.opacity(0.35), radius: 1, y: 0.5)
                        .frame(maxWidth: .infinity).frame(height: 66)
                        .background(isNew ? Color.white.opacity(0.10) : heatColor(change),
                                   in: RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous))
                        .overlay(alignment: .topTrailing) {
                            if stale {
                                Image(systemName: "clock.fill")
                                    .font(.system(size: mvFont8)).foregroundStyle(.white.opacity(0.95))
                                    .padding(3)
                            }
                        }
                        .overlay(RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous)
                            .stroke(Color.white.opacity(heatHovered ? 0.22 : 0.08), lineWidth: 1))

                        .opacity(stale ? 0.85 : 1)
                        .scaleEffect(heatHovered ? 1.04 : 1.0)
                        .animation(DS.Motion.press, value: heatHovered)
                        .onHover { over in
                            withAnimation(DS.Motion.press) {
                                if over { hoveredHeatID = sym.id }
                                else if hoveredHeatID == sym.id { hoveredHeatID = nil }
                            }
                        }
                        .help(isNew
                              ? "\(sym.market) — newly listed, no prior close to compare against yet; not a real 0% move."
                              : (stale
                              ? "\(sym.market) — STALE: last quote \((sym.latest?.time).map { $0.formatted(.relative(presentation: .named)) } ?? "unknown"); market likely closed, not a live price."
                              : sym.market))
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(sym.symbol), \(isNew ? "newly listed, not yet evaluated" : String(format: "%+.1f percent", change))\(stale ? ", stale quote — market likely closed" : "")")
                        .transition(.scale(scale: 0.7).combined(with: .opacity))
                    }
                }

                .accessibilityElement(children: .contain)
                .accessibilityLabel("Market heatmap, \(store.symbols.count) symbols by price change")
                .animation(DS.Motion.smooth, value: store.symbols.count)
                .transition(.opacity)
            }
        }
        .animation(DS.Motion.smooth, value: store.symbols.isEmpty)
    }

    /// Tile color: green-to-red by change magnitude (gain → green, loss → red,
    /// flat → neutral). Opacity scales with the move so a big swing reads hotter.
    private func heatColor(_ change: Double) -> Color {
        if change > 0.05 { return DS.Palette.success.opacity(min(0.28 + change / 18, 0.85)) }
        if change < -0.05 { return DS.Palette.danger.opacity(min(0.28 + abs(change) / 18, 0.85)) }
        return Color.white.opacity(0.10)
    }

    // MARK: Signals

    private func signalListView(watchlistOnly: Bool) -> some View {
        let userSet = Set(store.userSymbols.map { $0.uppercased() })
        let displayed: [StockSageSymbol] = watchlistOnly
            ? store.symbols.filter { userSet.contains($0.symbol.uppercased()) }
            : store.symbols
        return VStack(spacing: DS.Space.sm) {
            addSymbolBar
            if store.symbols.isEmpty {
                emptyState
                    .transition(.opacity)
            } else if watchlistOnly && displayed.isEmpty {
                Text("Your watchlist is empty — add a ticker above or in Browse.")
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, DS.Space.sm)
                    .transition(.opacity)
            } else {
                HStack {
                    Spacer()
                    Menu {
                        ForEach(MarketSort.allCases) { s in
                            Button { sort = s } label: {
                                Label(s.title, systemImage: sort == s ? "checkmark" : "")
                            }
                        }
                    } label: {
                        Label("Sort: \(sort.title)", systemImage: "arrow.up.arrow.down")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .menuStyle(.borderlessButton).fixedSize()
                    .accessibilityLabel("Sort watchlist")
                }
                ForEach(sort.apply(displayed)) { signalCard($0)
                    .transition(.opacity.combined(with: .move(edge: .leading)))
                }
            }
        }
        .animation(DS.Motion.smooth, value: displayed.count)
    }

    private var addSymbolBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "magnifyingglass").font(.system(size: mvFont12)).foregroundStyle(.secondary)
                TextField("Track any ticker — AAPL · 2222.SR · BTC-USD · EURUSD=X", text: $newWatchSymbol)
                    .textFieldStyle(.plain).font(.system(size: mvFont13))
                    .onSubmit { Task { await addWatchSymbol() } }
                    .accessibilityLabel("Ticker to add to watchlist")
                if store.isAddingSymbol {
                    ProgressView().controlSize(.small).tint(DS.Palette.accent)
                } else {
                    Button { Task { await addWatchSymbol() } } label: {
                        Image(systemName: "plus.circle.fill").font(.system(size: mvFont18)).foregroundStyle(DS.Palette.accent)
                    }
                    .buttonStyle(LuxPressStyle())
                    .disabled(newWatchSymbol.trimmingCharacters(in: .whitespaces).isEmpty)
                    .help("Validate against a live quote, then add to the watchlist")
                    .accessibilityLabel("Add ticker to watchlist")
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(Color.white.opacity(0.08),
                        in: RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous)
                .stroke(DS.Palette.surfaceStroke, lineWidth: 1))

            let q = newWatchSymbol.trimmingCharacters(in: .whitespaces)
            let suggestions: [StockSageSymbol] = q.isEmpty ? [] :
                StockSageUniverse.search(q, limit: 6).filter { sug in
                    !store.symbols.contains { $0.symbol.uppercased() == sug.symbol.uppercased() }
                }
            if !suggestions.isEmpty {
                VStack(spacing: 0) {
                    ForEach(suggestions) { sug in
                        Button {
                            newWatchSymbol = sug.symbol
                            Task { await addWatchSymbol() }
                        } label: {
                            HStack(spacing: DS.Space.sm) {
                                Text(sug.symbol).font(.system(size: mvFont12, weight: .semibold)).foregroundStyle(.white)
                                    .frame(minWidth: 64, alignment: .leading)
                                Text(sug.market).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                Spacer(minLength: 0)
                                Image(systemName: "plus.circle").font(.system(size: mvFont12)).foregroundStyle(DS.Palette.accent)
                            }
                            .padding(.vertical, 5).padding(.horizontal, 8).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Add \(sug.symbol), \(sug.market)")
                    }
                }
                .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous)
                    .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
            }
            if let err = watchlistAddError {

                Text(err).font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
            Button { showBrowseMarkets = true } label: {
                Label("Browse all \(StockSageUniverse.catalog.count) tickers", systemImage: "square.grid.2x2")
                    .font(.system(size: mvFont11, weight: .medium)).foregroundStyle(DS.Palette.accent)
            }
            .buttonStyle(.plain)
            .help("Browse the full searchable directory by region & asset class; tap + to track any (fetches one quote).")
        }
        .animation(DS.Motion.smooth, value: watchlistAddError)

        .onChange(of: showBrowseMarkets) { watchlistAddError = nil }
        .sheet(isPresented: $showBrowseMarkets) { BrowseMarketsView(store: store) }
    }

    private func addWatchSymbol() async {
        watchlistAddError = nil
        await store.addSymbol(newWatchSymbol)

        watchlistAddError = store.addSymbolError
        if store.addSymbolError == nil { newWatchSymbol = "" }
    }

    private func signalCard(_ sym: StockSageSymbol) -> some View {
        let signal = StockSageSignalEngine.generateSignal(for: sym)
        let change = sym.latest?.changePercent ?? 0

        let flat = abs(change) <= 0.05
        let up = change > 0

        let isNew = store.newListings.contains(sym.symbol.uppercased())
        let hovered = hoveredSignalID == sym.id

        let stale = sym.isStale()
        return HStack(spacing: DS.Space.sm) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: DS.Space.xs) {
                    Text(sym.symbol).font(.system(size: mvFont15, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    if stale {
                        Image(systemName: "clock.fill").font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft)
                    }
                }
                Text(stale ? "\(sym.market) · stale" : sym.market).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                if let p = sym.latest?.price {
                    Text(adaptivePrice(p))
                        .font(.system(size: mvFont15, weight: .semibold)).foregroundStyle(.white)
                        .contentTransition(.numericText())
                        .animation(DS.Motion.smooth, value: p)
                }
                HStack(spacing: 3) {
                    if !isNew {
                        Image(systemName: flat ? "minus" : (up ? "arrow.up.right" : "arrow.down.right")).font(.system(size: mvFont9, weight: .bold))
                            .contentTransition(.symbolEffect(.replace))
                            .animation(DS.Motion.smooth, value: up)
                    }
                    Text(isNew ? "N/A (new)" : String(format: "%+.2f%%", change))
                        .font(.system(size: mvFont12, weight: .medium))
                        .contentTransition(.numericText())
                        .animation(DS.Motion.smooth, value: change)
                }
                .foregroundStyle(isNew ? Color.secondary : (flat ? Color.secondary : (up ? DS.Palette.successSoft : DS.Palette.danger)))
            }
            if let signal {
                VStack(alignment: .trailing, spacing: 3) {
                    Text(signal.recommendation.rawValue)
                        .font(.system(size: mvFont11, weight: .bold)).foregroundStyle(recTextColor(signal.recommendation))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(recColor(signal.recommendation), in: Capsule())

                    if signal.recommendation != .hold {
                        Text("strength \(Int(signal.confidence * 100))%").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 96, alignment: .trailing)
            }

            if sym.market == "★ My watchlist", hovered {
                Button { withAnimation(DS.Motion.smooth) { store.removeSymbol(sym.symbol) } } label: {
                    Image(systemName: "trash").font(.system(size: mvFont12)).foregroundStyle(DS.Palette.danger)
                }
                .buttonStyle(.plain)
                .help("Remove from watchlist")
                .accessibilityLabel("Remove \(sym.symbol) from watchlist")
                .transition(.opacity)
            }
        }
        .padding(DS.Space.sm)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .fill(hovered ? Color.white.opacity(0.055) : DS.Bezel.cardFill)
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
            }
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(hovered ? DS.Palette.accent.opacity(0.35) : DS.Palette.surfaceStroke, lineWidth: 1))
        .scaleEffect(hovered ? 1.008 : 1.0)

        .opacity(stale ? 0.85 : 1)
        .shadow(color: DS.Palette.accent.opacity(hovered ? 0.10 : 0), radius: 10, y: 3)
        .animation(DS.Motion.smooth, value: hovered)
        .contentShape(Rectangle())
        .onHover { over in
            withAnimation(DS.Motion.smooth) {
                if over { hoveredSignalID = sym.id }
                else if hoveredSignalID == sym.id { hoveredSignalID = nil }
            }
        }
        .help({
            var h = stale
                ? "STALE: last quote \((sym.latest?.time).map { $0.formatted(.relative(presentation: .named)) } ?? "unknown") — market likely closed, not a live price. \(signal?.reason ?? "")"
                : (signal?.reason ?? "")
            if isNew { h = "Newly listed — no prior close to compare against yet. " + h }
            return h
        }())
        .contextMenu {
            if sym.market == "★ My watchlist" {
                Button(role: .destructive) { store.removeSymbol(sym.symbol) } label: {
                    Label("Remove “\(sym.symbol)” from watchlist", systemImage: "trash")
                }
            }
        }
        .accessibilityElement(children: .combine)

        .accessibilityLabel("\(sym.symbol), \(sym.market), \(sym.latest.map { adaptivePrice($0.price) } ?? "no price"), \(isNew ? "newly listed, not yet evaluated" : String(format: "%+.1f percent", change)), signal \(signal?.recommendation.rawValue ?? "none")\(signal.flatMap { $0.recommendation != .hold ? ", strength \(Int($0.confidence * 100)) percent" : nil } ?? "")\(stale ? ", stale quote — market likely closed" : "")")
    }

    private func recColor(_ r: StockSageRecommendation) -> Color {
        switch r {
        case .strongBuy, .buy:   return DS.Palette.successSoft
        case .hold:              return DS.Palette.warningSoft
        case .sell, .strongSell: return DS.Palette.danger
        }
    }

    private func recTextColor(_ r: StockSageRecommendation) -> Color {
        switch r {
        case .sell, .strongSell: return .white
        default:                 return Color(white: 0.06)
        }
    }

    // MARK: Briefing

    private var briefingSection: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack {
                Text("Daily briefing")
                    .font(.system(size: mvFont16, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                Spacer()
                Button { Task { await generateBriefing() } } label: {
                    HStack(spacing: 6) {
                        Group {
                            if loadingBriefing { ProgressView().controlSize(.small).tint(.white) }
                            else { Image(systemName: "sparkles") }
                        }
                        .transition(.opacity)
                        .animation(DS.Motion.smooth, value: loadingBriefing)
                        Text(loadingBriefing ? "Generating…" : "Generate")
                            .contentTransition(.opacity)
                            .animation(DS.Motion.smooth, value: loadingBriefing)
                    }
                    .font(.system(size: mvFont11_5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(DS.Palette.accent, in: Capsule())
                    .shadow(color: DS.Palette.accent.opacity(0.25), radius: 4, y: 1)
                }
                .buttonStyle(LuxPressStyle())
                .disabled(loadingBriefing)
            }
            Text(briefing.isEmpty ? StockSageBriefingService.deterministicSummary(for: store.symbols) : briefing)
                .font(.callout).foregroundStyle(DS.Palette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .contentTransition(.opacity)
                .animation(DS.Motion.smooth, value: briefing.isEmpty)
            if !briefing.isEmpty, let generatedAt = briefingGeneratedAt {
                let stale = generatedAt < Date().addingTimeInterval(-4 * 3600)
                Text((stale ? "⚠︎ Generated " : "Generated ")
                     + generatedAt.formatted(.relative(presentation: .named)))
                    .font(.caption2)
                    .foregroundStyle(stale ? DS.Palette.warningSoft : Color.secondary)
            }
        }
        .padding(DS.Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .fill(DS.Bezel.cardFill)
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
            }
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(DS.Palette.surfaceStroke, lineWidth: 1))

        .onChange(of: store.symbols.map(\.symbol).sorted().joined()) { _ in
            briefing = ""
            briefingGeneratedAt = nil
        }
    }

    private func generateBriefing() async {
        loadingBriefing = true
        briefing = await StockSageBriefingService.generateBriefing(for: store.symbols)
        briefingGeneratedAt = Date()
        loadingBriefing = false
    }

    // MARK: Ideas (the advisor across the universe)

    private var ideasSection: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            ideasHeader
            bestOpportunityCard
            capitalAllocationCard
            fastLaneStrip
            todaysActionsCard
            alertsPanel
            strategyBacktestPanel
            backtestPanel
            if store.ideas.isEmpty {
                Text(store.isLoadingIdeas
                     ? "Analyzing every market on 1-year price history…"
                     : "Tap “Find ideas” to scan every market and rank the strongest rules-based setups.")
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 22)
                    .multilineTextAlignment(.center)
                    .transition(.opacity)
            } else {
                HStack(spacing: DS.Space.sm) {
                    Menu {
                        ForEach(IdeaSort.pickerCases, id: \.self) { s in
                            Button { ideaSort = s } label: { Label(s.label, systemImage: ideaSort == s ? "checkmark" : "") }
                        }
                    } label: {
                        Label("Sort: \(ideaSort.label)", systemImage: "arrow.up.arrow.down")
                            .font(.system(size: mvFont10)).foregroundStyle(DS.Palette.accent)
                    }
                    .menuStyle(.borderlessButton).fixedSize()
                    .accessibilityLabel("Sort ideas")
                    Menu {
                        ForEach(IdeaFilter.allCases) { f in
                            Button { ideaFilter = f } label: { Label(f.rawValue, systemImage: ideaFilter == f ? "checkmark" : "") }
                        }
                    } label: {
                        Label(ideaFilter == .all ? "Filter" : ideaFilter.rawValue, systemImage: "line.3.horizontal.decrease.circle")
                            .font(.system(size: mvFont10)).foregroundStyle(ideaFilter == .all ? .secondary : DS.Palette.accent)
                    }
                    .menuStyle(.borderlessButton).fixedSize()
                    .accessibilityLabel("Filter ideas by action")
                    Menu {
                        ForEach([0.0, 0.5, 0.6, 0.7, 0.8], id: \.self) { v in
                            Button { ideaMinConv = v } label: {
                                Label(v == 0 ? "Any signal strength" : "≥ \(Int(v * 100))%",
                                      systemImage: ideaMinConv == v ? "checkmark" : "")
                            }
                        }
                    } label: {
                        Label(ideaMinConv == 0 ? "Signal strength" : "≥ \(Int(ideaMinConv * 100))%", systemImage: "speedometer")
                            .font(.system(size: mvFont10)).foregroundStyle(ideaMinConv == 0 ? .secondary : DS.Palette.accent)
                    }
                    .menuStyle(.borderlessButton).fixedSize()
                    .accessibilityLabel("Minimum signal-strength filter")
                    HStack(spacing: DS.Space.xs) {
                        Image(systemName: "magnifyingglass").font(.system(size: mvFont10)).foregroundStyle(.secondary)
                        TextField("Search", text: $ideaSearch).textFieldStyle(.plain).font(.system(size: mvFont11))
                            .frame(width: 84)
                        if !ideaSearch.isEmpty {
                            Button { ideaSearch = "" } label: {
                                Image(systemName: "xmark.circle.fill").font(.system(size: mvFont10)).foregroundStyle(.secondary)
                            }.buttonStyle(.plain)
                                .accessibilityLabel("Clear idea search").help("Clear search")
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.white.opacity(0.06), in: Capsule())
                    .accessibilityLabel("Search ideas by symbol")
                    Spacer()
                }

                let shown = displayedIdeas
                if shown.isEmpty {
                    Text(ideasEmptyMessage)
                        .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity).padding(.vertical, 12)
                } else {
                    ideasSummaryStrip(shown)

                    let historyBySymbol = StockSageJournal.historyBySymbol(in: journal.trades)
                    let holdingsBySymbol = StockSagePortfolio.holdingBySymbol(in: portfolio.positions)
                    LazyVStack(spacing: DS.Space.sm) {
                        ForEach(shown) { ideaCard($0, holdingsBySymbol: holdingsBySymbol, historyBySymbol: historyBySymbol) }
                    }
                    .transition(.opacity)
                }
            }
        }
        .animation(DS.Motion.smooth, value: store.ideas.count)
    }

    @ViewBuilder private func ideasSummaryStrip(_ ideas: [StockSageIdea]) -> some View {
        let strong = ideas.filter { $0.advice.action == .strongBuy }.count

        let buys = ideas.filter { $0.advice.action == .strongBuy || $0.advice.action == .buy }.count
        let sells = ideas.filter { $0.advice.action == .sell || $0.advice.action == .reduce }.count
        let avgConv = ideas.isEmpty ? 0 : ideas.map(\.advice.conviction).reduce(0, +) / Double(ideas.count)
        let rrs = ideas.map(rewardRisk).filter { $0 > 0 }
        let avgRR = rrs.isEmpty ? 0 : rrs.reduce(0, +) / Double(rrs.count)
        HStack(spacing: DS.Space.sm) {
            summaryChip("\(ideas.count)", "shown", .white) { ideaFilter = .all; ideaMinConv = 0; ideaSearch = "" }
            if strong > 0 { summaryChip("\(strong)", "strong buy", DS.Palette.successSoft) { ideaFilter = .strongBuy } }
            if buys > 0 { summaryChip("\(buys)", "buys", .white) { ideaFilter = .buys } }
            if sells > 0 { summaryChip("\(sells)", "sells", DS.Palette.warningSoft) { ideaFilter = .sells } }

            summaryChip("\(Int((avgConv * 100).rounded()))%", "avg signal", help: "Average signal strength across the shown ideas — a rules-based score, not a probability.")
            if avgRR > 0 { summaryChip(String(format: "%.1f", avgRR), "avg R:R") }

            summaryChip("↕", ideaSort.label.lowercased() + " sort")
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private func summaryChip(_ value: String, _ label: String, _ valueColor: Color = .white,
                             help: String? = nil, action: (() -> Void)? = nil) -> some View {
        let chip = HStack(spacing: DS.Space.xs) {
            Text(value).font(.system(size: mvFont11, weight: .bold)).foregroundStyle(valueColor)
                .lineLimit(1).fixedSize()
            Text(label).font(.system(size: mvFont10)).foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(.white.opacity(0.05), in: Capsule())
        if let action {
            Button(action: action) { chip }.buttonStyle(.plain).help("Filter to \(label)")
        } else if let help {

            chip.help(help)
        } else {
            chip
        }
    }

    private func earningsWarningRow(_ ep: EarningsProximity) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "calendar.badge.exclamationmark").font(.system(size: mvFont11))
                .foregroundStyle(ep.severity == .imminent ? DS.Palette.dangerSoft : DS.Palette.warningSoft)
            Text(ep.note).font(.caption2).accessibilityLabel("Earnings risk: \(ep.note)")
                .foregroundStyle(ep.severity == .imminent ? DS.Palette.dangerSoft : DS.Palette.warningSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var displayedIdeas: [StockSageIdea] {
        StockSageIdeaProjection.displayed(store.ideas, sort: ideaSort, filter: ideaFilter,
                                          minConviction: ideaMinConv, search: ideaSearch,
                                          regime: store.regime, earnings: store.earnings,
                                          liquidity: store.liquidity, seasonality: store.seasonality,
                                          holds: velocityHolds, calibration: store.convictionCalibration)
    }

    /// Why the filtered ideas list is empty — names the active constraint so the user knows what to relax.
    private var ideasEmptyMessage: String {
        if !ideaSearch.trimmingCharacters(in: .whitespaces).isEmpty { return "No ideas match “\(ideaSearch)”." }
        if ideaMinConv > 0 { return "No ideas at ≥ \(Int(ideaMinConv * 100))% signal strength — lower the signal-strength filter." }
        if ideaFilter != .all { return "No \(ideaFilter.rawValue.lowercased()) ideas in this scan." }
        return "No ideas in this scan."
    }

    private func rewardRisk(_ idea: StockSageIdea) -> Double {
        StockSageIdeaProjection.rewardRisk(idea)
    }

    private var ideasHeader: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "sparkles.rectangle.stack.fill")
                    .font(.system(size: mvFont18)).foregroundStyle(DS.Palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Trade ideas").font(.system(size: mvFont15, weight: .semibold)).foregroundStyle(.white)
                    Text("Rules-based what / when / how-much across the \(StockSageUniverse.worldwide.count)-name analyzed universe (\(Self.worldwideEquityCount) equities), on 1-year history.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

                    if let cal = store.convictionCalibration {
                        if cal.method == .identity {
                            Label("EV win-rates are assumed (identity floor) — conviction, capped at the conservative ~\(StockSageExpectedValue.assumedWinBandLabel) prior when the sample is too thin to validate out-of-sample, used as win% until a fit beats it out-of-sample", systemImage: "exclamationmark.triangle.fill")
                                .font(.system(size: mvFont10, weight: .semibold)).foregroundStyle(DS.Palette.warningSoft)
                                .help(cal.chipHelp)
                        } else {
                            Label("EV win-rates \(cal.method == .platt ? "fitted" : "measured") from \(cal.sampleSize) realized trades (your journal, else the backtest)", systemImage: "checkmark.seal.fill")
                                .font(.system(size: mvFont10, weight: .semibold)).foregroundStyle(DS.Palette.successSoft)
                                .help(cal.chipHelp)
                        }
                    } else {
                        Label("EV win-rates are an assumed estimate — run the Strategy backtest to calibrate", systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: mvFont10, weight: .semibold)).foregroundStyle(DS.Palette.warningSoft)
                            .help("Until a backtest runs, EV uses a cautious hand-set win-prob band (\(StockSageExpectedValue.assumedWinBandLabel)), not measured rates.")
                    }
                }
                Spacer()

                if !displayedIdeas.isEmpty && !store.isSampleData {
                    Button {

                        let heldShares = StockSagePortfolio.holdingBySymbol(in: portfolio.positions)
                            .mapValues(\.shares)
                        let closedTrades = StockSageJournal.historyBySymbol(in: journal.trades)
                            .mapValues(\.count)
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(
                            StockSageIdeasCSV.csv(displayedIdeas, heldShares: heldShares, closedTrades: closedTrades),
                            forType: .string)
                        ideasCopied = true
                        Task { try? await Task.sleep(for: .seconds(2)); ideasCopied = false }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: ideasCopied ? "checkmark" : "doc.on.clipboard")
                                .font(.system(size: mvFont10, weight: .semibold)).contentTransition(.symbolEffect(.replace))
                            Text(ideasCopied ? "Copied" : "Copy CSV")
                                .font(.system(size: mvFont11, weight: .semibold)).contentTransition(.opacity)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(.white.opacity(0.08), in: Capsule())
                    }
                    .buttonStyle(LuxPressStyle())
                    .help("Copy the ranked ideas as CSV (rank, action, conviction, stop/target, weight, rationale)")
                    .accessibilityLabel("Copy ideas board as CSV")
                }
                if store.isLoadingIdeas {
                    Button { store.cancelIdeasRefresh() } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "xmark")
                                .font(.system(size: mvFont10, weight: .semibold))
                            Text("Cancel")
                                .font(.system(size: mvFont11, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(.white.opacity(0.08), in: Capsule())
                    }
                    .buttonStyle(LuxPressStyle())
                    .help("Stop the in-progress ideas scan")
                    .accessibilityLabel("Cancel ideas analysis")
                }
                Button { Task { await store.refreshIdeas() } } label: {
                    HStack(spacing: 6) {
                        Group {
                            if store.isLoadingIdeas { ProgressView().controlSize(.small).tint(.white) }
                            else { Image(systemName: "wand.and.stars").font(.system(size: mvFont11, weight: .semibold)) }
                        }
                        Group {
                            if store.isLoadingIdeas, let p = store.ideasProgress, p.total > 0 {
                                Text("Loading \(p.current)/\(p.total)…")
                            } else {
                                Text(store.isLoadingIdeas ? "Analyzing…" : "Find ideas")
                            }
                        }
                        .font(.system(size: mvFont11_5, weight: .semibold)).contentTransition(.opacity)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .background(DS.Palette.accent, in: Capsule())
                    .shadow(color: DS.Palette.accent.opacity(0.25), radius: 4, y: 1)
                }
                .buttonStyle(LuxPressStyle()).disabled(store.isLoadingIdeas)
                .help("First scan of the day covers all \(StockSageUniverse.worldwide.count) names and takes several minutes — results stream in as they complete.")

                .accessibilityLabel(store.isLoadingIdeas ? "Scanning ideas" : "Find ideas")
                .accessibilityValue(store.isLoadingIdeas
                                     ? (store.ideasProgress.map { "\($0.current) of \($0.total)" } ?? "")
                                     : "")
            }

            if store.isLoadingIdeas, let p = store.ideasProgress, p.total >= StockSageUniverse.worldwide.count {
                Text("Scanning the \(StockSageUniverse.worldwide.count)-name universe — first scan of the day takes several minutes; results stream in as they complete.")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if let when = store.ideasUpdated {

                Text(store.isLoadingIdeas
                     ? "Last full analysis \(when.formatted(.relative(presentation: .named))) — re-scan in progress, results streaming in · ranked by \(ideaSort.label.lowercased())"
                     : (store.ideasIsStale
                        ? "⚠︎ Analyzed \(when.formatted(.relative(presentation: .named))) — over 4h old; re-scan for current ideas · ranked by \(ideaSort.label.lowercased())"
                        : "Analyzed \(Self.timeFormatter.string(from: when)) · ranked by \(ideaSort.label.lowercased())"))
                    .font(.caption2).foregroundStyle(store.isLoadingIdeas ? .secondary : (store.ideasIsStale ? DS.Palette.warningSoft : .secondary))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if ideaSort == .ev && StockSageAdvisor.turnOfMonthEnabled && !store.seasonality.isEmpty {
                Text("Ranking includes a small seasonal month tilt (each name’s calendar-month history, capped ±0.03 rank units) — a weak, backward-looking tendency, not a forecast.")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if store.scanThrottled {

                Text("Scan stopped early — feed throttling; results for the names already scanned are shown. Use “Retry failed” below or re-run Find ideas.")
                    .font(.caption2).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Scan stopped early — feed throttling. Results for the names already scanned are shown. Use Retry failed below or re-run Find ideas.")
            }
            if !store.ideasMissing.isEmpty {
                let miss = store.ideasMissing
                HStack(alignment: .top, spacing: 6) {

                    Text("⚠︎ \(store.ideas.count) priced · \(miss.count) not analyzed this scan (\(miss.prefix(3).joined(separator: ", "))\(miss.count > 3 ? "…" : "")) — ranking covers only what loaded.")
                        .font(.caption2).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button { Task { await store.retryFailedIdeas() } } label: {
                        Text("Retry failed").font(.caption2.weight(.semibold)).foregroundStyle(DS.Palette.accent)
                    }
                    .buttonStyle(.plain).disabled(store.isLoadingIdeas)
                    .accessibilityLabel("Retry analyzing the \(miss.count) symbols not analyzed this scan")
                }
            }
            if let err = store.ideasError {
                Text(err).font(.caption2).foregroundStyle(DS.Palette.warningSoft)
            }
            Text(StockSageAdvisor.caveat)
                .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(DS.Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).fill(DS.Bezel.cardFill)
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
            }
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(DS.Palette.surfaceStroke, lineWidth: 1))

        .onChange(of: store.scanThrottled) { old, new in
            guard !old, new else { return }
            AccessibilityNotification.Announcement(
                "Scan stopped early due to feed throttling. Results for the names already scanned are shown."
            ).post()
        }

        .onChange(of: store.isLoadingIdeas) { old, new in
            guard old, !new else { return }
            AccessibilityNotification.Announcement("Ideas scan finished.").post()
        }
    }

    private func ideaCard(_ idea: StockSageIdea,
                           holdingsBySymbol: [String: AggregatedHolding],
                           historyBySymbol: [String: (count: Int, totalR: Double, rDefinedCount: Int)]) -> some View {
        let a = idea.advice
        let snapshot = StockSageDecisionSnapshotBuilder.build(
            idea: idea,
            holds: velocityHolds,
            calibration: store.convictionCalibration,
            earnings: store.earnings,
            liquidity: store.liquidity,
            account: parsedAccount ?? 10_000,
            riskFraction: parsedRiskFraction ?? 0.01,
            regime: store.regime,
            fxRatesToUSD: sizingFXRates(for: [idea.symbol]))
        let cardVM = snapshot.cardViewModel
        let earningsBadge = cardVM.earningsWarningBadge
        let hasFloorWarning = cardVM.hasFloorWarning

        let earnFlag = StockSageExpectedValue.earningsRankFlag(for: idea, earnings: store.earnings)

        let extreme = idea.recentExtreme ?? .neither
        let extremeSpan = idea.recentExtremeSpan ?? idea.spark.count

        let held = holdingsBySymbol[idea.symbol.uppercased()]
        let jh = historyBySymbol[idea.symbol.uppercased()]

        let ev = StockSageExpectedValue.ev(for: idea, calibration: store.convictionCalibration)
        let vel = ideaSort == .velocity
            ? StockSageExpectedValue.velocity(for: idea, holds: velocityHolds, calibration: store.convictionCalibration)
            : nil
        let atRisk: PositionSize? = {
            guard let stop = a.stopPrice, let acct = StockSageInput.positiveAmount(sizerAccount),
                  let rp = StockSageInput.percent(sizerRiskPct) else { return nil }
            return sizedPosition(account: acct, riskFraction: rp / 100, symbol: idea.symbol, entry: idea.price, stop: stop)
        }()
        let hovered = hoveredIdeaID == idea.id

        let boardIsStale = Self.cardIsStale(generatedAt: idea.generatedAt, now: Date(), priceAsOf: idea.priceAsOf)

        let priceIsStale = Self.staleAsOfPrice(idea.priceAsOf, now: Date()) != nil

        let visibleChips = IdeaChipPlan.visibleChips(
            stale: boardIsStale, earnings: earningsBadge != nil, floor: hasFloorWarning,
            heldOrTraded: held != nil || jh != nil, delta: store.scanDeltas[idea.symbol] != nil,
            extreme: extreme != .neither, confluence: a.timeframeAligned)
        return VStack(alignment: .leading, spacing: IdeaSpace.stack) {
            HStack(spacing: IdeaSpace.chipGap) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(idea.symbol).font(.system(size: mvFont15, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    Text(idea.market).font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()

                Text(a.action.rawValue)
                    .font(.system(size: mvFont11, weight: .bold)).foregroundStyle(actionTextColor(a.action))
                    .lineLimit(1).fixedSize()
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(actionColor(a.action), in: Capsule())
                    .frame(minWidth: 74, alignment: .center)

                if visibleChips.contains(.stale) {
                    Image(systemName: "clock.badge.exclamationmark")
                        .font(.system(size: mvFont10)).foregroundStyle(DS.Palette.warningSoft)
                        .help(priceIsStale ? "This idea's price is not from today — tap Refresh for a current read" : "This idea's analysis is over 4h old — tap Refresh for a current read")
                        .accessibilityLabel(priceIsStale ? "This idea's price is stale — not from today" : "This idea's analysis is stale — over 4 hours old")
                }

                if visibleChips.contains(.earnings) {
                    Text(earningsBadge ?? earnFlag.badge)
                        .font(.system(size: fontChipLabel, weight: .semibold))
                        .foregroundStyle(earnFlag.isDemoted ? DS.Palette.warningSoft : .secondary)
                        .modifier(IdeaChipChrome(tint: earnFlag.isDemoted ? DS.Palette.warningSoft : DS.Palette.surfaceStroke))
                        .help(store.earnings[idea.symbol.uppercased()]?.note ?? "Upcoming earnings — binary event risk; a protective stop may gap through it.")
                }
                if visibleChips.contains(.floor) {
                    Text("costs > edge")
                        .font(.system(size: fontChipLabel, weight: .semibold))
                        .foregroundStyle(DS.Palette.warningSoft)
                        .modifier(IdeaChipChrome(tint: DS.Palette.warningSoft))
                        .help(String(format: "Net EV/day after est. costs is under %.3fR/day — de-ranked on the velocity board. See the detail sheet for the full net-cost breakdown.", StockSageExpectedValue.minNetEVPerDayFloor))
                        .accessibilityLabel("Below net-cost floor — costs exceed edge; de-ranked on velocity board")
                }

                if visibleChips.contains(.extreme) {
                    Text(extreme == .atHigh ? "At \(extremeSpan)-day high" : "At \(extremeSpan)-day low")
                        .font(.system(size: fontChipLabel, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .modifier(IdeaChipChrome(tint: DS.Palette.surfaceStroke))
                        .help("Latest close is the highest/lowest of the last \(extremeSpan) daily closes — context, not a buy/sell signal.")
                        .accessibilityLabel(extreme == .atHigh ? "At the high of the last \(extremeSpan) days" : "At the low of the last \(extremeSpan) days")
                }

                if visibleChips.contains(.heldOrTraded), let held, let jh {
                    let rNote = jh.rDefinedCount != jh.count ? " (R defined on \(jh.rDefinedCount))" : ""
                    Text("Held · \(numString(held.shares)) sh · \(jh.count)x")
                        .font(.system(size: fontChipLabel, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .modifier(IdeaChipChrome(tint: DS.Palette.surfaceStroke))
                        .help(String(format: "You hold %@ shares @ %@ (avg cost). Your journal: %d closed trades on %@, realized %+.1fR total%@. Context only — not part of ranking.", numString(held.shares), adaptivePrice(held.costBasis), jh.count, idea.symbol, jh.totalR, rNote))
                        .accessibilityLabel(String(format: "You hold %@ shares of %@ at an average cost of %@. Your journal: %d closed trades, realized %+.1fR total%@. Context only, not part of ranking.", numString(held.shares), idea.symbol, adaptivePrice(held.costBasis), jh.count, jh.totalR, rNote))
                } else if visibleChips.contains(.heldOrTraded), let held {
                    Text("Held · \(numString(held.shares)) sh")
                        .font(.system(size: fontChipLabel, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .modifier(IdeaChipChrome(tint: DS.Palette.surfaceStroke))
                        .help("You hold \(numString(held.shares)) shares @ \(adaptivePrice(held.costBasis)) (avg cost). Context only — not part of ranking.")
                        .accessibilityLabel("You hold \(numString(held.shares)) shares of \(idea.symbol) at an average cost of \(adaptivePrice(held.costBasis)). Context only, not part of ranking.")
                } else if visibleChips.contains(.heldOrTraded), let jh {
                    let rNote = jh.rDefinedCount != jh.count ? " (R defined on \(jh.rDefinedCount))" : ""
                    Text("Traded \(jh.count)x")
                        .font(.system(size: fontChipLabel, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .modifier(IdeaChipChrome(tint: DS.Palette.surfaceStroke))
                        .help(String(format: "Your journal: %d closed trades on %@, realized %+.1fR total%@. Context only — not part of ranking.", jh.count, idea.symbol, jh.totalR, rNote))
                        .accessibilityLabel(String(format: "Your journal: %d closed trades on %@, realized %+.1fR total%@. Context only, not part of ranking.", jh.count, idea.symbol, jh.totalR, rNote))
                }

                if visibleChips.contains(.delta), let delta = store.scanDeltas[idea.symbol] {
                    let label: String = {
                        switch delta {
                        case .new: return "New"
                        case .actionChanged(let previous): return "was \(previous)"
                        }
                    }()
                    Text(label)
                        .font(.system(size: fontChipLabel, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .modifier(IdeaChipChrome(tint: DS.Palette.surfaceStroke))
                        .help(delta == .new
                              ? "New on the board since the last full scan — wasn't in the ranked ideas before."
                              : "The action changed since the last full scan.")
                        .accessibilityLabel(delta == .new
                              ? "New on the board since the last full scan"
                              : label)
                }

                if let ev, let evText = cardVM.evText {
                    Text(evText)
                        .font(.system(size: fontChipLabel, weight: .semibold).monospacedDigit())
                        .foregroundStyle(ev.isPositive ? DS.Palette.successSoft : DS.Palette.warningSoft)
                        .modifier(IdeaChipChrome(tint: ev.isPositive ? DS.Palette.successSoft : DS.Palette.warningSoft))
                        .frame(minWidth: 72, alignment: .trailing)

                        .help("Gross EV — before est. round-trip costs. The detail sheet's Evidence section shows gross + net velocity, and the net-cost breakdown. Conviction→win-prob estimate × reward:risk. An estimate, not a forecast.")
                }
                if visibleChips.contains(.confluence) {

                    let bearish = a.action == .sell || a.action == .reduce
                    Text("3-TF confluence")
                        .font(.system(size: fontChipLabel, weight: .semibold))
                        .foregroundStyle(bearish ? DS.Palette.dangerSoft : DS.Palette.successSoft)
                        .modifier(IdeaChipChrome(tint: bearish ? DS.Palette.dangerSoft : DS.Palette.successSoft))
                        .help(a.confluenceNote ?? "1-month, daily, and 1-year trends all agree — a breadth read, not a probability of profit.")
                        .accessibilityLabel(a.confluenceNote ?? "Three-timeframe confluence")
                }

                if a.targetPrice != nil || a.stopPrice != nil {
                Menu {

                    if let t = a.targetPrice {
                        let dir: PriceAlert.Direction = t > idea.price ? .above : .below
                        Button { store.addPriceAlert(symbol: idea.symbol, target: t, direction: dir) } label: {
                            Label("Alert \(dir.symbol) \(adaptivePrice(t)) (target)", systemImage: "target")
                        }
                    }
                    if let s = a.stopPrice {
                        let dir: PriceAlert.Direction = s > idea.price ? .above : .below
                        Button { store.addPriceAlert(symbol: idea.symbol, target: s, direction: dir) } label: {
                            Label("Alert \(dir.symbol) \(adaptivePrice(s)) (stop)", systemImage: "shield.lefthalf.filled")
                        }
                    }

                } label: {
                    Image(systemName: "bell.badge")
                        .font(.system(size: mvFont12, weight: .semibold)).foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton).fixedSize()
                .help("Set a price alert for \(idea.symbol)")
                .accessibilityLabel("Set a price alert for \(idea.symbol)")
                }
                Button { Task { await store.runBacktest(symbol: idea.symbol) } } label: {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: mvFont12, weight: .semibold)).foregroundStyle(.secondary)
                }
                .buttonStyle(LuxPressStyle()).disabled(store.isBacktesting)
                .help("Backtest \(idea.symbol) over 5 years")
                .accessibilityLabel("Backtest \(idea.symbol)")
            }
            signalBlocks(a.conviction, color: actionColor(a.action))

                .help(store.convictionCalibration.map { cal in
                    cal.method == .identity
                    ? "Signal strength — a rules-based score; win-rate currently ASSUMED — conviction, capped at the conservative ~\(StockSageExpectedValue.assumedWinBandLabel) prior when the sample is too thin to validate out-of-sample, is used as the win probability (identity floor), not measured from outcomes."
                    : "Signal strength — a rules-based score; win-rate \(cal.method == .platt ? "fitted" : "measured") from \(cal.sampleSize) realized trades."
                } ?? "Signal strength — a rules-based score, not a probability. Estimated win-rate range ~\(StockSageExpectedValue.assumedWinBandLabel), not a forecast.")
            if idea.spark.count >= 2 {
                Sparkline(values: idea.spark)
                    .stroke(sparkColor(idea.spark),
                            style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                    .frame(height: 22)
                    .opacity(0.9)
                    .accessibilityHidden(true)
            }
            HStack(spacing: IdeaSpace.chipGap) {

                if ideaSort == .velocity, let vel {
                    ideaMetric("Vel.", String(format: "%+.3fR/d", vel), color: DS.Palette.successSoft)

                        .help("Gross EV/day. The board ORDERS by per-day log-growth at ½-Kelly, cost-haircut, which can differ — two cards with similar gross Vel. may rank apart.")
                }

                if let src = Self.sourceTagLabel(isSampleData: store.isSampleData, loadedFromCache: store.loadedFromCache, priceAsOf: idea.priceAsOf, now: Date()) {
                    ideaMetric("Price", adaptivePrice(idea.price), sub: src, subColor: .secondary)
                } else {
                    ideaMetric("Price", adaptivePrice(idea.price))
                }
                if let stop = a.stopPrice, idea.price > 0 {

                    let stopPct = abs(idea.price - stop) / idea.price * 100

                    ideaMetric("Stop", adaptivePrice(stop), color: DS.Palette.dangerSoft,
                               sub: String(format: "%+.1f%% away", (stop - idea.price) / idea.price * 100), subColor: DS.Palette.dangerSoft)
                } else if let stop = a.stopPrice {
                    ideaMetric("Stop", adaptivePrice(stop), color: DS.Palette.dangerSoft)
                }

                if let stop = a.stopPrice, let ps = atRisk, let acct = StockSageInput.positiveAmount(sizerAccount) {
                    ideaMetric("At risk", "\(approxAmount(ps.dollarsAtRisk, symbol: idea.symbol)) · \(ps.shares) sh", color: DS.Palette.warningSoft)
                        .help("Sizes the LOSS: a stop-out at \(adaptivePrice(stop)) costs ~\(approxAmount(ps.dollarsAtRisk, symbol: idea.symbol).dropFirst()) (\(String(format: "%.2f", (usdAmount(ps.dollarsAtRisk, symbol: idea.symbol) ?? ps.dollarsAtRisk) / acct * 100))% of the account). Not a profit promise.")
                }
                if let target = a.targetPrice {
                    ideaMetric("Target", adaptivePrice(target), color: DS.Palette.successSoft)
                }
                if a.suggestedWeight > 0 {

                    ideaMetric("Base size", String(format: "%.1f%%", a.suggestedWeight * 100), color: DS.Palette.accent)
                        .help(Self.sizeMetricHelp)

                    if let vr = idea.volRegime, vr.sizingMultiplier < 0.85 {
                        ideaMetric("Vol-adj", String(format: "%.1f%%", a.suggestedWeight * vr.sizingMultiplier * 100), color: DS.Palette.warningSoft)
                    }
                }
                let rr = rewardRisk(idea)
                if rr > 0 {
                    ideaMetric("R:R", String(format: "%.1f", rr))
                }

                if let mq = idea.momentumQuality {
                    let mqHot   = mq >= 2.0 / 3.0
                    let mqMixed = mq >= 1.0 / 3.0
                    let mqColor = mqHot ? DS.Palette.successSoft : mqMixed ? DS.Palette.warningSoft : DS.Palette.dangerSoft
                    let mqLabel = mqHot ? "hot" : mqMixed ? "mixed" : "cold"
                    HStack(spacing: 3) {
                        Circle().fill(mqColor).frame(width: 5, height: 5)
                        Text(mqLabel).font(.system(size: mvFont8)).foregroundStyle(mqColor)
                    }
                    .help("Momentum read: ER trend + MACD histogram + 21-day return — short histories may use fewer than 3 signals. A 1-day blip is not a 3-12d win. Descriptive, not predictive.")
                }
                Spacer(minLength: 0)
            }

            Text(a.rationale.prefix(2).joined(separator: " · ") + " · " + a.regime.rawValue)
                .font(.caption).foregroundStyle(.secondary)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                .help(a.rationale.joined(separator: "\n") + "\n\nRegime: " + a.regime.rawValue)
        }
        .padding(IdeaSpace.cardPad)
        .frame(maxWidth: .infinity, alignment: .leading)
        .opacity(boardIsStale ? 0.85 : 1.0)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .fill(hovered ? Color.white.opacity(0.055) : DS.Bezel.cardFill)
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
            }
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(hovered ? DS.Palette.accent.opacity(0.35) : DS.Palette.surfaceStroke, lineWidth: 1))

        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(actionColor(a.action).opacity(0.25 + 0.75 * a.conviction))
                .frame(width: 3).padding(.vertical, 8)
                .accessibilityHidden(true)
        }
        .scaleEffect(hovered ? 1.008 : 1.0)
        .shadow(color: DS.Palette.accent.opacity(hovered ? 0.10 : 0), radius: 10, y: 3)
        .animation(DS.Motion.smooth, value: hovered)

        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel({ () -> String in
            var label = "\(idea.symbol), \(a.action.rawValue), signal strength: \(Self.signalBlockCount(a.conviction)) of 5 signal blocks, rules-based, not a probability"
            switch earnFlag {
            case .demoted(let d):     label += ", earnings imminent in about \(d) days — demoted in the rank"
            case .approaching(let d): label += ", earnings approaching in about \(d) days"
            case .clear, .unknown:    break
            }

            if boardIsStale { label += priceIsStale ? ", this idea's price is not from today" : ", this idea's analysis is over 4 hours old" }

            if hasFloorWarning { label += ", below net-cost floor, de-ranked" }
            if visibleChips.contains(.extreme) {
                label += extreme == .atHigh ? ", at \(extremeSpan)-day high" : ", at \(extremeSpan)-day low"
            }
            if visibleChips.contains(.heldOrTraded), let held, let jh {
                let rNote = jh.rDefinedCount != jh.count ? " (R defined on \(jh.rDefinedCount))" : ""
                label += ", " + String(format: "you hold %@ shares of %@ at an average cost of %@. Your journal: %d closed trades, realized %+.1fR total%@. Context only, not part of ranking.", numString(held.shares), idea.symbol, adaptivePrice(held.costBasis), jh.count, jh.totalR, rNote)
            } else if visibleChips.contains(.heldOrTraded), let held {
                label += ", you hold \(numString(held.shares)) shares of \(idea.symbol) at an average cost of \(adaptivePrice(held.costBasis)). Context only, not part of ranking."
            } else if visibleChips.contains(.heldOrTraded), let jh {
                let rNote = jh.rDefinedCount != jh.count ? " (R defined on \(jh.rDefinedCount))" : ""
                label += ", " + String(format: "your journal: %d closed trades on %@, realized %+.1fR total%@. Context only, not part of ranking.", jh.count, idea.symbol, jh.totalR, rNote)
            }
            if visibleChips.contains(.delta), let delta = store.scanDeltas[idea.symbol] {
                switch delta {
                case .new: label += ", new this scan"
                case .actionChanged(let previous): label += ", was \(previous)"
                }
            }
            if let evText = cardVM.evText, ev != nil {
                label += ", " + evText.replacingOccurrences(of: " (gross)", with: " gross")
            }
            if visibleChips.contains(.confluence) {
                label += ", " + (a.confluenceNote ?? "three-timeframe confluence")
            }
            if ideaSort == .velocity, let vel {
                label += String(format: ", velocity %+.3fR per day", vel)
            }
            label += ", price \(adaptivePrice(idea.price))"

            if let src = Self.sourceTagLabel(isSampleData: store.isSampleData, loadedFromCache: store.loadedFromCache, priceAsOf: idea.priceAsOf, now: Date()) {
                label += " (\(src))"
            }
            if let stop = a.stopPrice, idea.price > 0 {
                let stopPct = abs(idea.price - stop) / idea.price * 100
                label += ", stop \(adaptivePrice(stop)) (\(String(format: "%.1f%%", stopPct)))"
            } else if let stop = a.stopPrice {
                label += ", stop \(adaptivePrice(stop))"
            }
            if let ps = atRisk {
                label += ", at risk \(approxAmount(ps.dollarsAtRisk, symbol: idea.symbol)), \(ps.shares) shares"
            }
            if let target = a.targetPrice {
                label += ", target \(adaptivePrice(target))"
            }
            if a.suggestedWeight > 0 {
                label += String(format: ", base size %.1f%%", a.suggestedWeight * 100)
                if let vr = idea.volRegime, vr.sizingMultiplier < 0.85 {
                    label += String(format: ", vol-adjusted size %.1f%%", a.suggestedWeight * vr.sizingMultiplier * 100)
                }
            }
            let rr = rewardRisk(idea)
            if rr > 0 { label += String(format: ", reward to risk %.1f", rr) }
            if let mq = idea.momentumQuality {
                let mqLabel = mq >= 2.0 / 3.0 ? "hot" : mq >= 1.0 / 3.0 ? "mixed" : "cold"
                label += ", momentum \(mqLabel)"
            }

            if let first = a.rationale.first { label += ". Why: \(first)" }
            for warn in a.rationale.dropFirst() where warn.hasPrefix("⚠") { label += ". \(warn)" }
            return label
        }())
        .accessibilityHint("Opens full advice and backtest")
        .accessibilityAction { selectedIdea = idea }
        .accessibilityAction(named: "Backtest") { Task { await store.runBacktest(symbol: idea.symbol) } }
        .accessibilityAction(named: "Set price alert") {

            if let t = a.targetPrice { store.addPriceAlert(symbol: idea.symbol, target: t, direction: t > idea.price ? .above : .below) }
            else if let s = a.stopPrice { store.addPriceAlert(symbol: idea.symbol, target: s, direction: s > idea.price ? .above : .below) }
        }
        .contentShape(Rectangle())
        .onTapGesture { selectedIdea = idea }
        .onHover { over in
            withAnimation(DS.Motion.smooth) {
                if over { hoveredIdeaID = idea.id }
                else if hoveredIdeaID == idea.id { hoveredIdeaID = nil }
            }
        }
        .contextMenu {
            Button { copyIdeaPlan(idea) } label: { Label("Copy trade plan", systemImage: "doc.on.clipboard") }
            Button { selectedIdea = idea } label: { Label("Open details", systemImage: "info.circle") }
            if a.targetPrice != nil || a.stopPrice != nil { Divider() }

            if let t = a.targetPrice {
                let dir: PriceAlert.Direction = t > idea.price ? .above : .below
                Button { store.addPriceAlert(symbol: idea.symbol, target: t, direction: dir) } label: {
                    Label("Alert \(dir.symbol) target", systemImage: "target")
                }
            }
            if let s = a.stopPrice {
                let dir: PriceAlert.Direction = s > idea.price ? .above : .below
                Button { store.addPriceAlert(symbol: idea.symbol, target: s, direction: dir) } label: {
                    Label("Alert \(dir.symbol) stop", systemImage: "shield.lefthalf.filled")
                }
            }
        }
        .help("Tap for full advice + backtest · right-click to copy the plan or set an alert")
    }

    /// Copy the full honest trade plan for an idea to the clipboard.
    /// Honesty-floor fix: replaces the former hand-rolled one-liner that omitted
    /// the caveat, the net R:R, the pre-trade gate verdict, risk flags, and the "not a
    /// win probability" disclaimer. Now routes through the same fullPlanText(for:) helper
    /// the sheet's Copy-plan button uses — the card export can never disagree with the sheet.
    private func copyIdeaPlan(_ idea: StockSageIdea) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(fullPlanText(for: idea), forType: .string)
    }

    private var alertsPanel: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "bell.badge.fill").font(.system(size: mvFont16)).foregroundStyle(DS.Palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Signal alerts").font(DS.Typography.titleM).foregroundStyle(.white)
                    Text("Flags when an idea turns bullish/bearish or its price crosses the advised stop or target — between refreshes.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Toggle("", isOn: $store.alertsEnabled).labelsHidden().toggleStyle(.switch).tint(DS.Palette.accent)
            }
            if !store.alertsEnabled {
                Text("Off — turn on, then refresh ideas to start detecting events. Events fire on a crossing, so they don't repeat every refresh.")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else if store.alerts.isEmpty {
                Text("On — no events yet. They'll appear here when an idea flips or a stop/target is crossed on a future refresh.")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                ForEach(Array(store.alerts.prefix(12).enumerated()), id: \.offset) { _, alert in
                    HStack(spacing: DS.Space.sm) {
                        Image(systemName: alertIcon(alert.kind))
                            .font(.system(size: mvFont11)).foregroundStyle(alert.isWarning ? DS.Palette.dangerSoft : DS.Palette.successSoft)
                            .frame(width: 14)
                        Text(alert.symbol).font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 64, alignment: .leading).lineLimit(1)
                        Text(alert.kind.rawValue).font(.caption2)
                            .foregroundStyle(alert.isWarning ? DS.Palette.dangerSoft : DS.Palette.successSoft)
                            .frame(width: 86, alignment: .leading)
                        Text(alert.detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                }
                Button { store.clearAlerts() } label: {
                    Text("Clear").font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.secondary)
                }.buttonStyle(.plain)
            }
        }
        .padding(DS.Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).fill(DS.Bezel.cardFill)
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
            }
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
    }

    private func alertIcon(_ kind: IdeaAlert.Kind) -> String {
        switch kind {
        case .flipBullish: return "arrow.up.right.circle.fill"
        case .flipBearish: return "arrow.down.right.circle.fill"
        case .stopBreach:  return "exclamationmark.triangle.fill"
        case .targetHit:   return "target"
        }
    }

    @ViewBuilder private var bestOpportunityCard: some View {
        if let best = StockSageExpectedValue.bestOpportunity(store.ideas, regime: store.regime, earnings: store.earnings, liquidity: store.liquidity, seasonality: store.seasonality, calibration: store.convictionCalibration) {
            let idea = best.idea, ev = best.ev

            let todayFirstSymbol = StockSageTodayPlan.rankedActions(
                store.ideas, account: StockSageInput.positiveAmount(sizerAccount),
                riskFraction: StockSageInput.percent(sizerRiskPct).map { $0 / 100 },
                holds: velocityHolds, calibration: store.convictionCalibration, marketRegime: store.regime,
                earnings: store.earnings, liquidity: store.liquidity,
                positions: portfolio.positions, journalTrades: journal.trades,
                mode: .equityExecutableFirst, max: 1,
                fxRatesToUSD: sizingFXRates(for: store.ideas.map(\.symbol))).first?.symbol
            let crownDivergenceSuffix = (todayFirstSymbol != nil && todayFirstSymbol != idea.symbol)
                ? " Today's plan leads with \(todayFirstSymbol!) — different lens." : ""

            let staleAsOf = Self.staleAsOfPrice(idea.priceAsOf, now: Date())

            let cardIsStaleOverall = Self.cardIsStale(generatedAt: idea.generatedAt, now: Date(), priceAsOf: idea.priceAsOf)
            let analysisStaleOnly = cardIsStaleOverall && staleAsOf == nil

            let firstScanCaption = Self.firstScanProgressCaption(isLoadingIdeas: store.isLoadingIdeas, ideasUpdated: store.ideasUpdated, progress: store.ideasProgress)

            let cardGate: TradeGateVerdict? = parsedRiskFraction != nil
                ? tradeGateVerdict(for: idea, inputs: tradeGateInputs(for: idea)) : nil

            let cardNetEV = StockSageExpectedValue.netEVR(for: idea, calibration: store.convictionCalibration)

            let orderLabel: String = {
                var s = "Best opportunity: \(idea.symbol), \(idea.advice.action.rawValue), estimated EV \(String(format: "%.2f", ev.evR)) R gross, entry \(adaptivePrice(idea.price))"
                if let stop = idea.advice.stopPrice { s += ", stop \(adaptivePrice(stop))" }
                if let target = idea.advice.targetPrice { s += ", target \(adaptivePrice(target))" }

                if let staleAsOf {
                    s += ". Price as of \(staleAsOf.formatted(.relative(presentation: .named))) — not live; re-price before ordering"
                } else if analysisStaleOnly {
                    s += ". Analysis over 4h old — re-scan for a current read"
                }
                if let firstScanCaption { s += ". \(firstScanCaption)" }
                if let ep = store.earnings[idea.symbol.uppercased()], ep.isWarning {
                    s += ". Earnings risk: \(ep.note)"
                }
                if let stop = idea.advice.stopPrice, let acct = StockSageInput.positiveAmount(sizerAccount),
                   let rp = StockSageInput.percent(sizerRiskPct),
                   let ps = sizedPosition(account: acct, riskFraction: rp / 100, symbol: idea.symbol, entry: idea.price, stop: stop),
                   pctOfAccountUSD(ps, symbol: idea.symbol, account: acct) > 100 {
                    s += ". Size warning: position exceeds account balance."
                }
                if let g = cardGate {
                    s += ". Pre-trade gate: \(g.decision == .blocked ? "do not trade" : g.decision.rawValue)."
                }

                if let net = cardNetEV {
                    s += String(format: ", about %+.2f R net estimated", net)
                }
                if let stop = idea.advice.stopPrice, let acct = StockSageInput.positiveAmount(sizerAccount),
                   let rp = StockSageInput.percent(sizerRiskPct),
                   let ps = sizedPosition(account: acct, riskFraction: rp / 100, symbol: idea.symbol, entry: idea.price, stop: stop) {
                    s += ". Size it now: \(StockSagePositionSizer.summaryLine(ps, riskPct: rp, symbol: idea.symbol, pctOverride: pctOfAccountUSD(ps, symbol: idea.symbol, account: acct)))"
                }
                if !tomTiltDisclosureSuffix.isEmpty {
                    s += ". Ranking includes a small seasonal month tilt."
                }

                if !crownDivergenceSuffix.isEmpty {
                    if !s.hasSuffix(".") { s += "." }
                    s += crownDivergenceSuffix
                }
                return s
            }()
            VStack(alignment: .leading, spacing: 6) {
            Button { selectedIdea = idea } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: DS.Space.sm) {
                        Image(systemName: "bolt.fill").font(.system(size: mvFont13)).foregroundStyle(DS.Palette.accent)
                        Text("Best opportunity now").font(.system(size: mvFont12, weight: .bold)).foregroundStyle(.white)
                        if let g = cardGate {
                            Text(g.decision == .blocked ? "DO NOT TRADE" : g.decision.rawValue.uppercased())
                                .font(.system(size: mvFont9, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(g.decision == .blocked ? DS.Palette.danger
                                            : (g.decision == .caution ? DS.Palette.warningSoft.opacity(0.85) : DS.Palette.successSoft.opacity(0.85)),
                                            in: Capsule())
                                .lineLimit(1).fixedSize()
                        }
                        Spacer()
                        calibrationChip
                        Text(idea.advice.action.rawValue).font(.system(size: mvFont10, weight: .bold))
                            .foregroundStyle(actionTextColor(idea.advice.action))
                            .padding(.horizontal, 7).padding(.vertical, 2).background(actionColor(idea.advice.action), in: Capsule())
                    }

                    if let firstScanCaption {
                        Text(firstScanCaption)
                            .font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            .accessibilityHidden(true)
                    }
                    HStack(spacing: DS.Space.sm) {
                        Text(idea.symbol).font(.system(size: mvFont16, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        ideaMetric("Est. EV", String(format: "%+.2fR (gross)", ev.evR),
                                   color: DS.Palette.successSoft,
                                   sub: cardNetEV.map { String(format: "≈%+.2fR net est.", $0) },
                                   subColor: .secondary)
                            .help(StockSageGlossary.explain(.ev))
                        ideaMetric("R:R (gross)", String(format: "%.1f:1", ev.rewardR))
                            .help("Gross reward:risk from entry/stop/target, before est. costs — the pre-trade gate evaluates the NET ratio; the ranked rows below flag when net R:R falls under 2:1.")
                        ideaMetric("Win est.", String(format: "~%.0f%%", ev.winProbEstimate * 100))
                        if idea.advice.suggestedWeight > 0 {

                            ideaMetric("Base size", String(format: "%.1f%%", idea.advice.suggestedWeight * 100))
                                .help(Self.sizeMetricHelp)
                        }
                        Spacer(minLength: 0)
                    }

                    if let ep = store.earnings[idea.symbol.uppercased()], ep.isWarning {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "calendar.badge.exclamationmark").font(.system(size: mvFont11))
                                .foregroundStyle(ep.severity == .imminent ? DS.Palette.dangerSoft : DS.Palette.warningSoft)
                            Text(ep.note).font(.caption2)
                                .foregroundStyle(ep.severity == .imminent ? DS.Palette.dangerSoft : DS.Palette.warningSoft)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityHidden(true)
                    }

                    HStack(spacing: DS.Space.sm) {
                        ideaMetric("Entry", adaptivePrice(idea.price))
                        if let stop = idea.advice.stopPrice {
                            if idea.price > 0 {

                                let stopDistPct = (stop / idea.price - 1) * 100
                                ideaMetric("Stop", "\(adaptivePrice(stop)) (\(String(format: "%+.1f%%", stopDistPct)) to stop)", color: DS.Palette.dangerSoft)
                            } else {
                                ideaMetric("Stop", adaptivePrice(stop), color: DS.Palette.dangerSoft)
                            }
                        }
                        if let target = idea.advice.targetPrice {
                            ideaMetric("Target", adaptivePrice(target), color: DS.Palette.successSoft)
                        }
                        Spacer(minLength: 0)
                    }

                    if let staleAsOf {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "clock.badge.exclamationmark").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.warningSoft)
                            Text("⚠︎ Price as of \(staleAsOf.formatted(.relative(presentation: .named))) — not live; re-price before ordering.")
                                .font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityHidden(true)
                    } else if analysisStaleOnly {

                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "clock.badge.exclamationmark").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.warningSoft)
                            Text("⚠︎ Analysis over 4h old — re-scan for a current read.")
                                .font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityHidden(true)
                    }
                    if let stop = idea.advice.stopPrice, let acct = StockSageInput.positiveAmount(sizerAccount),
                       let rp = StockSageInput.percent(sizerRiskPct),
                       let ps = sizedPosition(account: acct, riskFraction: rp / 100, symbol: idea.symbol, entry: idea.price, stop: stop) {

                        Text("Size it now: \(StockSagePositionSizer.summaryLine(ps, riskPct: rp, symbol: idea.symbol, pctOverride: pctOfAccountUSD(ps, symbol: idea.symbol, account: acct)))"
                             + (cardGate?.decision == .blocked ? " — gate: do NOT trade at this risk %" : ""))
                            .font(.system(size: mvFont9, weight: .medium))
                            .foregroundStyle(cardGate?.decision == .blocked ? DS.Palette.dangerSoft
                                             : (pctOfAccountUSD(ps, symbol: idea.symbol, account: acct) > 100 || ps.shares == 0 ? DS.Palette.warningSoft : DS.Palette.successSoft))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Text(MoneyVelocityCopy.bestOpportunity + tomTiltDisclosureSuffix + crownDivergenceSuffix)
                        .font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(DS.Space.sm).frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.Palette.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).stroke(DS.Palette.accent.opacity(0.35), lineWidth: 1))
            }
            .buttonStyle(LuxPressStyle())
            .accessibilityLabel(orderLabel)
            HStack(spacing: 6) {
                Spacer()
                Button {
                    let plan = StockSageTodayPlan.build(
                        idea: idea, ev: ev,
                        account: StockSageInput.positiveAmount(sizerAccount),
                        riskFraction: StockSageInput.percent(sizerRiskPct).map { $0 / 100 },
                        daysToEarnings: store.earnings[idea.symbol.uppercased()]?.daysUntil,
                        isSample: store.isSampleData,

                        positions: portfolio.positions,

                        priceAsOf: idea.priceAsOf,
                        fxRatesToUSD: sizingFXRates(for: [idea.symbol]),

                        analysisStale: analysisStaleOnly)
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(plan, forType: .string)
                } label: {
                    Label("Copy today's plan", systemImage: "checklist").font(.system(size: mvFont9, weight: .medium))
                }
                .buttonStyle(.plain).foregroundStyle(DS.Palette.accent)
                .help("Copy a checklist — best bet, the pre-trade gate verdict, and the size — to the clipboard. Estimates, not advice.")
            }
            }
        }
    }

    @ViewBuilder private var capitalAllocationCard: some View {
        if let acct = StockSageInput.positiveAmount(sizerAccount) {
            let plan = StockSageCapitalAllocator.allocate(ideas: store.ideas, account: acct, calibration: store.convictionCalibration, regime: store.regime,
                                                          fxRatesToUSD: sizingFXRates(for: store.ideas.map(\.symbol)))

            if plan.positions.isEmpty, plan.fundableCandidateCount > 0 {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.warningSoft)
                    Text("Deploy capital — all \(plan.fundableCandidateCount) fundable position\(plan.fundableCandidateCount == 1 ? "" : "s") are below the 1-share minimum at this $\(String(format: "%.0f", acct)) account size. Raise the account size or pick fewer/cheaper names to see an allocation plan.")
                        .font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                }
                .padding(DS.Space.sm).frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.Palette.accent.opacity(0.06), in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).stroke(DS.Palette.accent.opacity(0.30), lineWidth: 1))
                .accessibilityElement(children: .combine)
            }
            if !plan.positions.isEmpty {
                let heatColor: Color = plan.totalHeat > plan.maxHeat * 0.75 ? DS.Palette.warningSoft : DS.Palette.successSoft
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: DS.Space.sm) {
                        Image(systemName: "chart.pie.fill").font(.system(size: mvFont13)).foregroundStyle(DS.Palette.accent)
                        Text("Deploy capital — allocation plan").font(.system(size: mvFont12, weight: .bold)).foregroundStyle(.white)
                        Spacer()
                        calibrationChip
                        ideaMetric("Open heat", String(format: "%.1f%%", plan.totalHeat * 100), color: heatColor)
                        if plan.scaleApplied < 1 {
                            ideaMetric("Cap scale", String(format: "%.0f%%", plan.scaleApplied * 100), color: DS.Palette.warningSoft)
                        }
                    }

                    if Self.regimeWarningNeeded(regime: store.regime, isStale: store.regimeIsStale) {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.warningSoft)
                            Text("⚠︎ Regime not gauged — this plan applies no risk-off/on brake; tap Gauge for a plan sized to the tape.")
                                .font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    ForEach(plan.positions) { p in
                        deployPositionRow(p, planAccount: plan.account)
                    }

                    let eb = plan.positions.count >= 2 ? Self.deployEffectiveBets(positions: plan.positions, ideas: store.ideas) : nil
                    if let eb {
                        Text(Self.effectiveBetsCaption(eb))
                            .font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            .help("Kish/design-effect: n_eff = N ÷ (1 + (N−1)·ρ̄); ρ̄ = mean pairwise correlation of the plan's positions over their shared \(eb.windowBars)-return recent window (spark-derived) — the same series the plan's correlation de-weighting reads. Sparks are downsampled (~2-day points); cross-calendar pairs understate co-movement, so treat n_eff as an OPTIMISTIC upper bound. Correlations are regime-dependent and rise in crashes (US average pairwise ~0.30–0.40 normal → >0.80 in 2008, ~0.75 Feb–Mar 2020) — a calm-window n_eff overstates crisis diversification. RESEARCH_2026-07-03_weekly_concentration.md §3b.")
                    }

                    let ideaBySymbol = Dictionary(store.ideas.map { ($0.symbol, $0) }, uniquingKeysWith: { a, _ in a })
                    let staleDeploySymbols = plan.positions.filter {
                        MarketsView.staleAsOfPrice(ideaBySymbol[$0.symbol]?.priceAsOf, now: Date()) != nil
                    }
                    if !staleDeploySymbols.isEmpty {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "clock.badge.exclamationmark").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.warningSoft)
                            Text("⚠︎ \(staleDeploySymbols.count) position\(staleDeploySymbols.count == 1 ? "" : "s") priced off a prior-day close — not live; re-price before ordering.")
                                .font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    HStack(spacing: 6) {
                        Spacer()
                        Button {
                            var lines = ["Capital allocation — \(String(format: "$%.0f", plan.account)) account, heat \(String(format: "%.1f%%", plan.totalHeat * 100)) (cap \(String(format: "%.0f%%", plan.maxHeat * 100)))."]
                                + plan.positions.map { p in

                                    var line = "\(p.symbol): \(p.shares) sh · \(String(format: "%.2f%%", p.riskFraction * 100)) risk · \(StockSageCurrency.approxAmount(p.dollarsAtRisk, symbol: p.symbol)) at risk · \(StockSageCurrency.approxAmount(p.notional, symbol: p.symbol)) notional · Est. EV \(String(format: "%+.2fR (gross)", p.evR))"

                                    if let staleAsOf = MarketsView.staleAsOfPrice(ideaBySymbol[p.symbol]?.priceAsOf, now: Date()) {
                                        line += " | ⚠ PRICE NOT LIVE — as of \(staleAsOf.formatted(.relative(presentation: .named)))"
                                    }
                                    return line
                                }
                                + (eb.map { [Self.effectiveBetsCaption($0)] } ?? [])
                                + [plan.caveat]
                                + (Self.regimeWarningNeeded(regime: store.regime, isStale: store.regimeIsStale)
                                   ? ["⚠︎ Regime not gauged — this plan applies no risk-off/on brake; tap Gauge for a plan sized to the tape."]
                                   : [])

                            if store.isSampleData {
                                lines.insert("⚠ SAMPLE DATA — illustrative prices, NOT live quotes. Re-price before any order.", at: 0)
                            }
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
                        } label: {
                            Label("Copy allocation plan", systemImage: "doc.on.doc").font(.system(size: mvFont9, weight: .medium))
                        }
                        .buttonStyle(.plain).foregroundStyle(DS.Palette.accent)
                        .help("Copy the half-Kelly, heat-capped allocation across the board to the clipboard. Estimates, not advice.")
                    }
                    Text(plan.caveat)
                        .font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

                    let deployTotal = deployPlanTotalUSD(plan)
                    if deployTotal.usd > plan.account {
                        Text(String(format: "⚠︎ Deploying the FULL plan needs ≈$%.0f of notional on a $%.0f account (%.0f%%) — deploy partially or with margin; each line still risks only its stated %% at its stop.%@",
                                    deployTotal.usd, plan.account,
                                    deployTotal.usd / plan.account * 100,
                                    deployTotal.untracked > 0 ? " (\(deployTotal.untracked) non-USD position\(deployTotal.untracked == 1 ? "" : "s") excluded from this total — no tracked FX rate.)" : ""))
                            .font(.system(size: mvFont9, weight: .medium)).foregroundStyle(DS.Palette.warningSoft)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(DS.Space.sm).frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.Palette.accent.opacity(0.06), in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).stroke(DS.Palette.accent.opacity(0.30), lineWidth: 1))
            }
        }
    }

    private func deployPlanTotalUSD(_ plan: CapitalAllocation) -> (usd: Double, untracked: Int) {
        var usd = 0.0, untracked = 0
        for pos in plan.positions {
            if let v = usdAmount(pos.notional, symbol: pos.symbol) { usd += v } else { untracked += 1 }
        }
        return (usd, untracked)
    }

    @ViewBuilder private func deployPositionRow(_ p: AllocatedPosition, planAccount: Double) -> some View {
        HStack(spacing: 12) {
            Text(p.symbol).font(.system(size: mvFont13, weight: .bold, design: .rounded)).foregroundStyle(.white)
                .frame(width: 64, alignment: .leading)
            ideaMetric("Risk", String(format: "%.2f%%", p.riskFraction * 100))
            ideaMetric("Shares", "\(p.shares)")

            ideaMetric("At risk", StockSageCurrency.approxAmount(p.dollarsAtRisk, symbol: p.symbol), color: DS.Palette.warningSoft)
            ideaMetric("Notional", StockSageCurrency.approxAmount(p.notional, symbol: p.symbol))

            ideaMetric("Est. EV", String(format: "%+.2fR (gross)", p.evR), color: DS.Palette.successSoft)
                .help(StockSageGlossary.explain(.ev))

            let notionalUSD = usdAmount(p.notional, symbol: p.symbol) ?? p.notional
            if notionalUSD > planAccount {
                Text("⚠︎ exceeds account")
                    .font(.system(size: mvFont9, weight: .semibold)).foregroundStyle(DS.Palette.warningSoft)
                    .lineLimit(1).fixedSize()
                    .help("This position's notional is larger than the whole account — placing it needs margin or a partial fill. The risk% column still describes only the loss at the stop, not the capital required.")
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private static let sizeMetricHelp = "Size uses the calibrated win-prob when a journal or backtest calibration is fitted (the same win-rate shown in the EV chip), or the conservative ~\(StockSageExpectedValue.assumedWinBandLabel) prior otherwise. The ‘Deploy capital’ plan is the PORTFOLIO-level size — act on it when allocating the whole book (it layers regime sizing bias → vol-targeting shrink → per-symbol vol-regime brake → correlation de-weighting → heat cap); this per-card Size answers the SINGLE-trade question at your flat risk %."

    private func calibrationChipHelp(_ cal: StockSageConvictionCalibration) -> String {
        guard store.convictionCalibrationIsFromBacktest,
              let snap = store.persistedCalibrationSnapshot,
              cal.method != .identity else { return cal.chipHelp }
        return cal.chipHelp + " Fit from \(snap.source) · data as of \(snap.fittedAt.formatted(date: .abbreviated, time: .omitted)) · n=\(snap.sampleCount)"
    }

    @ViewBuilder private var calibrationChip: some View {
        if let cal = store.convictionCalibration {
            let assumed = cal.method == .identity
            calibrationChipChrome(assumed: assumed) {
                Label(cal.chipTitle, systemImage: assumed ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                    .font(.system(size: fontChipLabel, weight: .semibold))
                    .foregroundStyle(assumed ? DS.Palette.warningSoft : DS.Palette.successSoft)
                    .help(calibrationChipHelp(cal))
            }
        } else {
            calibrationChipChrome(assumed: true) {
                Label("win% assumed", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: fontChipLabel, weight: .semibold)).foregroundStyle(DS.Palette.warningSoft)
                    .help("Win-rate uses a cautious hand-set band (\(StockSageExpectedValue.assumedWinBandLabel)), not measured rates — run the Strategy backtest to calibrate.")
            }
        }
    }

    @ViewBuilder private func whyThisRankSection(_ idea: StockSageIdea) -> some View {
        if ideaSort == .ev,
           let exp = StockSageExpectedValue.rankExplanation(for: idea, regime: store.regime,
                                                            earnings: store.earnings, liquidity: store.liquidity,
                                                            seasonality: store.seasonality,
                                                            calibration: store.convictionCalibration),
           !exp.activeAdjustments.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text("Why this rank")
                    .font(.system(size: fontChipLabel, weight: .semibold)).foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)

                Text("Ranked on estimated EV, then adjusted:")
                    .font(.caption2).foregroundStyle(.secondary)
                ForEach(Array(exp.activeAdjustments.enumerated()), id: \.offset) { _, adj in
                    HStack(spacing: 5) {
                        Image(systemName: adj.delta >= 0 ? "arrow.up.circle.fill" : "arrow.down.circle.fill")
                            .font(.system(size: mvFont9)).foregroundStyle(adj.delta >= 0 ? DS.Palette.successSoft : DS.Palette.warningSoft)
                        Text("\(adj.delta >= 0 ? "Boosted" : "Demoted") — \(adj.label)")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Text("These are ranking weights (why it sorts where it does), not returns. The rank orders by estimated payoff — it doesn't predict it.")
                    .font(.system(size: mvFont9)).foregroundStyle(.secondary.opacity(0.8)).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 2)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Why this rank. Ranked on estimated EV, then adjusted: "
                + exp.activeAdjustments.map { "\($0.delta >= 0 ? "boosted" : "demoted") by \($0.label)" }.joined(separator: ", "))
        }
    }

    @ViewBuilder
    private func calibrationChipChrome<Content: View>(assumed: Bool, @ViewBuilder content: () -> Content) -> some View {
        let strokeColor = (assumed ? DS.Palette.warningSoft : DS.Palette.successSoft)
            .opacity(assumed ? 0.55 : 0.8)
        content()
            .opacity(assumed ? 0.85 : 1.0)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule().strokeBorder(
                    strokeColor,
                    style: StrokeStyle(lineWidth: 1, dash: assumed ? [3, 2] : [])
                )
            )
    }

    @ViewBuilder private var moneyVelocityCard: some View {

        let rawSummary = StockSageExpectedValue.summary(store.ideas, trades: journal.trades, fraction: parsedRiskFraction ?? 0.01, holds: velocityHolds, regime: store.regime, earnings: store.earnings, liquidity: store.liquidity, seasonality: store.seasonality, calibration: store.convictionCalibration)
        let riskFrac = parsedRiskFraction
        let s = riskFrac != nil ? rawSummary : MoneyVelocitySummary(
            bestSymbol: rawSummary.bestSymbol, bestEV: rawSummary.bestEV,
            fastestSymbol: rawSummary.fastestSymbol, fastestVelocity: rawSummary.fastestVelocity,
            weeklyR: rawSummary.weeklyR, weeklyRNet: rawSummary.weeklyRNet,
            weeklyRGrossSameBasket: rawSummary.weeklyRGrossSameBasket,
            weeklyTopCount: rawSummary.weeklyTopCount)

        let hadBrakeContent = rawSummary.worstRunLosses != nil

        let velocityLane = StockSageExpectedValue.fastLane(store.ideas, holds: velocityHolds, calibration: store.convictionCalibration, earnings: store.earnings, liquidity: store.liquidity)

        let conc = StockSageExpectedValue.fastLaneConcentration(store.ideas, holds: velocityHolds, calibration: store.convictionCalibration, earnings: store.earnings, liquidity: store.liquidity)

        let firstScanCaption = Self.firstScanProgressCaption(isLoadingIdeas: store.isLoadingIdeas, ideasUpdated: store.ideasUpdated, progress: store.ideasProgress)
        if s.hasContent {
            VStack(alignment: .leading, spacing: 6) {
            Button {
                if let best = StockSageExpectedValue.bestOpportunity(store.ideas, regime: store.regime, earnings: store.earnings, liquidity: store.liquidity, seasonality: store.seasonality, calibration: store.convictionCalibration) { selectedIdea = best.idea }
            } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "bolt.fill").font(.system(size: mvFont12)).foregroundStyle(DS.Palette.accent)
                        Text("Money velocity — fastest moves now").font(.system(size: mvFont11, weight: .bold)).foregroundStyle(.white)
                        Spacer()
                        calibrationChip
                    }

                    if let firstScanCaption {
                        Text(firstScanCaption)
                            .font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            .accessibilityHidden(true)
                    }
                    HStack(alignment: .top, spacing: DS.Space.lg) {
                        if let sym = s.bestSymbol, let ev = s.bestEV {
                            VStack(alignment: .leading, spacing: 2) {

                                ideaMetric("Best now", sym, sub: String(format: "Est. EV %+.2fR (gross)", ev))
                                    .help(MoneyVelocityCopy.bestOpportunity + tomTiltDisclosureSuffix)
                                if let ep = store.earnings[sym.uppercased()], ep.isWarning {
                                    let badge = ep.severity == .imminent ? "⚠︎ earnings ~\(ep.daysUntil)d" : "earnings ~\(ep.daysUntil)d"
                                    Text(badge).font(.system(size: mvFont8))
                                        .foregroundStyle(ep.severity == .imminent ? DS.Palette.dangerSoft : .secondary)
                                }
                            }
                        }
                        if let sym = s.fastestSymbol, let v = s.fastestVelocity {
                            VStack(alignment: .leading, spacing: 2) {
                                ideaMetric("Fastest", sym, sub: String(format: "%+.2fR/day net", v))
                                if let ep = store.earnings[sym.uppercased()], ep.isWarning {
                                    let badge = ep.severity == .imminent ? "⚠︎ earnings ~\(ep.daysUntil)d" : "earnings ~\(ep.daysUntil)d"
                                    Text(badge).font(.system(size: mvFont8))
                                        .foregroundStyle(ep.severity == .imminent ? DS.Palette.dangerSoft : .secondary)
                                }
                            }
                        }
                        if let netWk = s.weeklyRNet {

                            ideaMetric("Est./week", String(format: "%+.1fR", netWk), sub: "net of est. costs, top \(s.weeklyTopCount ?? 3)", subColor: .secondary)

                                .help(weeklyGrossHelp(String(format: "1R = the amount you risk on one trade (entry→stop distance × size). Net of estimated costs — sums the top fast-lane NET velocities%@. It can include ideas the net-cost floor demotes on the boards; the 'Fastest' pick excludes them. An estimate, not income.", s.weeklyRGrossSameBasket.map { String(format: " (gross %+.1fR before costs)", $0) } ?? ""), netFigure: true))
                        } else if let wk = s.weeklyR {

                            ideaMetric("Est./week", String(format: "%+.1fR", wk), sub: "gross, if you run top \(s.weeklyTopCount ?? 3)", subColor: .secondary)
                                .help(weeklyGrossHelp("Gross, before costs — sums the top fast-lane GROSS velocities. It can include ideas the net-cost floor demotes on the boards; the 'Fastest' pick excludes them. An estimate, not income."))
                        }
                        Spacer(minLength: 0)
                    }

                    if let wk = s.weeklyRNet ?? s.weeklyR, let acct = StockSageInput.positiveAmount(sizerAccount), let rp = StockSageInput.percent(sizerRiskPct) {

                        let usd = wk * acct * (rp / 100)

                        Text(String(format: "≈ %@$%.0f/week at $%.0f acct, %.1f%% risk — %@", usd < 0 ? "-" : "+", abs(usd), acct, rp, s.weeklyRNet != nil ? MoneyVelocityCopy.weeklyDollarsNet : MoneyVelocityCopy.weeklyDollars))
                            .font(.system(size: mvFont9, weight: .medium))
                            .foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                            .help((s.weeklyRNet != nil ? "Net of est. costs — weekly R × the dollar value of 1R. " : "Gross, before costs — weekly R × the dollar value of 1R. ") + "Can include ideas the net-cost floor demotes on the boards; the 'Fastest' pick excludes them. NOT income.")

                        if StockSageExpectedValue.weeklyDollarsIncludesUnfundableRow(lane: velocityLane, account: acct, riskFraction: rp / 100, fxRatesToUSD: sizingFXRates(for: velocityLane.map(\.symbol))) {
                            Text("⚠︎ At least one of the top setups summed above is below the 1-share minimum at this account size — the $/week figure overstates what you can actually place. See 'Size it now' on each idea.")
                                .font(.system(size: mvFont8)).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if let d = velocityHistory.lastDelta, abs(d) >= 0.05 {
                        Text(String(format: "Since last session: gross weekly-R %@ %.1fR — %@", d >= 0 ? "↑" : "↓", abs(d), MoneyVelocityCopy.ownHistory))
                            .font(.system(size: mvFont8))
                            .foregroundStyle(d >= 0 ? DS.Palette.successSoft : DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                    }
                    if let ch = velocityHistory.change {
                        let movers = [ch.bestChangedTo.map { "best → \($0)" }, ch.fastestChangedTo.map { "fastest → \($0)" }].compactMap { $0 }
                        if !movers.isEmpty {
                            Text("Mover: \(movers.joined(separator: ", ")) — \(MoneyVelocityCopy.ownHistory)")
                                .font(.system(size: mvFont8)).foregroundStyle(DS.Palette.accent).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if let t = velocityHistory.trend {
                        let rising = t.direction == .rising, fading = t.direction == .fading
                        HStack(spacing: 5) {
                            Image(systemName: rising ? "arrow.up.right" : (fading ? "arrow.down.right" : "arrow.right"))
                                .font(.system(size: mvFont8, weight: .bold))
                                .foregroundStyle(rising ? DS.Palette.successSoft : (fading ? DS.Palette.warningSoft : .secondary))
                            Text(String(format: "Your opportunity set is %@ (recent gross wk-R %+.1f vs %+.1f early) — %@",
                                        t.direction.rawValue, t.recentAvg, t.earlyAvg, MoneyVelocityCopy.ownHistory))
                                .font(.system(size: mvFont8)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            if velocityHistory.series.count >= 2 {
                                Sparkline(values: velocityHistory.series.map(\.weeklyR))
                                    .stroke(rising ? DS.Palette.successSoft : (fading ? DS.Palette.warningSoft : DS.Palette.surfaceStroke),
                                            style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
                                    .frame(width: 48, height: 14)
                            }
                        }
                    }
                    if let ddPct = s.worstRunDrawdownPct, let losses = s.worstRunLosses {
                        Text(String(format: "⚠︎ Brake — your worst run (%d) at %.1g%%/trade ≈ −%.1f%% to the account. %@", losses, s.riskFraction * 100, ddPct * 100, MoneyVelocityCopy.drawdownBrake))
                            .font(.system(size: mvFont10, weight: .semibold))
                            .foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel(String(format: "Risk warning: worst losing run %d trades at %.1g percent risk is about %.1f percent drawdown. Size to survive variance.", losses, s.riskFraction * 100, ddPct * 100))
                    } else if riskFrac == nil && hadBrakeContent {

                        Text("Enter risk % to see your drawdown brake.")
                            .font(.system(size: mvFont10, weight: .semibold))
                            .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if let conc, let warning = StockSageExpectedValue.moneyVelocityConcentrationWarning(conc) {
                        Text(warning)
                            .font(.system(size: mvFont10, weight: .semibold))
                            .foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                            .accessibilityLabel("Velocity warning: the fastest \(conc.total) ideas are all \(conc.dominantClass) — concentration risk; size them as one bet")
                    }
                    Text(MoneyVelocityCopy.summary)
                        .font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(DS.Space.sm).frame(maxWidth: .infinity, alignment: .leading)
                .background(DS.Palette.accent.opacity(0.07), in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).stroke(DS.Palette.accent.opacity(0.3), lineWidth: 1))
            }
            .buttonStyle(LuxPressStyle())

            .accessibilityLabel("Money velocity summary; tap for the best opportunity"

                + ({ () -> String in
                    var t = ""
                    if let firstScanCaption { t += ". \(firstScanCaption)" }
                    if let sym = s.bestSymbol, let ev = s.bestEV { t += String(format: ". Best now %@, estimated EV %+.2f R gross", sym, ev) }
                    if let sym = s.fastestSymbol, let v = s.fastestVelocity { t += String(format: ". Fastest %@, %+.2f R per day net", sym, v) }
                    if let netWk = s.weeklyRNet {
                        t += String(format: ". Estimated %+.1f R per week net of estimated costs", netWk)

                        if let wk = s.weeklyRGrossSameBasket { t += String(format: ", gross %+.1f R before costs", wk) }
                        t += ", top \(s.weeklyTopCount ?? 3) — an estimate, not income"
                    } else if let wk = s.weeklyR {
                        t += String(format: ". Estimated %+.1f R per week gross, before costs — an estimate, not income", wk)
                    }

                    if !tomTiltDisclosureSuffix.isEmpty {
                        t += ". Best-now ranking includes a small seasonal month tilt."
                    }

                    if let acct = StockSageInput.positiveAmount(sizerAccount), let rp = StockSageInput.percent(sizerRiskPct),
                       StockSageExpectedValue.weeklyDollarsIncludesUnfundableRow(lane: velocityLane, account: acct, riskFraction: rp / 100, fxRatesToUSD: sizingFXRates(for: velocityLane.map(\.symbol))) {
                        t += ". Warning: at least one of the top setups summed is below the 1-share minimum at this account size; the dollar-per-week figure overstates what you can actually place."
                    }
                    return t
                }())
                + ({ () -> String in
                    if let ddPct = s.worstRunDrawdownPct, let losses = s.worstRunLosses {
                        return String(format: ". Risk warning: worst losing run %d trades at %.1g percent risk is about %.1f percent drawdown.", losses, s.riskFraction * 100, ddPct * 100)
                    }
                    if riskFrac == nil && hadBrakeContent { return ". Enter risk percent to see your drawdown brake." }
                    return ""
                }())
                + ({ () -> String in
                    guard let conc, conc.isConcentrated else { return "" }
                    return ". Velocity warning: the fastest \(conc.total) ideas are all \(conc.dominantClass), concentration risk; size them as one bet."
                }()))
            .help(StockSageGlossary.moneyVelocityHelp)
            HStack(spacing: 6) {
                Spacer()
                Button {
                    var plan = StockSageExpectedValue.playbook(s)
                    if store.isSampleData {

                        plan = "⚠ SAMPLE DATA — illustrative prices, NOT live quotes. Re-price before any order.\n" + plan
                    }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(plan, forType: .string)
                } label: {
                    Label("Copy plan", systemImage: "doc.on.doc").font(.system(size: mvFont9, weight: .medium))
                }
                .buttonStyle(.plain).foregroundStyle(DS.Palette.accent)
                .help("Copy a short, caveated money-velocity action list to the clipboard.")
            }
            }
        }
    }

    /// Always-visible best-move action CTA. Reuses the SAME `bestOpportunity` call
    /// `moneyVelocityCard`'s tap target already makes (no new fetch), `StockSagePositionSizer`
    /// for the size line, and `StockSageTodayPlan.build` for the copy action — identical to
    /// `bestOpportunityCard`, just rendered globally instead of only inside the Ideas tab.
    /// Renders nothing without a positive-EV buy idea (bestOpportunity's own `e.evR > 0`
    /// guard) — never manufactures a move. Crypto (`StockSageAllocation.assetClass == "Crypto"`,
    /// the SAME predicate `fastLaneStrip` already uses) gets the warning tint + an honest
    /// 24h-range variance line from the idea's ALREADY-STORED `realizedVol` — no new volatility
    /// computation.
    @ViewBuilder private var bestOpportunityCTA: some View {
        if let best = StockSageExpectedValue.bestOpportunity(store.ideas, regime: store.regime, earnings: store.earnings, liquidity: store.liquidity, seasonality: store.seasonality, calibration: store.convictionCalibration) {
            let idea = best.idea, ev = best.ev
            let isCrypto = StockSageAllocation.assetClass(idea.symbol) == "Crypto"
            let variance: Double? = isCrypto ? StockSageExpectedValue.dailyVariancePct(annualizedVol: idea.realizedVol) : nil

            let staleAsOf = Self.staleAsOfPrice(idea.priceAsOf, now: Date())

            let cardIsStaleOverall = Self.cardIsStale(generatedAt: idea.generatedAt, now: Date(), priceAsOf: idea.priceAsOf)
            let analysisStaleOnly = cardIsStaleOverall && staleAsOf == nil

            let ctaGate: TradeGateVerdict? = parsedRiskFraction != nil
                ? tradeGateVerdict(for: idea, inputs: tradeGateInputs(for: idea)) : nil
            let ctaNetEV = StockSageExpectedValue.netEVR(for: idea, calibration: store.convictionCalibration)

            let todayFirstSymbol = StockSageTodayPlan.rankedActions(
                store.ideas, account: StockSageInput.positiveAmount(sizerAccount),
                riskFraction: StockSageInput.percent(sizerRiskPct).map { $0 / 100 },
                holds: velocityHolds, calibration: store.convictionCalibration, marketRegime: store.regime,
                earnings: store.earnings, liquidity: store.liquidity,
                positions: portfolio.positions, journalTrades: journal.trades,
                mode: .equityExecutableFirst, max: 1,
                fxRatesToUSD: sizingFXRates(for: store.ideas.map(\.symbol))).first?.symbol
            let crownDivergenceSuffix = (todayFirstSymbol != nil && todayFirstSymbol != idea.symbol)
                ? " Today's plan leads with \(todayFirstSymbol!) — different lens." : ""

            let sizeInfo: (text: String, isWarning: Bool, exceedsAccount: Bool) = {
                if let stop = idea.advice.stopPrice, let acct = StockSageInput.positiveAmount(sizerAccount),
                   let rp = StockSageInput.percent(sizerRiskPct),
                   let ps = sizedPosition(account: acct, riskFraction: rp / 100, symbol: idea.symbol, entry: idea.price, stop: stop) {

                    let pctUSD = pctOfAccountUSD(ps, symbol: idea.symbol, account: acct)
                    return (StockSagePositionSizer.summaryLine(ps, riskPct: rp, symbol: idea.symbol, pctOverride: pctUSD), pctUSD > 100 || ps.shares == 0, pctUSD > 100)
                }
                return ("Set account to size — add one in the position sizer below.", false, false)
            }()
            let accessibilityText: String = {
                var s = "Do this now: \(idea.symbol), \(idea.advice.action.rawValue), estimated EV \(String(format: "%.2f", ev.evR)) R gross, entry \(adaptivePrice(idea.price))"
                if let stop = idea.advice.stopPrice { s += ", stop \(adaptivePrice(stop))" }

                s += ", " + sizeInfo.text
                if sizeInfo.exceedsAccount { s += ". Size warning: position exceeds account balance" }
                if let variance { s += String(format: ", typical 24-hour range plus or minus %.1f percent", variance) }
                if let staleAsOf {
                    s += ". Price as of \(staleAsOf.formatted(.relative(presentation: .named))) — not live; re-price before ordering"
                } else if analysisStaleOnly {
                    s += ". Analysis over 4h old — re-scan for a current read"
                }
                if let g = ctaGate {
                    s += ". Pre-trade gate: \(g.decision == .blocked ? "do not trade" : g.decision.rawValue)."
                }

                if let net = ctaNetEV {
                    s += String(format: ", about %+.2f R net estimated", net)
                }
                if !tomTiltDisclosureSuffix.isEmpty {
                    s += ". Ranking includes a small seasonal month tilt."
                }

                if !crownDivergenceSuffix.isEmpty {
                    if !s.hasSuffix(".") { s += "." }
                    s += crownDivergenceSuffix
                }

                if let firstScanCaption = Self.firstScanProgressCaption(isLoadingIdeas: store.isLoadingIdeas, ideasUpdated: store.ideasUpdated, progress: store.ideasProgress) {
                    if !s.hasSuffix(".") { s += "." }
                    s += " " + firstScanCaption
                }
                return s
            }()
            BestOpportunityActionCard(
                symbol: idea.symbol,
                actionLabel: idea.advice.action.rawValue,
                actionColor: actionColor(idea.advice.action),
                actionTextColor: actionTextColor(idea.advice.action),
                isCrypto: isCrypto,
                entryText: "Entry ~\(adaptivePrice(idea.price))",
                stopText: idea.advice.stopPrice.map { "stop \(adaptivePrice($0))" },
                sizeText: sizeInfo.text + (ctaGate?.decision == .blocked ? " — gate: do NOT trade at this risk %" : ""),
                sizeIsWarning: sizeInfo.isWarning || ctaGate?.decision == .blocked,
                evText: String(format: "Est. EV %+.2fR (gross)", ev.evR)
                    + (ctaNetEV.map { String(format: " · ≈%+.2fR net est.", $0) } ?? ""),
                gateLabel: ctaGate.map { $0.decision == .blocked ? "DO NOT TRADE" : $0.decision.rawValue.uppercased() },
                gateColor: ctaGate.map { $0.decision == .blocked ? DS.Palette.danger
                         : ($0.decision == .caution ? DS.Palette.warningSoft.opacity(0.85) : DS.Palette.successSoft.opacity(0.85)) } ?? .clear,

                caveatText: MoneyVelocityCopy.bestOpportunity + tomTiltDisclosureSuffix + crownDivergenceSuffix
                    + (Self.firstScanProgressCaption(isLoadingIdeas: store.isLoadingIdeas, ideasUpdated: store.ideasUpdated, progress: store.ideasProgress).map { " " + $0 } ?? ""),
                varianceText: variance.map { String(format: "Typical 24h range ±%.1f%% — size down for 24/7.", $0) },
                staleAsOfText: staleAsOf.map { "⚠︎ Price as of \($0.formatted(.relative(presentation: .named))) — not live; re-price before ordering." }
                    ?? (analysisStaleOnly ? "⚠︎ Analysis over 4h old — re-scan for a current read." : nil),
                accessibilityText: accessibilityText,
                onTap: { selectedIdea = idea },
                onCopy: {

                    let plan = StockSageTodayPlan.build(
                        idea: idea, ev: ev,
                        account: StockSageInput.positiveAmount(sizerAccount),
                        riskFraction: StockSageInput.percent(sizerRiskPct).map { $0 / 100 },
                        daysToEarnings: store.earnings[idea.symbol.uppercased()]?.daysUntil,
                        isSample: store.isSampleData,

                        positions: portfolio.positions,

                        priceAsOf: idea.priceAsOf,
                        fxRatesToUSD: sizingFXRates(for: [idea.symbol]),

                        analysisStale: analysisStaleOnly)
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(plan, forType: .string)
                },
                mvFont9: mvFont9,
                mvFont10: mvFont10,
                mvFont11: mvFont11,
                mvFont12: mvFont12,
                mvFont13: mvFont13,
                mvFont15: mvFont15)
        }
    }

    private func fastLaneWeeklyDollarLine(wk: Double, netWkOpt: Double?, lane: [StockSageIdea],
                                          tradingDays: Double, acct: Double, rp: Double) -> String {
        let usd = (netWkOpt ?? wk) * acct * (rp / 100)
        let grossPart: String
        if netWkOpt != nil {
            let grossSame = StockSageExpectedValue.expectedWeeklyR(lane: lane, ideas: store.ideas, tradingDays: tradingDays, holds: velocityHolds, calibration: store.convictionCalibration, earnings: store.earnings, liquidity: store.liquidity) ?? wk
            let g = grossSame * acct * (rp / 100)
            grossPart = String(format: " (gross %@$%.0f)", g < 0 ? "-" : "+", abs(g))
        } else {
            grossPart = ""
        }
        return String(format: "≈ %@$%.0f/week at $%.0f account, %.1f%% risk — %@%@; estimate, high variance, NOT income.",
                      usd < 0 ? "-" : "+", abs(usd), acct, rp, netWkOpt != nil ? "net of est. costs" : "gross, before costs", grossPart)
    }

    @ViewBuilder private var fastLaneStrip: some View {
        let lane = StockSageExpectedValue.fastLane(store.ideas, holds: velocityHolds, calibration: store.convictionCalibration, earnings: store.earnings, liquidity: store.liquidity)
        if lane.count >= 2 {

            let split = (crypto: lane.filter { StockSageAllocation.assetClass($0.symbol) == "Crypto" },
                         equity: lane.filter { StockSageAllocation.assetClass($0.symbol) == "Equity" })

            let tradingDays = StockSageExpectedValue.tradingDaysForLane(lane: lane)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "hare.fill").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.accent)
                    Text("Fast lane — fastest compounding").font(.system(size: mvFont11, weight: .bold)).foregroundStyle(.white)
                    Spacer()

                    if !split.crypto.isEmpty {
                        Picker("", selection: $fastLaneBoard) {
                            ForEach(FastLaneBoard.allCases) { b in Text(b.rawValue).tag(b) }
                        }.labelsHidden().pickerStyle(.segmented).frame(width: 170)
                        .accessibilityLabel("Fast-lane board filter")
                    }
                }

                Text("Ranked by growth rate (log-growth at ½-Kelly) — a steady compounder can out-rank a higher-EV/day but higher-variance lottery setup.")
                    .font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

                if fastLaneBoard != .equities {
                    fastLaneBoardSection(title: "Crypto fast lane (base ~\(Int(cryptoHoldDays))d, 24/7)", ideas: split.crypto)
                }

                if fastLaneBoard != .crypto || split.crypto.isEmpty {
                    fastLaneBoardSection(title: "Equity swing lane (base ~\(Int(equityHoldDays))d)", ideas: split.equity)
                }

                if !split.crypto.isEmpty, !split.equity.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.left.and.right").font(.system(size: mvFont9)).foregroundStyle(.secondary)
                        if let c = store.laneCorrelationValue {
                            Text(String(format: "Correlation now: %.2f (%@)", c,
                                        c >= 0.5 ? "moving together — poor hedge" : (c <= -0.2 ? "genuinely offsetting" : "loosely related")))
                                .font(.system(size: mvFont9, weight: .medium))
                                .foregroundStyle(c >= 0.5 ? DS.Palette.warningSoft : DS.Palette.textSecondary)
                        } else if store.laneCorrelationCompleted {

                            Text("Correlation unavailable").font(.system(size: mvFont9)).foregroundStyle(.secondary)
                        } else {
                            Text("Correlation — fetching…").font(.system(size: mvFont9)).foregroundStyle(.secondary)
                        }
                    }
                    .task(id: (split.crypto.map(\.symbol) + split.equity.map(\.symbol)).sorted()) {
                        await store.refreshLaneCorrelation(holds: velocityHolds)
                    }
                    if StockSageExpectedValue.cryptoRotationDominant(crypto: split.crypto, equity: split.equity, holds: velocityHolds, calibration: store.convictionCalibration) {
                        Text("⚠︎ Fastest rotation is 24/7 crypto — gap risk; size down if you sleep. \(MoneyVelocityCopy.cannotHedgeOvernight)")
                            .font(.system(size: mvFont9, weight: .medium))
                            .foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let wk = StockSageExpectedValue.expectedWeeklyR(store.ideas, tradingDays: tradingDays, holds: velocityHolds, calibration: store.convictionCalibration) {

                    Text(String(format: "≈ %+.1fR/week gross, before costs, if you run the top %d — estimate, high variance, assumes you take and re-cycle these. Not a promise.", wk, Swift.min(3, lane.count)))
                        .font(.system(size: mvFont9, weight: .medium))
                        .foregroundStyle(DS.Palette.successSoft).fixedSize(horizontal: false, vertical: true)
                        .help(weeklyGrossHelp("Gross, before costs — sums the top fast-lane GROSS velocities. It can include ideas the net-cost floor demotes on the boards; the 'Fastest' pick excludes them. An estimate, not income.", tradingDays: tradingDays))
                    let netWkOpt = StockSageExpectedValue.netExpectedWeeklyR(lane: lane, ideas: store.ideas, tradingDays: tradingDays, holds: velocityHolds, calibration: store.convictionCalibration, earnings: store.earnings, liquidity: store.liquidity)
                    if let netWk = netWkOpt {
                        Text(String(format: "   ↳ %+.1fR/week net (after est. costs)", netWk))
                            .font(.system(size: mvFont8)).foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                    }

                    if let acct = StockSageInput.positiveAmount(sizerAccount), let rp = StockSageInput.percent(sizerRiskPct) {

                        Text(fastLaneWeeklyDollarLine(wk: wk, netWkOpt: netWkOpt, lane: lane, tradingDays: tradingDays, acct: acct, rp: rp))
                            .font(.system(size: mvFont9, weight: .medium))
                            .foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                            .help((netWkOpt != nil ? "Net of est. costs — weekly R × the dollar value of 1R. " : "Gross, before costs — weekly R × the dollar value of 1R. ") + "Can include ideas the net-cost floor demotes on the boards; the 'Fastest' pick excludes them. NOT income.")
                    }
                }
                if let conc = StockSageExpectedValue.fastLaneConcentration(lane: lane), conc.isConcentrated {
                    Text("⚠︎ Your top \(conc.total) fastest are all \(conc.dominantClass) — likely correlated; that's closer to ONE bet than \(conc.total). Size all \(conc.total) TOGETHER at 1-2% total risk, not per symbol.")
                        .font(.system(size: mvFont9, weight: .medium))
                        .foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                }
                Text(MoneyVelocityCopy.fastLane)
                    .font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: DS.Space.md) {
                    Text("Hold est:").font(.system(size: mvFont9)).foregroundStyle(.secondary)
                    Stepper(value: $cryptoHoldDays, in: 1...60, step: 1) {
                        Text("crypto \(Int(cryptoHoldDays))d").font(.system(size: mvFont9)).foregroundStyle(.white)
                    }.frame(maxWidth: 132)
                    Stepper(value: $equityHoldDays, in: 1...180, step: 1) {
                        Text("equity \(Int(equityHoldDays))d").font(.system(size: mvFont9)).foregroundStyle(.white)
                    }.frame(maxWidth: 132)
                    Spacer(minLength: 0)
                }
                .help("Anchor for each idea's estimated hold — the engine adjusts per setup (target distance ÷ typical daily move, clamped 0.4–3× this value). A shorter anchor biases the hold estimate down but the per-idea adjustment can override it.")
            }
            .padding(DS.Space.sm).frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.Palette.accent.opacity(0.06), in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).stroke(DS.Palette.accent.opacity(0.25), lineWidth: 1))
            .help(StockSageGlossary.explain(.fastLane))
        }
    }

    @ViewBuilder private func fastLaneBoardSection(title: String, ideas: [StockSageIdea]) -> some View {
        if !ideas.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(title.uppercased()).font(.system(size: mvFont8, weight: .semibold)).foregroundStyle(.secondary)
                ForEach(ideas.prefix(5), id: \.id) { idea in fastLaneRow(idea) }
            }
        }
    }

    /// A single fast-lane row — factored out of the old inline ForEach so both boards share it
    /// byte-identically (same fields, same accessibility label as before the split).
    @ViewBuilder private func fastLaneRow(_ idea: StockSageIdea) -> some View {
        if let v = StockSageExpectedValue.velocity(for: idea, holds: velocityHolds, calibration: store.convictionCalibration) {
            let floorFlag = StockSageExpectedValue.netCostFloorFlag(for: idea, holds: velocityHolds, calibration: store.convictionCalibration)
            let earnFlag  = StockSageExpectedValue.earningsRankFlag(for: idea, earnings: store.earnings)
            Button { selectedIdea = idea } label: {
                HStack(spacing: DS.Space.sm) {
                    Text(idea.symbol).font(.system(size: mvFont12, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 84, alignment: .leading)
                    Text(String(format: "%+.3fR/day gross", v)).font(.system(size: mvFont11, design: .monospaced))
                        .foregroundStyle(DS.Palette.successSoft)

                    if let mq = idea.momentumQuality {
                        let mqHot   = mq >= 2.0 / 3.0
                        let mqMixed = mq >= 1.0 / 3.0
                        let mqColor = mqHot ? DS.Palette.successSoft : mqMixed ? DS.Palette.warningSoft : DS.Palette.dangerSoft
                        let mqLabel = mqHot ? "hot" : mqMixed ? "mixed" : "cold"
                        HStack(spacing: 3) {
                            Circle().fill(mqColor).frame(width: 5, height: 5)
                            Text(mqLabel).font(.system(size: mvFont8)).foregroundStyle(mqColor)
                        }
                        .help("Momentum read: ER trend + MACD histogram + 21-day return — short histories may use fewer than 3 signals. A 1-day blip is not a 3-12d win. Descriptive, not predictive.")
                    }
                    if !earnFlag.badge.isEmpty {
                        Text(earnFlag.badge).font(.system(size: mvFont8))
                            .foregroundStyle(earnFlag.isDemoted ? DS.Palette.warningSoft : .secondary)
                    }
                    if floorFlag.isDeranked {
                        Text("below net-cost floor").font(.system(size: mvFont8)).foregroundStyle(DS.Palette.warningSoft)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: mvFont8)).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }.buttonStyle(LuxPressStyle())
            .accessibilityLabel({
                var label = "\(idea.symbol): \(String(format: "%+.3f", v)) R per day gross velocity"

                if let mq = idea.momentumQuality {
                    let mqLabel = mq >= 2.0/3.0 ? "hot" : mq >= 1.0/3.0 ? "mixed" : "cold"
                    label += ", momentum \(mqLabel)"
                }
                if StockSageAllocation.assetClass(idea.symbol) == "Crypto" { label += ", 24/7 volatile" }
                if !earnFlag.badge.isEmpty { label += ", \(earnFlag.badge)" }
                if floorFlag.isDeranked { label += ", below net-cost floor" }
                label += ". Tap for the plan."
                return label
            }())
        }
    }

    @ViewBuilder private var todaysActionsCard: some View {
        let plans = StockSageTodayPlan.rankedActions(
            store.ideas,
            account: StockSageInput.positiveAmount(sizerAccount),
            riskFraction: StockSageInput.percent(sizerRiskPct).map { $0 / 100 },
            holds: velocityHolds,
            calibration: store.convictionCalibration,
            marketRegime: store.regime,
            earnings: store.earnings,
            liquidity: store.liquidity,

            positions: portfolio.positions,
            journalTrades: journal.trades,
            mode: .equityExecutableFirst,
            fxRatesToUSD: sizingFXRates(for: store.ideas.map(\.symbol)))

        let globalBestSymbol = StockSageExpectedValue.bestOpportunity(store.ideas, regime: store.regime, earnings: store.earnings, liquidity: store.liquidity, seasonality: store.seasonality, calibration: store.convictionCalibration)?.idea.symbol
        MarketsTodayActionsCard(plans: plans, isSampleData: store.isSampleData, onSelectSymbol: { symbol in
            if let idea = store.ideas.first(where: { $0.symbol == symbol }) { selectedIdea = idea }
        }, globalBestSymbol: globalBestSymbol)
    }

    private var strategyBacktestPanel: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: DS.Space.sm) {
                Image(systemName: "chart.bar.xaxis").font(.system(size: mvFont16)).foregroundStyle(DS.Palette.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Strategy backtest").font(DS.Typography.titleM).foregroundStyle(.white)
                        .help(StockSageGlossary.strategyHelp)
                    Text(store.strategyBacktest.map { "Tested \($0.symbolsTested)/\(StockSageStrategyBacktest.sampleSymbols.count) names, ~5 years — does the system hold up?" }
                         ?? "The advisor's rules across the sample (~\(StockSageStrategyBacktest.sampleSymbols.count) names), ~5 years — does the system hold up?")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button { Task { await store.refreshStrategyBacktest() } } label: {
                    HStack(spacing: 6) {
                        Group {
                            if store.isLoadingStrategy { ProgressView().controlSize(.small).tint(.white) }
                            else { Image(systemName: "play.fill").font(.system(size: mvFont10, weight: .semibold)) }
                        }
                        Text(store.isLoadingStrategy ? "Running…" : "Run").font(.system(size: mvFont11, weight: .semibold)).contentTransition(.opacity)
                    }
                    .foregroundStyle(.white).padding(.horizontal, 11).padding(.vertical, 6)
                    .background(DS.Palette.accent, in: Capsule())
                }
                .buttonStyle(LuxPressStyle()).disabled(store.isLoadingStrategy)
                .help("Backtest the advisor's rules across the sample universe (~5y each)")
            }
            if let e = store.strategyError {
                Text(e).font(.caption2).foregroundStyle(DS.Palette.warningSoft)
            }
            if let s = store.strategyBacktest {
                HStack(spacing: DS.Space.sm) {
                    ideaMetric("Trades", "\(s.totalTrades)")

                    ideaMetric("Win", String(format: "%.0f%%", s.blendedWinRate * 100),
                               color: BacktestVerdict.metricColor(positive: s.blendedWinRate >= 1.0 / 3, significant: s.isSignificant))
                    ideaMetric("Avg R", String(format: "%+.2f", s.avgR),
                               color: BacktestVerdict.metricColor(positive: s.avgR >= 0, significant: s.isSignificant))
                    ideaMetric("Total R", String(format: "%+.0f", s.totalR),
                               color: BacktestVerdict.metricColor(positive: s.totalR >= 0, significant: s.isSignificant))
                    ideaMetric("Worst-name DD", String(format: "−%.0fR", s.worstDrawdownR), color: DS.Palette.dangerSoft)
                    ideaMetric("Pooled DD (eq-wt)", String(format: "−%.0fR", s.pooledDrawdownR), color: DS.Palette.dangerSoft)
                        .help("Equal-weight pooled proxy: all trades across all names, sorted chronologically, cumulative-R worst peak-to-trough. Ignores position sizing and concurrency — not a true sized-portfolio drawdown. Typically larger than worst single-name DD because losses across symbols stack in time.")
                    ideaMetric("Profit.", "\(s.symbolsProfitable)/\(s.symbolsWithTrades)")
                    Spacer(minLength: 0)
                }
                if !s.isSignificant && s.totalTrades > 0 {
                    Text("⚠︎ \(s.totalTrades) trades — still a small sample; treat as illustrative.")
                        .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                }

                if s.totalTrades > 0 {
                    let pass = s.passesHonestSignificance
                    HStack(alignment: .firstTextBaseline, spacing: DS.Space.xs) {
                        Image(systemName: pass ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                            .font(.system(size: mvFont10))
                        Text(s.significanceVerdict).fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.caption2)
                    .foregroundStyle(pass ? DS.Palette.successSoft : DS.Palette.warningSoft)
                    .help("Harvey-Liu-Zhu (2016): with many strategy variants tried, the significance bar rises to t>3 (not 2.0). Necessary, not sufficient.")
                }

                if s.totalTrades > 0, let d = s.deflatedSharpe {

                    let dpass = s.deflatedSharpeShowsPass
                    let dWord = s.isSignificant ? (dpass ? "PASS (honest bar >95%)" : "UNPROVEN (honest bar >95%)")
                                                : "UNPROVEN (sample too small — <100 trades)"
                    HStack(alignment: .firstTextBaseline, spacing: DS.Space.xs) {
                        Image(systemName: dpass ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                            .font(.system(size: mvFont10))
                        Text(String(format: "Deflated Sharpe (selection-bias haircut, ~%d variants tried): DSR %.0f%% — %@.",
                                    d.trials, d.dsr * 100, dWord))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.caption2)
                    .foregroundStyle(dpass ? DS.Palette.successSoft : DS.Palette.warningSoft)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(String(format: "Deflated Sharpe, selection bias haircut for %d variants. DSR %.0f percent. %@.",
                                               d.trials, d.dsr * 100,
                                               dpass ? "Passes the honest bar"
                                                     : (s.isSignificant ? "Unproven, below honest bar"
                                                                        : "Unproven, sample too small under 100 trades")))
                    .help(StockSageDeflatedSharpe.caveat)
                }
                Text(s.caveat).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            if let cal = store.convictionCalibration {
                let assumed = cal.method == .identity
                HStack(spacing: 6) {
                    Image(systemName: assumed ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
                        .font(.system(size: mvFont11))
                        .foregroundStyle(assumed ? DS.Palette.warningSoft : DS.Palette.successSoft)
                    Text(assumed
                         ? "EV win-prob is currently the identity floor — conviction, capped at the conservative ~\(StockSageExpectedValue.assumedWinBandLabel) prior when the sample is too thin to validate out-of-sample, used as win%, assumed, not measured; more closed trades let a real fit earn 'measured'."
                         : (cal.method == .platt
                            ? "EV fitted from \(cal.sampleSize) realized trades (your journal when rich enough, else the backtest) — a central fit, not a conservative bound."
                            : "EV calibrated from \(cal.sampleSize) realized trades (your journal when rich enough, else the backtest) — measured, not assumed."))
                        .font(.caption2)
                        .foregroundStyle(assumed ? DS.Palette.warningSoft : DS.Palette.successSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .help(cal.chipHelp)
            }

            if let oos = store.calibrationOOS {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: oos.addsSkill ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                        .font(.system(size: mvFont11))
                        .foregroundStyle(oos.addsSkill ? DS.Palette.successSoft : DS.Palette.warningSoft)
                    Text(oos.addsSkill
                         ? String(format: "Conviction map holds out-of-sample: Brier %.2f vs %.2f no-skill baseline (%d test trades) — small sample, still firming up.", oos.oosBrier, oos.baselineBrier, oos.n)
                         : String(format: "Out-of-sample check: not beating the base-rate yet (Brier %.2f vs %.2f, %d test trades) — small sample, treat as unproven.", oos.oosBrier, oos.baselineBrier, oos.n))
                        .font(.caption2)
                        .foregroundStyle(oos.addsSkill ? DS.Palette.successSoft : DS.Palette.warningSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .help("Fits the conviction→win-probability map on your earlier trades and scores it on later, held-out ones (purged/embargoed split). It earns trust only by beating a no-skill base-rate predictor out-of-sample. Noisy on a small journal.")
            }
        }
        .padding(DS.Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).fill(DS.Bezel.cardFill)
                RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                    .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
            }
        )
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(DS.Palette.surfaceStroke, lineWidth: 1))
    }

    @ViewBuilder private var backtestPanel: some View {
        if store.isBacktesting || store.backtest != nil || store.backtestError != nil {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                HStack(spacing: DS.Space.sm) {
                    Image(systemName: "clock.arrow.circlepath").font(.system(size: mvFont13)).foregroundStyle(DS.Palette.accent)
                    Text(backtestTitle).font(.system(size: mvFont13, weight: .semibold)).foregroundStyle(.white)
                    Spacer()
                    if store.isBacktesting { ProgressView().controlSize(.small).tint(DS.Palette.accent) }
                }
                if let err = store.backtestError {
                    Text(err).font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                } else if let bt = store.backtest {
                    HStack(spacing: DS.Space.sm) {
                        ideaMetric("Trades", "\(bt.trades)")

                        ideaMetric("Win", String(format: "%.0f%%", bt.winRate * 100),
                                   color: BacktestVerdict.metricColor(positive: bt.winRate >= 1.0 / 3, significant: bt.isSignificant))
                        ideaMetric("Avg R", String(format: "%+.2f", bt.avgR),
                                   color: BacktestVerdict.metricColor(positive: bt.avgR >= 0, significant: bt.isSignificant))
                        ideaMetric("Total R", String(format: "%+.1f", bt.totalR),
                                   color: BacktestVerdict.metricColor(positive: bt.totalR >= 0, significant: bt.isSignificant))
                        ideaMetric("Max DD", String(format: "−%.1fR", bt.maxDrawdownR), color: DS.Palette.dangerSoft)

                        ideaMetric("Sharpe", bt.trades >= 2 ? String(format: "%.2f", bt.sharpe) : "n/a")
                        Spacer(minLength: 0)
                    }
                    if !bt.isSignificant && bt.trades > 0 {
                        Text("⚠︎ Only \(bt.trades) trades — too small a sample to trust; treat as illustrative.")
                            .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                    } else if bt.trades == 0 {
                        Text("The rules never triggered a long entry over this window.")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    if bt.openAtEndCount > 0 {
                        Text("⚠︎ \(bt.trades - bt.openAtEndCount) closed · \(bt.openAtEndCount) open at end — open trades exit at last close, so avgR may be optimistic.")
                            .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                    }

                    if let psr = bt.probabilisticSharpe {

                        let pass = psr > 0.95 && bt.isSignificant
                        let verdictWord = bt.isSignificant ? (pass ? "PASS" : "BELOW BAR") : "BELOW BAR (sample too small)"
                        HStack(alignment: .firstTextBaseline, spacing: DS.Space.xs) {
                            Image(systemName: pass ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                                .font(.system(size: mvFont10))
                            Text(String(format: "Real-edge confidence (PSR): %.0f%% — %@ (P(true Sharpe > 0) after a sample/skew/fat-tail haircut; clears sample/skew bar but does NOT include the multi-name selection-bias haircut — see strategy backtest for DSR).", psr * 100, verdictWord))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.caption2)
                        .foregroundStyle(pass ? DS.Palette.successSoft : DS.Palette.warningSoft)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(String(format: "Real edge confidence, probabilistic Sharpe ratio %.0f percent, %@.", psr * 100, verdictWord))
                        .accessibilityHint(StockSageDeflatedSharpe.caveat)
                        .help(StockSageDeflatedSharpe.caveat)
                    }

                    if bt.isSignificant {
                        let pass = bt.clearsMultipleTestingBar
                        HStack(alignment: .firstTextBaseline, spacing: DS.Space.xs) {
                            Image(systemName: pass ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                                .font(.system(size: mvFont10))
                            Text(bt.significanceVerdict).fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.caption2)
                        .foregroundStyle(pass ? DS.Palette.successSoft : DS.Palette.warningSoft)
                        .help("Harvey-Liu-Zhu (2016): once many strategy variants are tried, the significance bar rises to t>3 (not the textbook 2.0). This is necessary, not sufficient — it can't see how many variants you actually tested.")
                    }
                    if let d = bt.decay {

                        let tail = d.isRedFlag ? " — RED FLAG: likely overfit; the edge collapsed out-of-sample."
                                               : (d.oosSignificant ? "." : " — OOS sample thin (<20), low confidence.")
                        HStack(alignment: .firstTextBaseline, spacing: DS.Space.xs) {
                            if d.isRedFlag {
                                Image(systemName: "exclamationmark.octagon.fill").font(.system(size: mvFont10))
                            }
                            if d.isAvgR <= 0 {
                                Text(String(format: "No in-sample edge to decay from (in-sample %+.2fR → out-of-sample %+.2fR)%@",
                                            d.isAvgR, d.oosAvgR, tail))
                                    .fixedSize(horizontal: false, vertical: true)
                            } else {
                                Text(String(format: "Out-of-sample: kept %.0f%% of the edge (in-sample %+.2fR → out-of-sample %+.2fR)%@",
                                            d.decayRatio * 100, d.isAvgR, d.oosAvgR, tail))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .font(.caption2)
                        .foregroundStyle(d.isRedFlag ? DS.Palette.dangerSoft : .secondary)
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel(d.isAvgR <= 0
                            ? String(format: "No in-sample edge. In sample %+.2f R, out of sample %+.2f R.%@",
                                     d.isAvgR, d.oosAvgR, tail)
                            : String(format: "Out of sample, kept %.0f percent of the edge. In sample %+.2f R to out of sample %+.2f R.%@",
                                     d.decayRatio * 100, d.isAvgR, d.oosAvgR, tail))
                    }

                    if let trail = store.backtestTrail, bt.trades > 0, trail.trades > 0 {
                        let ddBetter = trail.maxDrawdownR < bt.maxDrawdownR - 0.05
                        let retBetter = trail.avgR > bt.avgR + 0.005

                        let ddWorse = bt.maxDrawdownR < trail.maxDrawdownR - 0.05
                        let retWorse = bt.avgR > trail.avgR + 0.005
                        let verdict = ddBetter
                            ? (retBetter ? "trail wins on both" : "trail cuts drawdown, gives up some return")
                            : (retBetter ? "trail adds return at a deeper drawdown"
                               : (!ddWorse && !retWorse ? "about a wash here" : "fixed 2:1 holds up better here"))
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: DS.Space.xs) {
                                Image(systemName: "arrow.triangle.branch").font(.system(size: mvFont10))
                                Text(String(format: "Left-tail truncation (fixed 2:1 → trail): worst trade %+.2fR → %+.2fR · worst drawdown −%.1fR → −%.1fR · per-trade stdev %.2f → %.2f (realized, net of round-trip costs, this symbol's 5y).",
                                            bt.worstTradeR, trail.worstTradeR, bt.maxDrawdownR, trail.maxDrawdownR, bt.stdevR, trail.stdevR))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Text(String(format: "Return effect: avg %+.2fR → %+.2fR — %@ — a momentum/regime bet that can be negative, not a free improvement.",
                                        bt.avgR, trail.avgR, verdict))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .font(.caption2).foregroundStyle(.secondary)
                        .help("Same entry rules, two exits, both charged the round-trip cost. Under a random walk a stop always LOWERS expected return (Kaminski-Lo) — any avg-R gain is a regime bet. The robust, mechanical part is the vol/tail cut (Han-Zhou-Zhu: left-tail truncation) — a risk-preference trade, not alpha. One symbol's 5y, whole-window (not per-regime); trade counts differ between modes. RESEARCH_2026-06-27_quant_engine_II.md checklist #3.")
                    }
                    if let u = store.underwater, !u.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Buy & hold underwater (5y)").font(.system(size: mvFont10, weight: .semibold)).foregroundStyle(.secondary)
                                Spacer()
                                Text(String(format: "worst −%.0f%% · longest %d bars under", u.maxDrawdown, u.longestUnderwaterBars))
                                    .font(.system(size: mvFont9, weight: .semibold)).foregroundStyle(DS.Palette.dangerSoft)
                            }
                            underwaterSparkline(u)
                        }
                    }
                    Text("Past performance ≠ future. Survivorship bias — only currently-listed names are tested. Rules are fixed, not optimized per symbol.")
                        .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(DS.Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.Palette.accent.opacity(0.07),
                        in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                .stroke(DS.Palette.accent.opacity(0.30), lineWidth: 1))
            .transition(.opacity.combined(with: .offset(y: -4)))
        }
    }

    /// Red area chart hanging from a 0 (new-high) line down to the worst drawdown.
    private func underwaterSparkline(_ u: UnderwaterCurve) -> some View {

        let s = u.series

        let k = max(1, s.count / 240)
        let plot: [Double] = s.count > 240
            ? stride(from: 0, to: s.count, by: k).map { lo in s[lo..<min(lo + k, s.count)].min() ?? s[lo] }
            : s
        let denom = -Swift.max(u.maxDrawdown, 0.5)
        return GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let n = plot.count
            let point: (Int) -> CGPoint = { i in
                let x = n > 1 ? w * CGFloat(i) / CGFloat(n - 1) : 0
                let frac = CGFloat(plot[i] / denom)
                return CGPoint(x: x, y: h * min(max(frac, 0), 1))
            }
            ZStack {
                Path { p in
                    guard n > 0 else { return }
                    p.move(to: CGPoint(x: 0, y: 0))
                    for i in 0..<n { p.addLine(to: point(i)) }
                    p.addLine(to: CGPoint(x: w, y: 0))
                    p.closeSubpath()
                }.fill(DS.Palette.danger.opacity(0.18))
                Path { p in
                    guard n > 0 else { return }
                    p.move(to: point(0))
                    for i in 1..<n { p.addLine(to: point(i)) }
                }.stroke(DS.Palette.danger.opacity(0.85), lineWidth: 1)
            }
        }
        .frame(height: 34)
        .accessibilityLabel(String(format: "Underwater curve, worst drawdown %.0f percent", u.maxDrawdown))
    }

    private func sizingBrakeStages(_ idea: StockSageIdea) -> [(label: String, value: Double)] {
        let a = idea.advice
        guard a.suggestedWeight > 0 else { return [] }
        var stages: [(label: String, value: Double)] = [("Base size", a.suggestedWeight)]
        if let r = store.regime {
            let adj = StockSageRegime.adjustedWeight(base: a.suggestedWeight, bias: r.sizingBias, cap: StockSageAdvisor.maxWeight)
            stages.append(("Regime size", adj))
        }
        if let vr = idea.volRegime {
            stages.append(("Vol-adj size", a.suggestedWeight * vr.sizingMultiplier))
        }
        return stages
    }

    @ViewBuilder private func sizingBrakeWaterfall(_ idea: StockSageIdea) -> some View {
        let stages = sizingBrakeStages(idea)
        if stages.count >= 2 {
            let base = stages[0].value
                VStack(alignment: .leading, spacing: 6) {
                    Text("Sizing brakes").font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(stages.indices, id: \.self) { i in
                        let s = stages[i]
                        HStack(spacing: 8) {
                            Text(s.label).font(.system(size: mvFont9)).foregroundStyle(.secondary)
                                .frame(width: 78, alignment: .leading)
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.08)).frame(height: 8)
                                    Capsule().fill(i == 0 ? DS.Palette.accent : DS.Palette.textSecondary)
                                        .frame(width: max(4, geo.size.width * min(max(base > 0 ? s.value / base : 0, 0), 1)), height: 8)
                                }
                            }
                            .frame(height: 8)
                            Text(String(format: "%.1f%%", s.value * 100))
                                .font(.system(size: mvFont9, weight: .semibold, design: .rounded))
                                .foregroundStyle(.white).frame(width: 42, alignment: .trailing)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(s.label) \(String(format: "%.1f", s.value * 100)) percent")
                    }
                    Text("Correlation de-weighting and the heat cap apply at the portfolio level, not shown per-idea. Each brake is shown applied to Base independently — they compound in the Deploy plan. " + Self.sizeMetricHelp)
                        .font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.04)))
        }
    }

    @ViewBuilder private func positionSizerPanel(_ idea: StockSageIdea) -> some View {
        if let stop = idea.advice.stopPrice {
            let entry = idea.price
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "function").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.accent)
                    Text("Position size").font(.system(size: mvFont11, weight: .semibold)).foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text("Acct $").font(.system(size: mvFont9)).foregroundStyle(.secondary)
                    journalField("10000", text: $sizerAccount, width: 72)
                        .accessibilityLabel("Account size in dollars")
                    Text("Risk %").font(.system(size: mvFont9)).foregroundStyle(.secondary)
                    journalField("1", text: $sizerRiskPct, width: 40)
                        .accessibilityLabel("Risk percent per trade")
                }
                if let acct = parsedAccount, let rf = parsedRiskFraction,
                   let ps = sizedPosition(account: acct, riskFraction: rf, symbol: idea.symbol, entry: entry, stop: stop) {

                    let usdFactor: Double = {

                        guard let rate = fxRateToUSD(conversionCurrencyForSymbol(idea.symbol)) else { return 1 }

                        let normalized = StockSageCurrency.majorUnitValue(symbol: idea.symbol, rawValue: 1)
                        return normalized * rate
                    }()
                    let notionalUSD = ps.notional * usdFactor
                    let atRiskUSD = ps.dollarsAtRisk * usdFactor
                    let pctOfAccountUSD = notionalUSD / acct * 100
                    let leveraged = pctOfAccountUSD > 100
                    if ps.shares >= 1 {
                        HStack(spacing: DS.Space.sm) {
                            ideaMetric("Shares", "\(ps.shares)", color: DS.Palette.accent)
                            ideaMetric("At risk", StockSageCurrency.approxAmount(ps.dollarsAtRisk, symbol: idea.symbol), color: DS.Palette.dangerSoft)
                            ideaMetric("Notional", StockSageCurrency.approxAmount(ps.notional, symbol: idea.symbol))
                            ideaMetric("% acct", String(format: "%.0f%%", pctOfAccountUSD),
                                       color: leveraged ? DS.Palette.dangerSoft : .white)
                            Spacer(minLength: 0)
                        }

                        Text("Sizes the LOSS: a stop-out at \(adaptivePrice(stop)) costs ~$\(String(format: "%.0f", atRiskUSD)) (\(String(format: "%.2f", atRiskUSD / acct * 100))% of the account). Not a profit promise.")
                            .font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    } else {

                        Text("Below the 1-share minimum at your account size — raise the account or risk %, or tighten the stop. This is NOT a zero-risk trade.")
                            .font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                    }

                    let isShortIdea = idea.advice.action == .sell || idea.advice.action == .reduce

                    if leveraged, let lev = StockSageLeverage.assess(account: acct, notional: notionalUSD, entry: entry,
                                                                     isShort: isShortIdea) {
                        Text("⚠︎ " + lev.verdict)
                            .font(.system(size: mvFont9))
                            .foregroundStyle(lev.canLoseMoreThanAccount ? DS.Palette.dangerSoft : DS.Palette.warningSoft)
                            .fixedSize(horizontal: false, vertical: true)
                            .help(StockSageLeverage.caveat)
                            .accessibilityLabel("Leverage warning. " + lev.verdict)
                    }

                    let gapSide: TradeSide = isShortIdea ? .short : .long
                    let acctNative = acct / usdFactor
                    if let gap = StockSageGapRisk.scenario(side: gapSide, entry: entry, stop: stop,
                                                           shares: Double(ps.shares), gapPct: 0.20, accountEquity: acctNative) {

                        let ladder = StockSageGapRisk.worstCase(side: gapSide, entry: entry, stop: stop,
                                                                shares: Double(ps.shares), accountEquity: acctNative)
                            .map { "• " + $0.verdict }.joined(separator: "\n")
                        Text("⚠︎ " + gap.verdict)
                            .font(.system(size: mvFont9))
                            .foregroundStyle(gap.exceedsAccount ? DS.Palette.dangerSoft : DS.Palette.warningSoft)
                            .fixedSize(horizontal: false, vertical: true)
                            .help(ladder.isEmpty ? StockSageGapRisk.caveat : StockSageGapRisk.caveat + "\n\n" + ladder)
                            .accessibilityLabel("Gap risk warning. " + gap.verdict)
                    }
                } else {
                    Text("Enter a valid account size and risk %.").font(.system(size: mvFont9)).foregroundStyle(.secondary)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.04)))
        }
    }

    private struct IdeaChipChrome: ViewModifier {
        let tint: Color
        func body(content: Content) -> some View {
            content
                .padding(.horizontal, IdeaSpace.chipH).padding(.vertical, IdeaSpace.chipV)
                .background(tint.opacity(0.14), in: Capsule())
                .overlay(Capsule().stroke(tint.opacity(0.35), lineWidth: 0.5))
        }
    }

    private func riskChip(_ flag: RiskFlag) -> some View {
        let color = flag.level == .high ? DS.Palette.dangerSoft
                  : (flag.level == .caution ? DS.Palette.warningSoft : DS.Palette.textSecondary)
        return HStack(spacing: DS.Space.xs) {
            Image(systemName: flag.level == .high ? "exclamationmark.triangle.fill" : "exclamationmark.circle")
                .font(.system(size: mvFont9))
            Text(flag.label).font(.system(size: fontChipLabel, weight: .semibold))
        }
        .foregroundStyle(color)
        .modifier(IdeaChipChrome(tint: color))
        .accessibilityLabel("Risk: \(flag.label)")
    }

    private var backtestTitle: String {
        if store.isBacktesting { return "Backtesting \(store.backtestSymbol ?? "")… (5y, walk-forward)" }
        if let s = store.backtestSymbol { return "Backtest: \(s) · 5y walk-forward" }
        return "Backtest"
    }

    // MARK: Idea detail sheet

    @ViewBuilder private func tradeGateView(_ v: TradeGateVerdict) -> some View {
        let color: Color = v.decision == .blocked ? DS.Palette.dangerSoft
            : (v.decision == .caution ? DS.Palette.warningSoft : DS.Palette.successSoft)
        let icon = v.decision == .blocked ? "xmark.octagon.fill"
            : (v.decision == .caution ? "exclamationmark.triangle.fill" : "checkmark.seal.fill")
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: mvFont13)).foregroundStyle(color)
                Text("Pre-trade gate — \(v.decision.rawValue)").font(.system(size: mvFont12, weight: .bold)).foregroundStyle(color)
                Spacer()
            }
            ForEach(v.checks.indices, id: \.self) { i in
                let c = v.checks[i]
                let cc: Color = c.level == .fail ? DS.Palette.dangerSoft : (c.level == .warn ? DS.Palette.warningSoft : DS.Palette.successSoft)
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: c.level == .fail ? "xmark" : (c.level == .warn ? "exclamationmark" : "checkmark"))
                        .font(.system(size: mvFont9, weight: .bold)).foregroundStyle(cc).frame(width: 10)
                    Text(c.label).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Text(v.caveat).font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(DS.Space.sm).frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.07), in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).stroke(color.opacity(0.3), lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel({ () -> String in
            var label = "Pre-trade gate: \(v.decision.rawValue). \(v.fails) failed, \(v.warns) warnings, \(v.passes) passed."

            let nonPassing = v.checks.filter { $0.level != .pass }.map { $0.label }
            if !nonPassing.isEmpty {
                label += " Failed or warned: \(nonPassing.joined(separator: ". "))."
            }
            return label
        }())
    }

    // MARK: - Full plan text helper (item 4 — honesty-floor breach fix)

    private func tradeGateInputs(for idea: StockSageIdea) -> (hasStop: Bool, rewardToRisk: Double?, resolvedNetRR: Double?, daysToEarnings: Int?) {
        let a = idea.advice
        let resolvedNetRR: Double? = {
            guard let stop = a.stopPrice, let target = a.targetPrice else { return nil }
            let (finRate, finDays) = StockSageExpectedValue.financingCostInputs(for: idea)
            return StockSageNetEdge.netRR(symbol: idea.symbol, entry: idea.price, stop: stop, target: target,
                                          annualFinancingRate: finRate, holdDays: finDays)
        }()
        let rewardToRisk: Double? = {
            guard let stop = a.stopPrice, let target = a.targetPrice else { return nil }
            let risk = abs(idea.price - stop)
            guard risk > 0 else { return nil }
            let gross = abs(target - idea.price) / risk
            return resolvedNetRR ?? gross
        }()
        return (
            hasStop: a.stopPrice != nil,
            rewardToRisk: rewardToRisk,
            resolvedNetRR: resolvedNetRR,
            daysToEarnings: store.earnings[idea.symbol.uppercased()]?.daysUntil
        )
    }

    private func tradeGateVerdict(for idea: StockSageIdea, inputs: (hasStop: Bool, rewardToRisk: Double?, resolvedNetRR: Double?, daysToEarnings: Int?)) -> TradeGateVerdict? {
        guard let rf = parsedRiskFraction else { return nil }
        return StockSageTradeGate.evaluate(
            hasStop: inputs.hasStop,
            rewardToRisk: inputs.rewardToRisk,
            riskFraction: rf,
            daysToEarnings: inputs.daysToEarnings,
            rrIsNet: inputs.resolvedNetRR != nil
        )
    }

    private func fullPlanText(for idea: StockSageIdea) -> String {
        let a = idea.advice
        let gateInputs = tradeGateInputs(for: idea)
        let copyGate: TradeGateVerdict? = {
            guard a.action == .buy || a.action == .strongBuy else { return nil }
            return tradeGateVerdict(for: idea, inputs: gateInputs)
        }()

        if let gate = copyGate, gate.decision == .blocked {
            let failLabels = gate.checks.filter { $0.level == .fail }.map(\.label)
            let warnLabels = gate.checks.filter { $0.level == .warn }.map(\.label)
            var blocked = "Copy plan skipped — \(idea.symbol) is currently BLOCKED by the pre-trade gate."
            if !failLabels.isEmpty { blocked += "\nFAIL: " + failLabels.joined(separator: "; ") }
            if !warnLabels.isEmpty { blocked += "\nWARN: " + warnLabels.joined(separator: "; ") }
            blocked += "\nNo order plan exported. Fix the gate failures, then copy again."
            if store.isSampleData {
                blocked = "⚠ SAMPLE DATA — illustrative prices, NOT live quotes. Re-price before any order.\n" + blocked
            }
            return blocked
        }
        let riskFlags = StockSageRiskFlags.flags(
            action: a.action, conviction: a.conviction, symbol: idea.symbol,
            earnings: store.earnings[idea.symbol.uppercased()],
            precheck: store.precheck[idea.symbol.uppercased()],
            regimeIsStale: store.regimeIsStale, hasRegime: store.regime != nil,
            liquidityTier: store.liquidity[idea.symbol.uppercased()]?.tier)
        let rr = a.stopPrice.flatMap { s in
            a.targetPrice.flatMap { t in StockSageRewardRisk.assess(entry: idea.price, stop: s, target: t) }
        }
        let size: PositionSize? = a.stopPrice.flatMap { s in
            guard let acct = parsedAccount, let rf = parsedRiskFraction else { return nil }
            return sizedPosition(account: acct, riskFraction: rf, symbol: idea.symbol, entry: idea.price, stop: s)
        }
        let planLadder: PartialLadder? = {
            guard let stop = a.stopPrice, let target = a.targetPrice else { return nil }
            return StockSagePartialLadder.levels(entry: idea.price, stop: stop, target: target, rungs: 3)
        }()
        let planChandelier: Double? = store.trailingStop[idea.symbol.uppercased()]?.level
        var plan = StockSageTradePlan.text(symbol: idea.symbol, market: idea.market, price: idea.price,
                                           advice: a, rewardRisk: rr, size: size, flags: riskFlags,
                                           ladder: planLadder, chandelierLevel: planChandelier)

        if let tickNote = StockSageTickSize.placeabilityNote(symbol: idea.symbol, entry: idea.price,
                                                             stop: a.stopPrice, target: a.targetPrice) {
            plan += "\n⚠ " + tickNote
        }

        if a.stopPrice != nil, size == nil {
            plan += "\nSize: enter account size to size this trade."
        }

        let (finRate, finDays) = StockSageExpectedValue.financingCostInputs(for: idea)
        if let stop = a.stopPrice, let target = a.targetPrice {
            let costs = StockSageNetEdge.defaultCosts(forSymbol: idea.symbol)
            if let ne = StockSageNetEdge.evaluate(
                entry: idea.price, stop: stop, target: target,
                spreadBps: costs.spreadBps, slippageBps: costs.slippageBps, takerFeeBps: costs.takerFeeBps,
                annualFinancingRate: finRate, holdDays: finDays) {

                let financingNote = StockSageExpectedValue.financingNoteSuffix(rate: finRate, days: finDays)

                let costLabel = StockSageNetEdge.costsDisplayLabel(forSymbol: idea.symbol,
                                                                   advDollar: store.liquidity[idea.symbol.uppercased()]?.avgDollarVolume)
                let optimismNote = StockSageNetEdge.costsOptimismSentence(forSymbol: idea.symbol,
                                                                          advDollar: store.liquidity[idea.symbol.uppercased()]?.avgDollarVolume)
                plan += String(format: "\nNet R:R (after %@ costs%@): %.1f:1 (gross %.1f:1)",
                               costLabel, financingNote, ne.netRR, ne.grossRR)
                if let optimismNote { plan += "\n  ⚠ " + optimismNote }

                if costs.perOrderMinimum > 0,
                   let acct = StockSageInput.positiveAmount(sizerAccount),
                   let rp = StockSageInput.percent(sizerRiskPct),
                   let ps = sizedPosition(account: acct, riskFraction: rp / 100, symbol: idea.symbol, entry: idea.price, stop: stop),
                   ps.shares > 0,
                   let neSized = StockSageNetEdge.evaluate(
                       entry: idea.price, stop: stop, target: target,
                       spreadBps: costs.spreadBps, slippageBps: costs.slippageBps,
                       takerFeeBps: costs.takerFeeBps,
                       annualFinancingRate: finRate, holdDays: finDays,
                       perOrderMinimum: costs.perOrderMinimum,
                       orderNotional: Double(ps.shares) * idea.price),
                   neSized.costPerShare > ne.costPerShare + 1e-9 {
                    let liftedBps = neSized.costPerShare / idea.price * 10_000
                    plan += String(format: "\n⚠ At your %d-share order, per-order broker minimums lift est. costs to ~%.0fbps — net R:R %.1f:1 at this size.",
                                   ps.shares, liftedBps, neSized.netRR)
                }
                if let be = ne.breakEvenWinRate {
                    plan += String(format: " — needs >%.1f%% win-rate net", be * 100)
                }
            }
        }

        if a.action == .buy || a.action == .strongBuy {

            if let gate = copyGate {
                plan += "\nPre-trade gate: \(gate.decision.rawValue)"
                let failLabels = gate.checks.filter { $0.level == .fail }.map(\.label)
                let warnLabels = gate.checks.filter { $0.level == .warn }.map(\.label)
                if !failLabels.isEmpty { plan += "\n  FAIL: " + failLabels.joined(separator: "; ") }
                if !warnLabels.isEmpty { plan += "\n  WARN: " + warnLabels.joined(separator: "; ") }
            } else {
                plan += "\nPre-trade gate: not evaluated — enter risk % to see the verdict."
            }
        }

        if let stop = a.stopPrice, let acct = parsedAccount, let ps = size {
            let gapSide: TradeSide = (a.action == .sell || a.action == .reduce) ? .short : .long

            let usdFactor = usdAmount(1, symbol: idea.symbol) ?? 1
            if let gap = StockSageGapRisk.scenario(side: gapSide, entry: idea.price, stop: stop,
                                                   shares: Double(ps.shares), gapPct: 0.20, accountEquity: acct / usdFactor) {
                plan += "\n⚠ " + gap.verdict
            }
        }

        let exportFX = fxRatesToUSD
        let exportHoldings = portfolio.positions.compactMap { p -> (symbol: String, value: Double)? in
            guard let rate = exportFX[conversionCurrencyForSymbol(p.symbol)] else { return nil }
            return (symbol: p.symbol,
                    value: holdingValue(p.symbol, perShare: currentPrice(p.symbol) ?? p.costBasis, shares: p.shares) * rate)
        }
        if !exportHoldings.isEmpty {
            let bookTotal = exportHoldings.reduce(0) { $0 + $1.value }
            let sizedNotional = size.map { StockSageCurrency.majorUnitValue(symbol: idea.symbol, rawValue: $0.notional) }
            let addValue = StockSageWhatIf.proposedAddValue(sizedNotional: sizedNotional, account: parsedAccount, bookTotal: bookTotal)
            let sectorImpact = StockSageWhatIf.addingHolding(symbol: idea.symbol, addedValue: addValue,
                                                             to: exportHoldings, classify: StockSageSector.sector)
            if sectorImpact.isWarning { plan += "\nBy sector — " + sectorImpact.note }
        }

        if store.isSampleData {
            plan = "⚠ SAMPLE DATA — illustrative prices, NOT live quotes. Re-price before any order.\n" + plan
        }

        if let asOf = idea.priceAsOf,
           StockSageScanChunking.utcDayKey(asOf) != StockSageScanChunking.utcDayKey(Date()) {
            plan = "⚠ PRICE NOT LIVE — as of \(asOf.formatted(.relative(presentation: .named))); re-price before any order.\n" + plan
        }

        if let held = StockSagePortfolio.holding(for: idea.symbol, in: portfolio.positions) {
            let pct = held.unrealizedPct(vs: idea.price)
            var line = "Held: \(numString(held.shares)) sh @ \(adaptivePrice(held.costBasis)) (avg cost)"
            if let pct {
                let up = pct >= 0
                line += " · \(up ? "+" : "")\(String(format: "%.1f", pct))% vs avg cost"
            }
            plan += "\n" + line
        }
        if let jh = StockSageJournal.history(for: idea.symbol, in: journal.trades) {
            let up = jh.totalR >= 0
            plan += "\n" + String(format: "Journal: %d closed on this name · realized %@%.1fR total%@",
                                   jh.count, up ? "+" : "", jh.totalR,
                                   jh.rDefinedCount != jh.count ? " (R defined on \(jh.rDefinedCount))" : "")
        }
        return plan
    }

    private func ideaDetailSheet(_ idea: StockSageIdea) -> some View {
        let a = idea.advice
        let snapshot = StockSageDecisionSnapshotBuilder.build(
            idea: idea,
            holds: velocityHolds,
            calibration: store.convictionCalibration,
            earnings: store.earnings,
            liquidity: store.liquidity,
            account: parsedAccount ?? 10_000,
            riskFraction: parsedRiskFraction ?? 0.01,
            regime: store.regime,
            fxRatesToUSD: sizingFXRates(for: [idea.symbol]))
        let detailVM = snapshot.detailViewModel
        let hasEarningsWarning = detailVM.hasEarningsWarning
        let hasFloorWarning = detailVM.hasFloorWarning

        let riskFlags = StockSageRiskFlags.flags(
            action: a.action, conviction: a.conviction, symbol: idea.symbol,
            earnings: store.earnings[idea.symbol.uppercased()],
            precheck: store.precheck[idea.symbol.uppercased()],
            regimeIsStale: store.regimeIsStale, hasRegime: store.regime != nil,
            liquidityTier: store.liquidity[idea.symbol.uppercased()]?.tier)

        return ScrollViewReader { proxy in
            ScrollView {
            VStack(alignment: .leading, spacing: IdeaSpace.section) {

                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(idea.symbol).font(.system(size: mvFont20, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        Text(idea.market).font(.caption).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(idea.symbol), \(idea.market)")
                    Spacer()
                    Text(a.action.rawValue)
                        .font(.system(size: mvFont12, weight: .bold)).foregroundStyle(actionTextColor(a.action))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(actionColor(a.action), in: Capsule())
                        .accessibilityLabel("Action: \(a.action.rawValue)")

                    sheetNavControls(idea)
                    Button { selectedIdea = nil } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: mvFont18)).foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain).help("Close (Esc)").accessibilityLabel("Close")
                    .keyboardShortcut(.cancelAction)
                }

                .id("sheetTopAnchor")

                if idea.spark.count >= 2 {
                    let trendWord = (idea.spark.last ?? 0) >= (idea.spark.first ?? 0) ? "up" : "down"

                    let overlayDomain: (lo: Double, hi: Double)? = {
                        guard let stop = idea.advice.stopPrice, let target = idea.advice.targetPrice else { return nil }
                        return SparkSeries.domain(idea.spark, extending: [stop, target, idea.price])
                    }()
                    Sparkline(values: idea.spark, domain: overlayDomain)
                        .stroke(sparkColor(idea.spark), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .frame(height: 64)
                        .overlay(tradePlanOverlay(idea, domain: overlayDomain))

                        .help(overlayDomain != nil
                              ? "Trade plan overlay: stop/target lines and the latest-close marker — see \u{201C}Stop & Target computed\u{201D} below."
                              : "")
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Price sparkline, trending \(trendWord), high \(adaptivePrice(idea.spark.max() ?? 0)), low \(adaptivePrice(idea.spark.min() ?? 0))")

                    let extreme = idea.recentExtreme ?? .neither
                    let extremeSpan = idea.recentExtremeSpan ?? idea.spark.count
                    if extreme != .neither {
                        Text(extreme == .atHigh ? "At \(extremeSpan)-day high" : "At \(extremeSpan)-day low")
                            .font(.system(size: fontChipLabel, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .help("Latest close is the highest/lowest of the last \(extremeSpan) daily closes — context, not a buy/sell signal.")

                            .accessibilityLabel(extreme == .atHigh ? "At the high of the last \(extremeSpan) days" : "At the low of the last \(extremeSpan) days")
                    }
                }

                signalBlocks(a.conviction, color: actionColor(a.action))

                    .help(store.convictionCalibration.map { cal in
                        cal.method == .identity
                        ? "Signal strength — a rules-based score; win-rate currently ASSUMED — conviction, capped at the conservative ~\(StockSageExpectedValue.assumedWinBandLabel) prior when the sample is too thin to validate out-of-sample, is used as the win probability (identity floor), not measured from outcomes."
                        : "Signal strength — a rules-based score; win-rate \(cal.method == .platt ? "fitted" : "measured") from \(cal.sampleSize) realized trades."
                    } ?? "Signal strength — a rules-based score, not a probability. Estimated win-rate range ~\(StockSageExpectedValue.assumedWinBandLabel), not a forecast.")
                Text("Signal strength \(Int(a.conviction * 100)) · \(a.regime.rawValue)")
                    .font(.caption).foregroundStyle(.secondary)

                Text("How many rules agree — NOT a win probability.")
                    .font(.system(size: mvFont9)).foregroundStyle(.secondary)

                if !riskFlags.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: IdeaSpace.chipGap) { ForEach(riskFlags) { riskChip($0) } }
                    }
                }

                if a.action == .buy || a.action == .strongBuy {

                    if hasEarningsWarning,
                       let ep = store.earnings[idea.symbol.uppercased()], ep.isWarning {
                        earningsWarningRow(ep)
                    }

                    let gateInputs = tradeGateInputs(for: idea)

                    if let gate = tradeGateVerdict(for: idea, inputs: gateInputs) {
                        tradeGateView(gate)
                    } else {
                        Text("Pre-trade gate: enter risk % to see the verdict.")
                            .font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }

                    positionSizerPanel(idea)

                }

                if !(a.action == .buy || a.action == .strongBuy) { positionSizerPanel(idea) }

                if let held = StockSagePortfolio.holding(for: idea.symbol, in: portfolio.positions) {
                    let pct = held.unrealizedPct(vs: idea.price)
                    HStack(spacing: 4) {
                        Text("Held: \(numString(held.shares)) sh @ \(adaptivePrice(held.costBasis)) (avg cost)")
                            .font(.system(size: mvFont9)).foregroundStyle(.secondary)
                        if let pct {
                            let up = pct >= 0
                            Text("· \(up ? "+" : "")\(String(format: "%.1f", pct))% vs avg cost")
                                .font(.system(size: mvFont9)).foregroundStyle(up ? DS.Palette.successSoft : DS.Palette.dangerSoft)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                }

                if let jh = StockSageJournal.history(for: idea.symbol, in: journal.trades) {
                    let up = jh.totalR >= 0
                    Text(String(format: "Journal: %d closed on this name · realized %@%.1fR total%@",
                                jh.count, up ? "+" : "", jh.totalR,
                                jh.rDefinedCount != jh.count ? " (R defined on \(jh.rDefinedCount))" : ""))
                        .font(.system(size: mvFont9))
                        .foregroundStyle(up ? DS.Palette.successSoft : DS.Palette.dangerSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 14) {
                    ideaMetric("Price", adaptivePrice(idea.price))
                    if let s = a.stopPrice {

                        if idea.price > 0 {
                            let stopDistPct = (s / idea.price - 1) * 100
                            ideaMetric("Stop", "\(adaptivePrice(s)) (\(String(format: "%+.1f%%", stopDistPct)) to stop)", color: DS.Palette.dangerSoft)
                        } else {
                            ideaMetric("Stop", adaptivePrice(s), color: DS.Palette.dangerSoft)
                        }
                    }
                    if let t = a.targetPrice { ideaMetric("Target", adaptivePrice(t), color: DS.Palette.successSoft) }

                    if a.suggestedWeight > 0 {
                        ideaMetric("Base size", String(format: "%.1f%%", a.suggestedWeight * 100), color: DS.Palette.accent)
                            .help(Self.sizeMetricHelp)
                    }

                    Spacer(minLength: 0)
                }

                if a.suggestedWeight > 0, store.regime != nil {
                    Text(store.regimeIsStale
                         ? "Regime size uses a STALE regime read — re-gauge the regime for a current number."
                         : "Regime size = base × the regime's risk bias — a gauge, not a forecast; green = a de-risking cut.")
                        .font(.caption2)
                        .foregroundStyle(store.regimeIsStale ? DS.Palette.warningSoft : .secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                sizingBrakeWaterfall(idea)
                if let stop = a.stopPrice, let target = a.targetPrice,
                   let rr = StockSageRewardRisk.assess(entry: idea.price, stop: stop, target: target) {
                    let c = rr.quality == .strong ? DS.Palette.successSoft
                          : (rr.quality == .poor ? DS.Palette.warningSoft : DS.Palette.textSecondary)
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "scalemass.fill").font(.system(size: mvFont11)).foregroundStyle(c)
                        Text(rr.note).font(.caption2).foregroundStyle(c).fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let generatedAt = idea.generatedAt {
                    let staleAsOf = Self.staleAsOfPrice(idea.priceAsOf, now: Date())
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "clock.badge.exclamationmark").font(.system(size: mvFont11)).foregroundStyle(.secondary)
                        Text(staleAsOf.map { "Price as of \($0.formatted(.relative(presentation: .named))) — not live." }
                             ?? (a.stopPrice != nil && a.targetPrice != nil
                                ? "Stop & Target computed at \(generatedAt.formatted(.relative(presentation: .named))) — recalculate before entry."
                                : "Analyzed \(generatedAt.formatted(.relative(presentation: .named))).")
                        )
                            .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let mtf = store.multiTimeframe[idea.symbol.uppercased()] {
                    HStack(spacing: DS.Space.sm) {
                        Image(systemName: mtf.aligned ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                            .font(.system(size: mvFont12)).foregroundStyle(mtf.aligned ? DS.Palette.successSoft : DS.Palette.warningSoft)
                        Text("Daily \(mtf.daily.rawValue) · Weekly \(mtf.weekly.rawValue)")
                            .font(.caption).foregroundStyle(.white)
                        Spacer()
                    }
                    Text(mtf.note).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else if ToolPolicy.isExternalAllowed
                           && !ProcessInfo.processInfo.arguments.contains("--qa")
                           && !mtfFetchCompleted.contains(idea.symbol.uppercased()) {

                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small).tint(DS.Palette.accent)
                        Text("Checking the weekly timeframe…").font(.caption2).foregroundStyle(.secondary)
                    }
                } else {

                    Text("Weekly timeframe unavailable.").font(.caption2).foregroundStyle(.secondary)
                }

                if !a.rationale.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Why").font(.system(size: fontSectionHeader, weight: .semibold)).foregroundStyle(.white)
                        ForEach(Array(a.rationale.enumerated()), id: \.offset) { _, reason in
                            HStack(alignment: .top, spacing: 6) {

                                Image(systemName: "circle.fill").font(.system(size: 4)).foregroundStyle(.secondary).padding(.top, 6)
                                    .accessibilityHidden(true)
                                Text(reason).font(.caption).foregroundStyle(DS.Palette.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Why: \(a.rationale.joined(separator: ". "))")
                }

                if (a.stopPrice != nil && a.targetPrice != nil) || store.backtestSymbol == idea.symbol {
                    Divider().opacity(0.2)
                    Text("Evidence").font(.system(size: fontSectionHeader, weight: .semibold)).foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                }
                if let stop = a.stopPrice, let target = a.targetPrice {
                    let costs = StockSageNetEdge.defaultCosts(forSymbol: idea.symbol)

                    let (finRate, finDays) = StockSageExpectedValue.financingCostInputs(for: idea)
                    if let ne = StockSageNetEdge.evaluate(
                        entry: idea.price, stop: stop, target: target,
                        spreadBps: costs.spreadBps, slippageBps: costs.slippageBps, takerFeeBps: costs.takerFeeBps,
                        annualFinancingRate: finRate, holdDays: finDays,
                        winProb: StockSageExpectedValue.ev(conviction: a.conviction, entry: idea.price, stop: stop, target: target, calibration: store.convictionCalibration)?.winProbEstimate) {
                        let c = ne.costErodesEdge ? DS.Palette.warningSoft : DS.Palette.textSecondary

                        let financingNote = StockSageExpectedValue.financingNoteSuffix(rate: finRate, days: finDays)

                        let costLabel = StockSageNetEdge.costsDisplayLabel(forSymbol: idea.symbol, advDollar: store.liquidity[idea.symbol.uppercased()]?.avgDollarVolume)

                        let costNote = StockSageNetEdge.costsDisplayNote(forSymbol: idea.symbol, advDollar: store.liquidity[idea.symbol.uppercased()]?.avgDollarVolume)
                        let pre = "After \(costLabel) costs\(financingNote): "
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "scissors").font(.system(size: mvFont11)).foregroundStyle(c)

                            (ne.netRR > 0
                                ? grossToNetText(
                                    prefix: pre + "R:R ", grossLabel: String(format: "%.1f:1 (gross)", ne.grossRR),
                                    netLabel: String(format: "%.1f:1 (net)", ne.netRR),
                                    suffix: ". \(ne.verdict)\(costNote)", font: .caption2, color: c)
                                : Text(pre + ne.verdict + costNote).font(.caption2).foregroundStyle(c))
                                .fixedSize(horizontal: false, vertical: true)
                                .help("Nets an asset-class round-trip spread+slippage estimate (crypto widest, FX/large-cap tightest) — and, for a short, the overnight borrow/margin cost of holding the expected duration — out of the reward:risk. Your real costs differ — wide-margin trades barely notice; thin scalps can lose the whole edge.")
                        }
                    }
                }
                if let stop = a.stopPrice, let target = a.targetPrice,
                   let ev = StockSageExpectedValue.ev(conviction: a.conviction, entry: idea.price, stop: stop, target: target, calibration: store.convictionCalibration) {

                    HStack(spacing: 6) {
                        calibrationChip
                    }

                    if let stop = a.stopPrice, let target = a.targetPrice {
                        let costs = StockSageNetEdge.defaultCosts(forSymbol: idea.symbol)
                        let (finRate, finDays) = StockSageExpectedValue.financingCostInputs(for: idea)
                        if let ne = StockSageNetEdge.evaluate(
                            entry: idea.price, stop: stop, target: target,
                            spreadBps: costs.spreadBps, slippageBps: costs.slippageBps, takerFeeBps: costs.takerFeeBps,
                            annualFinancingRate: finRate, holdDays: finDays,
                            winProb: ev.winProbEstimate),
                           let netR = ne.netExpectancyR {
                            let financingNote = StockSageExpectedValue.financingNoteSuffix(rate: finRate, days: finDays)

                            let costLabel = StockSageNetEdge.costsDisplayLabel(forSymbol: idea.symbol, advDollar: store.liquidity[idea.symbol.uppercased()]?.avgDollarVolume)
                            let deductionLabel = "Round-trip costs (\(costLabel))\(financingNote)"
                            let netColor = netR < 0 ? DS.Palette.dangerSoft : DS.Palette.successSoft

                            let grossLabel = String(format: "Gross expectancy (~%.0f%% est. win × %.1f:1)",
                                                     ev.winProbEstimate * 100, ev.rewardR)

                            let f2MinNote: String? = {
                                guard costs.perOrderMinimum > 0,
                                      let acct = StockSageInput.positiveAmount(sizerAccount),
                                      let rp = StockSageInput.percent(sizerRiskPct),
                                      let ps = sizedPosition(account: acct, riskFraction: rp / 100, symbol: idea.symbol, entry: idea.price, stop: stop),
                                      ps.shares > 0,
                                      let neSized = StockSageNetEdge.evaluate(
                                          entry: idea.price, stop: stop, target: target,
                                          spreadBps: costs.spreadBps, slippageBps: costs.slippageBps,
                                          takerFeeBps: costs.takerFeeBps,
                                          annualFinancingRate: finRate, holdDays: finDays,
                                          winProb: ev.winProbEstimate,
                                          perOrderMinimum: costs.perOrderMinimum,
                                          orderNotional: Double(ps.shares) * idea.price),
                                      neSized.costPerShare > ne.costPerShare + 1e-9 else { return nil }
                                let liftedBps = neSized.costPerShare / idea.price * 10_000
                                return String(format: "At your %d-share order, per-order broker minimums lift est. costs to ~%.0fbps — net R:R %.1f:1 at this size.",
                                              ps.shares, liftedBps, neSized.netRR)
                            }()
                            VStack(alignment: .leading, spacing: 3) {
                                ledgerRow(grossLabel, String(format: "%+.2fR", ev.evR), color: .white)
                                    .help(StockSageExpectedValue.caveat)
                                ledgerRow(deductionLabel, String(format: "−%.2fR", ev.evR - netR), color: DS.Palette.textSecondary)
                                ledgerRow("Net expectancy", String(format: "%+.2fR", netR), color: netColor)

                                let cryptoOptimismSentence = StockSageNetEdge.costsOptimismSentence(forSymbol: idea.symbol, advDollar: store.liquidity[idea.symbol.uppercased()]?.avgDollarVolume)
                                if let cryptoOptimismSentence {
                                    Text(cryptoOptimismSentence)
                                        .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                if let f2MinNote {
                                    Text(f2MinNote)
                                        .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(.top, 2)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(String(format: "Gross expectancy %+.2fR (~%.0f%% estimated win rate times %.1f to 1 reward to risk), minus %@, net expectancy %+.2fR",
                                                       ev.evR, ev.winProbEstimate * 100, ev.rewardR, deductionLabel, netR)
                                                + (f2MinNote.map { ". " + $0 } ?? ""))
                        }
                    }
                }
                whyThisRankSection(idea)
                if let vel = StockSageExpectedValue.velocity(for: idea, holds: velocityHolds, calibration: store.convictionCalibration) {

                    let netVel = StockSageExpectedValue.netVelocity(for: idea, holds: velocityHolds, calibration: store.convictionCalibration)
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "gauge.with.dots.needle.67percent").font(.system(size: mvFont11)).foregroundStyle(.secondary)

                        (netVel != nil
                            ? grossToNetText(
                                prefix: "≈ ", grossLabel: String(format: "%+.3fR/day (gross)", vel),
                                netLabel: String(format: "%+.3fR/day (net)", netVel!),
                                suffix: " after est. costs (EV ÷ typical hold) — estimate.", font: .caption2, color: .secondary)
                            : Text(String(format: "≈ %+.3fR/day gross (EV ÷ typical hold) — faster turnover compounds faster. An estimate.", vel))
                                .font(.caption2).foregroundStyle(.secondary))
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    let vFloorFlag = StockSageExpectedValue.netCostFloorFlag(for: idea, holds: velocityHolds, calibration: store.convictionCalibration)
                    if hasFloorWarning && vFloorFlag.isDeranked {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "exclamationmark.circle").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.warningSoft)
                            Text(vFloorFlag.badge + String(format: " — net EV/day after est. costs is under %.3fR/day; de-ranked on the velocity board.", StockSageExpectedValue.minNetEVPerDayFloor))
                                .font(.caption2).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                        }
                        .help(String(format: "Net EV/day after est. costs is under %.3fR/day — de-ranked on the velocity board. See the net-cost breakdown above.", StockSageExpectedValue.minNetEVPerDayFloor))
                    }
                }

                Color.clear.frame(height: 0).id("backtestAnchor").padding(.top, -DS.Space.sm)
                if store.backtestSymbol == idea.symbol { backtestPanel }

                let hasExitPlanContent: Bool = {
                    if a.stopPrice != nil && a.targetPrice != nil { return true }
                    if store.trailingStop[idea.symbol.uppercased()] != nil { return true }
                    return false
                }()
                if hasExitPlanContent {
                    Divider().opacity(0.2)
                    Text("Exit plan").font(.system(size: fontSectionHeader, weight: .semibold)).foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                }

                if let stop = a.stopPrice, let target = a.targetPrice,
                   let ladder = StockSagePartialLadder.levels(entry: idea.price, stop: stop, target: target, rungs: 3) {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "stairs").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.textSecondary)
                        VStack(alignment: .leading, spacing: 4) {

                            HStack(spacing: 8) {
                                Text("Scale-out (⅓ each) — blended +\(String(format: "%.1f", ladder.blendedExitR))R. Banks gains + cuts variance vs all-at-target; assumes each level fills.")
                                    .font(.caption2).foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)

                                let allArmed: Bool = ladder.rungs.allSatisfy { rung in
                                    let d: PriceAlert.Direction = rung.price > idea.price ? .above : .below
                                    return store.priceAlerts.contains(where: {
                                        $0.isArmed && $0.symbol == idea.symbol.uppercased()
                                        && $0.target == rung.price && $0.direction == d
                                    })
                                }
                                Button {
                                    for rung in ladder.rungs {
                                        let d: PriceAlert.Direction = rung.price > idea.price ? .above : .below
                                        store.addPriceAlert(symbol: idea.symbol, target: rung.price, direction: d)
                                    }
                                } label: {
                                    Text("Arm all 3").font(.system(size: mvFont10, weight: .medium))
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(allArmed ? DS.Palette.accent : DS.Palette.textSecondary)
                                .disabled(allArmed)
                                .help(allArmed
                                      ? "All 3 scale-out price alerts are already armed."
                                      : "Arm price alerts at all 3 scale-out rungs in one tap — same direction rule as the per-rung bells.")
                                .accessibilityLabel(allArmed
                                                    ? "All 3 scale-out price alerts already armed"
                                                    : "Arm all 3 scale-out price alerts")
                            }
                            ForEach(ladder.rungs.indices, id: \.self) { i in
                                let rung = ladder.rungs[i]
                                let dir: PriceAlert.Direction = rung.price > idea.price ? .above : .below

                                let alreadyArmed = store.priceAlerts.contains(where: {
                                    $0.isArmed && $0.symbol == idea.symbol.uppercased()
                                    && $0.target == rung.price && $0.direction == dir
                                })
                                HStack(spacing: 6) {
                                    Text("\(adaptivePrice(rung.price)) (+\(String(format: "%.1f", rung.rMultiple))R)")
                                        .font(.caption2).foregroundStyle(DS.Palette.textSecondary)
                                    Spacer()
                                    Button {

                                        store.addPriceAlert(symbol: idea.symbol, target: rung.price, direction: dir)
                                    } label: {
                                        Image(systemName: alreadyArmed ? "bell.fill" : "bell.badge")
                                            .font(.system(size: mvFont11))
                                            .foregroundStyle(alreadyArmed ? DS.Palette.accent : .secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(alreadyArmed)

                                    .help(alreadyArmed
                                          ? "Price alert already armed at \(adaptivePrice(rung.price))"
                                          : "Alert at \(adaptivePrice(rung.price)) (+\(String(format: "%.1f", rung.rMultiple))R rung)")
                                    .accessibilityLabel(alreadyArmed
                                                        ? "Price alert already armed at \(adaptivePrice(rung.price))"
                                                        : "Set price alert at \(adaptivePrice(rung.price))")
                                }
                            }
                        }
                    }
                }

                if let ts = store.trailingStop[idea.symbol.uppercased()] {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "arrow.up.forward.circle").font(.system(size: mvFont11)).foregroundStyle(.secondary)
                        Text("Chandelier exit ~\(adaptivePrice(ts.level)) (highest high − \(String(format: "%.0f", ts.multiple))×ATR, \(String(format: "%.0f", ts.distancePct))% below) — a STARTING trailing level; move it up as new highs print, never down. An exit rule, not a target.")
                            .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }

                let clusterResult: (check: ClusterCheck, skipped: Int)? = {
                    guard a.action == .buy || a.action == .strongBuy else { return nil }
                    let candDated = store.precheckDatedReturns[idea.symbol.uppercased()] ?? []
                    let heldDated = portfolio.positions.compactMap { p -> (symbol: String, returns: [(date: Date, ret: Double)])? in
                        guard let dr = store.precheckDatedReturns[p.symbol.uppercased()], !dr.isEmpty else { return nil }
                        return (p.symbol, dr)
                    }
                    return StockSageClusterCheck.checkDated(
                        candidate: idea.symbol, candidateReturns: candDated, holdings: heldDated)
                }()

                let hasContextContent: Bool = {
                    let sym = idea.symbol.uppercased()
                    if a.action != .buy && a.action != .strongBuy,
                       let ep = store.earnings[sym], ep.isWarning { return true }
                    if StockSageGlossary.assetClassRiskNote(for: idea.symbol) != nil { return true }
                    if let pc = store.precheck[sym], pc.verdict != .noHoldings { return true }
                    if !portfolio.positions.isEmpty { return true }
                    if clusterResult != nil { return true }
                    if store.liquidity[sym] != nil { return true }
                    if store.seasonality[sym] != nil { return true }
                    return false
                }()
                if hasContextContent {
                    Divider().opacity(0.2)
                    Text("Context").font(.system(size: fontSectionHeader, weight: .semibold)).foregroundStyle(.white)
                        .accessibilityAddTraits(.isHeader)
                }

                if a.action != .buy && a.action != .strongBuy {
                    if let ep = store.earnings[idea.symbol.uppercased()], ep.isWarning {
                        earningsWarningRow(ep)
                    }
                }

                if let note = StockSageGlossary.assetClassRiskNote(for: idea.symbol) {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.circle.fill").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.warningSoft)
                        Text(note).font(.caption2).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let pc = store.precheck[idea.symbol.uppercased()], pc.verdict != .noHoldings {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: pc.isWarning ? "exclamationmark.triangle.fill"
                              : (pc.verdict == .diversifying ? "checkmark.seal.fill" : "circle.grid.2x2.fill"))
                            .font(.system(size: mvFont11))
                            .foregroundStyle(pc.isWarning ? DS.Palette.danger
                                             : (pc.verdict == .diversifying ? DS.Palette.successSoft : DS.Palette.textSecondary))
                        Text(pc.note).font(.caption2)
                            .foregroundStyle(pc.isWarning ? DS.Palette.dangerSoft : .secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                let whatIfFX = fxRatesToUSD
                let whatIfHoldings = portfolio.positions.compactMap { p -> (symbol: String, value: Double)? in
                    guard let rate = whatIfFX[conversionCurrencyForSymbol(p.symbol)] else { return nil }
                    return (symbol: p.symbol,
                            value: holdingValue(p.symbol, perShare: currentPrice(p.symbol) ?? p.costBasis, shares: p.shares) * rate)
                }
                if !whatIfHoldings.isEmpty {
                    let bookTotal = whatIfHoldings.reduce(0) { $0 + $1.value }
                    let sizedNotional: Double? = {
                        if let stop = a.stopPrice, let acct = parsedAccount, let rf = parsedRiskFraction,
                           let ps = sizedPosition(account: acct, riskFraction: rf, symbol: idea.symbol, entry: idea.price, stop: stop) {

                            return StockSageCurrency.majorUnitValue(symbol: idea.symbol, rawValue: ps.notional)
                        }
                        return nil
                    }()

                    let addValue = StockSageWhatIf.proposedAddValue(
                        sizedNotional: sizedNotional, account: parsedAccount, bookTotal: bookTotal)
                    let impact = StockSageWhatIf.addingHolding(symbol: idea.symbol, addedValue: addValue, to: whatIfHoldings)
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: impact.isWarning ? "exclamationmark.triangle.fill" : "chart.pie.fill")
                            .font(.system(size: mvFont11)).foregroundStyle(impact.isWarning ? DS.Palette.danger : .secondary)
                        Text(impact.note).font(.caption2)
                            .foregroundStyle(impact.isWarning ? DS.Palette.dangerSoft : .secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    let sectorImpact = StockSageWhatIf.addingHolding(symbol: idea.symbol, addedValue: addValue,
                                                                     to: whatIfHoldings, classify: StockSageSector.sector)
                    if sectorImpact.isWarning {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: mvFont11)).foregroundStyle(DS.Palette.danger)
                            Text("By sector — " + sectorImpact.note).font(.caption2)
                                .foregroundStyle(DS.Palette.dangerSoft).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                if a.action == .buy || a.action == .strongBuy {
                    let heldDated = portfolio.positions.compactMap { p -> (symbol: String, returns: [(date: Date, ret: Double)])? in
                        guard let dr = store.precheckDatedReturns[p.symbol.uppercased()], !dr.isEmpty else { return nil }
                        return (p.symbol, dr)
                    }
                    let missingSeries = portfolio.positions.count - heldDated.count
                    if let (cc, overlapSkipped) = clusterResult {

                        let uncheckedCount = missingSeries + overlapSkipped
                        let checkedCount = heldDated.count - overlapSkipped
                        let cColor = cc.isConcentrating ? DS.Palette.warningSoft : DS.Palette.textSecondary
                        let cIcon = cc.isConcentrating ? "exclamationmark.triangle.fill" : "checkmark.shield.fill"
                        let note: String = {
                            if !cc.isConcentrating && uncheckedCount > 0 {
                                return cc.note + " (among \(checkedCount) holdings with overlapping daily history — \(uncheckedCount) could not be checked)"
                            }
                            return cc.note
                        }()
                        if cc.isConcentrating || uncheckedCount == 0 {
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: cIcon).font(.system(size: mvFont11)).foregroundStyle(cColor)
                                Text(note).font(.caption2).foregroundStyle(cColor).fixedSize(horizontal: false, vertical: true)
                            }
                        } else {

                            Text(note).font(.caption2).foregroundStyle(DS.Palette.textSecondary).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                if let liq = store.liquidity[idea.symbol.uppercased()] {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: liq.tier == .thin ? "drop.triangle.fill" : "drop.fill")
                            .font(.system(size: mvFont11))
                            .foregroundStyle(liq.tier == .thin ? DS.Palette.warningSoft : .secondary)
                        Text(liq.note).font(.caption2)
                            .foregroundStyle(liq.tier == .thin ? DS.Palette.warningSoft : .secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if let s = store.seasonality[idea.symbol.uppercased()] {

                    let m = StockSageSeasonality.currentMonth()
                    if let stat = StockSageSeasonality.stat(s, month: m), stat.samples > 0 {

                        let tiltFires = StockSageExpectedValue.seasonalityTiltFires(stat)
                            && idea.advice.action != .hold && idea.advice.action != .avoid
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "calendar").font(.system(size: mvFont11)).foregroundStyle(.secondary)
                            Text(stat.note(monthName: DateFormatter().monthSymbols[m - 1])
                                 + (tiltFires ? " With the seasonal tilt on, this month stat nudges this name's EV-board rank (capped ±0.03; sign flips for sell ideas)." : ""))
                                .font(.caption2)
                                .foregroundStyle(stat.isReliable ? .secondary : DS.Palette.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                Color.clear.frame(height: DS.Space.sm)
            }
            .padding(DS.Space.xl)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity)
            }

            .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                Divider()
                VStack(spacing: 6) {

                    HStack(spacing: DS.Space.sm) {
                        if isLoggableIdea(a.action) {
                            Button { prefillTradeFromIdea(idea) } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "square.and.pencil").font(.system(size: mvFont11, weight: .semibold))

                                    Text("Log trade").font(.system(size: mvFont11_5, weight: .semibold))
                                        .lineLimit(1).fixedSize()
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 11).padding(.vertical, 6)
                                .background(DS.Palette.accent.opacity(0.9), in: Capsule())
                            }
                            .buttonStyle(LuxPressStyle())
                            .help("Prefill the trade journal with this idea's direction, entry, stop and target")
                        }

                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(fullPlanText(for: idea), forType: .string)
                            planCopied = true
                            Task { try? await Task.sleep(for: .seconds(2)); planCopied = false }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: planCopied ? "checkmark" : "doc.on.clipboard")
                                    .font(.system(size: mvFont11, weight: .semibold))
                                    .contentTransition(.symbolEffect(.replace))

                                Text(planCopied ? "Copied" : "Copy plan")
                                    .font(.system(size: mvFont11_5, weight: .semibold))
                                    .frame(minWidth: 58, alignment: .leading)
                                    .lineLimit(1).fixedSize()
                                    .contentTransition(.opacity)
                            }
                            .foregroundStyle(.white).padding(.horizontal, 11).padding(.vertical, 6)
                            .background(Color.white.opacity(0.10), in: Capsule())
                            .overlay(Capsule().stroke(DS.Palette.surfaceStroke, lineWidth: 1))
                        }
                        .buttonStyle(LuxPressStyle())
                        .help("Copy a clean text trade plan (entry/stop/target/R:R/size/flags/scale-out) to the clipboard. Blocked setups are auto-skipped and exported as gate-status only.")

                        Button { Task { await store.runBacktest(symbol: idea.symbol) } } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "clock.arrow.circlepath").font(.system(size: mvFont11, weight: .semibold))
                                Text("Backtest 5y").font(.system(size: mvFont11_5, weight: .semibold))
                                    .lineLimit(1).fixedSize()
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 11).padding(.vertical, 6)
                            .background(Color.white.opacity(0.10), in: Capsule())
                            .overlay(Capsule().stroke(DS.Palette.surfaceStroke, lineWidth: 1))
                        }
                        .buttonStyle(LuxPressStyle()).disabled(store.isBacktesting)
                        .help("Run a 5-year backtest of the advisor's rules on this symbol — results appear in the Evidence section")

                        Spacer(minLength: 0)

                        if a.action == .buy || a.action == .strongBuy {
                            let gateInputs = tradeGateInputs(for: idea)

                            if let chipGate = tradeGateVerdict(for: idea, inputs: gateInputs) {
                                let chipColor: Color = chipGate.decision == .clear ? DS.Palette.successSoft
                                    : (chipGate.decision == .caution ? DS.Palette.warningSoft : DS.Palette.dangerSoft)
                                let chipIcon = chipGate.decision == .clear ? "checkmark.shield.fill"
                                    : (chipGate.decision == .caution ? "exclamationmark.triangle.fill" : "xmark.shield.fill")

                                let chipCompact = chipGate.decision == .clear ? "Clear"
                                    : (chipGate.decision == .caution ? "Caution" : "Blocked")

                                Label(chipCompact, systemImage: chipIcon)
                                    .font(.system(size: mvFont9, weight: .semibold))
                                    .foregroundStyle(chipColor)
                                    .lineLimit(1)
                                    .layoutPriority(1)
                                    .help("\(chipGate.decision.rawValue) — \(chipGate.caveat)")
                                    .accessibilityLabel("Pre-trade gate: \(chipGate.decision.rawValue)")
                            } else {
                                Label("Set risk %", systemImage: "questionmark.circle")
                                    .font(.system(size: mvFont9, weight: .semibold))
                                    .foregroundStyle(DS.Palette.textSecondary)
                                    .lineLimit(1)
                                    .layoutPriority(1)
                                    .help("Enter risk % to see the pre-trade gate verdict.")
                                    .accessibilityLabel("Pre-trade gate: risk percent not set")
                            }
                        }
                    }

                    Text(a.caveat).font(.system(size: mvFont9)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, DS.Space.xl)
                .padding(.vertical, DS.Space.sm)
                .frame(maxWidth: 680)
                .frame(maxWidth: .infinity)
                .background(
                    ZStack {
                        DS.Palette.codeSurface
                        DS.Bezel.shellFill
                    }
                )
            }
        }

        .onChange(of: store.backtestSymbol) { _, sym in
            guard sym == idea.symbol else { return }
            withAnimation(.easeOut(duration: 0.35)) {
                proxy.scrollTo("backtestAnchor", anchor: .top)
            }
        }

        .onChange(of: idea.id) { _, _ in
            proxy.scrollTo("sheetTopAnchor", anchor: .top)
        }
        }
        .frame(minWidth: 440, maxWidth: 680, minHeight: 480)
        .background(
            ZStack {
                DS.Palette.codeSurface
                RoundedRectangle(cornerRadius: DS.Radius.modal, style: .continuous)
                    .fill(DS.Bezel.shellFill)
                RoundedRectangle(cornerRadius: DS.Radius.modal, style: .continuous)
                    .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: DS.Radius.modal, style: .continuous)
                .stroke(DS.Palette.surfaceStroke, lineWidth: 1)
        )
        .task(id: idea.symbol) {
            guard !ProcessInfo.processInfo.arguments.contains("--qa") else { return }

            mtfFetchCompleted.remove(idea.symbol.uppercased())

            if let last = lastSheetSymbol, last != idea.symbol {
                try? await Task.sleep(for: .milliseconds(300))
            }

            guard !Task.isCancelled, selectedIdea != nil else { return }

            lastSheetSymbol = idea.symbol
            await store.refreshMultiTimeframe(symbol: idea.symbol)

            guard !Task.isCancelled else { return }
            mtfFetchCompleted.insert(idea.symbol.uppercased())

            await store.refreshPrecheck(symbol: idea.symbol)
            guard !Task.isCancelled else { return }
            await store.refreshEarnings(symbol: idea.symbol)
            guard !Task.isCancelled else { return }
            await store.refreshSeasonality(symbol: idea.symbol)
            guard !Task.isCancelled else { return }
            await store.refreshLiquidity(symbol: idea.symbol)
            guard !Task.isCancelled else { return }
            await store.refreshTrailingStop(symbol: idea.symbol)
        }
    }

    private func stepSheet(_ delta: Int, from id: String) {

        guard let cur = selectedIdea else { return }
        let ideas = displayedIdeas
        guard let j = SheetCandidateNavigation.neighborIndex(ids: ideas.map(\.id), currentID: cur.id, delta: delta) else { return }
        selectedIdea = ideas[j]
    }

    @ViewBuilder private func sheetNavControls(_ idea: StockSageIdea) -> some View {
        let ids = displayedIdeas.map(\.id)
        HStack(spacing: 4) {
            Button { stepSheet(-1, from: idea.id) } label: {
                Image(systemName: "chevron.up").font(.system(size: mvFont12, weight: .semibold)).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .disabled(SheetCandidateNavigation.neighborIndex(ids: ids, currentID: idea.id, delta: -1) == nil)
            .help("Previous idea (⌥⌘↑)")
            .accessibilityLabel("Previous idea")

            .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            if let label = SheetCandidateNavigation.positionLabel(ids: ids, currentID: idea.id) {
                Text(label)
                    .font(.system(size: mvFont10, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Idea \(label), board order")
            }
            Button { stepSheet(+1, from: idea.id) } label: {
                Image(systemName: "chevron.down").font(.system(size: mvFont12, weight: .semibold)).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .disabled(SheetCandidateNavigation.neighborIndex(ids: ids, currentID: idea.id, delta: +1) == nil)
            .help("Next idea (⌥⌘↓)")
            .accessibilityLabel("Next idea")
            .keyboardShortcut(.downArrow, modifiers: [.command, .option])
        }
    }

    private func grossToNetText(prefix: String, grossLabel: String, netLabel: String, suffix: String,
                                 font: Font, color: Color) -> Text {
        let a: Text = Text(prefix).font(font).foregroundStyle(color)
        let b: Text = Text(grossLabel).font(font).foregroundStyle(color.opacity(0.7))
        let c: Text = Text(" → ").font(font).foregroundStyle(color)
        let d: Text = Text(netLabel).font(font).foregroundStyle(color)
        let e: Text = Text(suffix).font(font).foregroundStyle(color)
        return a + b + c + d + e
    }

    private func ledgerRow(_ label: String, _ value: String, color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label).font(.caption2).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Text(value).font(.system(size: mvFont11, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
        }
    }

    private func ideaMetric(_ label: String, _ value: String, color: Color = .white,
                            sub: String? = nil, subColor: Color = DS.Palette.successSoft) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(sub != nil ? label.uppercased() : label)
                .font(.system(size: sub != nil ? mvFont8 : mvFont9, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let sub {
                Text(value).font(.system(size: mvFont14, weight: .bold, design: .rounded))
                    .foregroundStyle(.white).lineLimit(1)
                Text(sub).font(.system(size: mvFont8)).foregroundStyle(subColor).lineLimit(1)
            } else {
                Text(value).font(.system(size: mvFont12_5, weight: .semibold, design: .rounded))
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(sub != nil ? "\(label) \(value) \(sub!)" : "\(label) \(value)")
    }

    private func convictionMeter(_ value: Double, color: Color) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.08)).frame(height: 5)
                Capsule().fill(color)
                    .frame(width: max(4, geo.size.width * min(max(value, 0), 1)), height: 5)
            }
        }
        .frame(height: 5)
        .accessibilityElement(children: .ignore)
        .accessibilityValue("\(Int(min(max(value, 0), 1) * 100)) percent")
    }

    static func signalBlockCount(_ value: Double) -> Int {
        let v = min(max(value, 0), 1)
        return Int((v * 5).rounded())
    }

    static func cardIsStale(generatedAt: Date?, now: Date, priceAsOf: Date? = nil) -> Bool {
        let analysisStale: Bool = {
            guard let generatedAt else { return false }
            return now.timeIntervalSince(generatedAt) > 4 * 3600
        }()
        let priceStale: Bool = {
            guard let priceAsOf else { return false }
            return StockSageScanChunking.utcDayKey(priceAsOf) != StockSageScanChunking.utcDayKey(now)
        }()
        return analysisStale || priceStale
    }

    static func staleAsOfPrice(_ priceAsOf: Date?, now: Date) -> Date? {
        guard let priceAsOf, StockSageScanChunking.utcDayKey(priceAsOf) != StockSageScanChunking.utcDayKey(now)
        else { return nil }
        return priceAsOf
    }

    static func sourceTagLabel(isSampleData: Bool, loadedFromCache: Bool, priceAsOf: Date?, now: Date) -> String? {
        if isSampleData { return "sample" }
        if loadedFromCache { return "cached" }
        guard let priceAsOf else { return nil }
        let secs = now.timeIntervalSince(priceAsOf)
        let age: String
        if secs < 60 { age = "just now" }
        else if secs < 3600 { age = "\(Int(secs / 60))m" }
        else if secs < 86_400 { age = "\(Int(secs / 3600))h" }
        else { age = "\(Int(secs / 86_400))d" }
        return "Yahoo · \(age)"
    }

    private func signalBlocks(_ value: Double, color: Color) -> some View {
        let filled = Self.signalBlockCount(value)
        return HStack(spacing: 3) {
            ForEach(0..<5, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(i < filled ? color : Color.white.opacity(0.10))
                    .frame(height: 6)
            }
        }
        .frame(height: 6)
        .accessibilityElement(children: .ignore)
        .accessibilityValue("\(filled) of 5 signal blocks (rules-based, not a probability)")
    }

    private func actionColor(_ a: TradeAdvice.Action) -> Color {
        switch a {
        case .strongBuy, .buy: return DS.Palette.successSoft
        case .hold:            return DS.Palette.warningSoft
        case .avoid:           return Color.white.opacity(0.22)
        case .reduce, .sell:   return DS.Palette.danger
        }
    }

    private func actionTextColor(_ a: TradeAdvice.Action) -> Color {
        switch a {
        case .reduce, .sell, .avoid: return .white
        default:                     return Color(white: 0.06)
        }
    }

    /// Sparkline tint by net direction over the shown window.
    private func sparkColor(_ spark: [Double]) -> Color {
        guard let first = spark.first, let last = spark.last, first != 0 else { return DS.Palette.accent }
        let change = (last - first) / abs(first)
        if change > 0.001 { return DS.Palette.successSoft }
        if change < -0.001 { return DS.Palette.danger }
        return DS.Palette.textSecondary
    }

    @ViewBuilder
    private func tradePlanOverlay(_ idea: StockSageIdea, domain: (lo: Double, hi: Double)?) -> some View {
        if let stop = idea.advice.stopPrice, let target = idea.advice.targetPrice,
           !idea.spark.isEmpty,
           let domain {
            let entry = idea.price
            let stopY = 1 - SparkSeries.fraction(stop, in: domain)
            let targetY = 1 - SparkSeries.fraction(target, in: domain)
            let entryY = 1 - SparkSeries.fraction(entry, in: domain)
            GeometryReader { geo in
                let h = geo.size.height
                let w = geo.size.width
                ZStack(alignment: .topLeading) {

                    Rectangle()
                        .fill(DS.Palette.danger.opacity(0.08))
                        .frame(width: w, height: abs(stopY - entryY) * h)
                        .offset(y: min(stopY, entryY) * h)
                    Rectangle()
                        .fill(DS.Palette.success.opacity(0.08))
                        .frame(width: w, height: abs(targetY - entryY) * h)
                        .offset(y: min(targetY, entryY) * h)

                    let labelH = tradePlanLabelHeight
                    let stopLabelY = SparkSeries.clampedLabelY(stopY * h, height: h, labelHeight: labelH)
                    let targetLabelY = SparkSeries.clampedLabelY(targetY * h, height: h, labelHeight: labelH)
                    let (stopFinalY, targetFinalY) = SparkSeries.deconflictedLabelYs(stopLabelY, targetLabelY, labelHeight: labelH, height: h)
                    tradePlanLine(y: stopY * h, labelY: stopFinalY, width: w, color: DS.Palette.dangerSoft, label: adaptivePrice(stop))
                    tradePlanLine(y: targetY * h, labelY: targetFinalY, width: w, color: DS.Palette.successSoft, label: adaptivePrice(target))

                    Circle()
                        .fill(DS.Palette.accent)
                        .frame(width: 6, height: 6)
                        .position(x: w, y: entryY * h)
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func tradePlanLine(y: CGFloat, labelY: CGFloat, width: CGFloat, color: Color, label: String) -> some View {

        ZStack(alignment: .topLeading) {
            Path { p in
                p.move(to: CGPoint(x: 0, y: y))
                p.addLine(to: CGPoint(x: width, y: y))
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            Text(label)
                .font(.system(size: mvFont9, weight: .semibold))
                .foregroundStyle(color)
                .padding(.horizontal, 3).padding(.vertical, 1)
                .background(Color.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 2))
                .offset(x: 2, y: labelY - tradePlanLabelHeight / 2)
        }
    }

    private var tradePlanLabelHeight: CGFloat { mvFont9 + 4 }

    // MARK: Empty

    private var emptyState: some View {
        VStack(spacing: DS.Space.sm) {
            ZStack {
                if reduceMotion {

                    Circle()
                        .fill(DS.Palette.accent.opacity(0.14))
                        .frame(width: 52, height: 52)
                        .blur(radius: 14)
                        .allowsHitTesting(false)
                } else {
                    PhaseAnimator([0.10, 0.18, 0.10]) { opacity in
                        Circle()
                            .fill(DS.Palette.accent.opacity(opacity))
                            .frame(width: 52, height: 52)
                            .blur(radius: 14)
                            .allowsHitTesting(false)
                    } animation: { opacity in
                        opacity > 0.14
                            ? .spring(duration: 2.2, bounce: 0.06)
                            : .easeOut(duration: 1.8)
                    }
                }
                Image(systemName: "chart.line.uptrend.xyaxis")
                    .font(.system(size: mvFont22, weight: .light))
                    .foregroundStyle(DS.Palette.accent)
                    .frame(width: 50, height: 50)
                    .background(RadialGradient(colors: [DS.Palette.accent.opacity(0.18), DS.Palette.accent.opacity(0.05)],
                                               center: .center, startRadius: 0, endRadius: 25), in: Circle())
                    .overlay(Circle().stroke(LinearGradient(colors: [Color.white.opacity(0.16), Color.white.opacity(0.04)],
                                                            startPoint: .top, endPoint: .bottom), lineWidth: 1))
                    .shadow(color: DS.Palette.accent.opacity(0.26), radius: 14, y: 3)
            }
            Text("No symbols tracked yet.")
                .font(.callout).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 28)
    }
}

/// Sections shown inside the single Markets tab.
enum MarketSection: String, CaseIterable, Identifiable {
    case watchlist, ideas, all, heatmap, portfolio, alerts, briefing
    var id: String { rawValue }
    var title: String {
        switch self {
        case .watchlist: return "Watchlist"
        case .ideas:     return "Ideas"
        case .all:       return "All"
        case .heatmap:   return "Heatmap"
        case .portfolio: return "Portfolio"
        case .alerts:    return "Alerts"
        case .briefing:  return "Briefing"
        }
    }
}

/// Watchlist ordering (Chat C feature). `apply` is pure → unit-tested.
enum MarketSort: String, CaseIterable, Identifiable {
    case feed, change, signal, symbol
    var id: String { rawValue }
    var title: String {
        switch self {
        case .feed:   return "Default"
        case .change: return "Top gainers"
        case .signal: return "Strongest signal"
        case .symbol: return "A–Z"
        }
    }

    static func rank(_ r: StockSageRecommendation) -> Int {
        switch r {
        case .strongBuy, .strongSell: return 2
        case .buy, .sell:             return 1
        case .hold:                   return 0
        }
    }
    func apply(_ syms: [StockSageSymbol]) -> [StockSageSymbol] {
        switch self {
        case .feed:   return syms
        case .symbol: return syms.sorted { $0.symbol.localizedCaseInsensitiveCompare($1.symbol) == .orderedAscending }
        case .change: return syms.sorted { ($0.latest?.changePercent ?? 0) > ($1.latest?.changePercent ?? 0) }
        case .signal:
            return syms.sorted { a, b in
                let ra = StockSageSignalEngine.generateSignal(for: a).map { MarketSort.rank($0.recommendation) } ?? -1
                let rb = StockSageSignalEngine.generateSignal(for: b).map { MarketSort.rank($0.recommendation) } ?? -1
                if ra != rb { return ra > rb }
                return abs(a.latest?.changePercent ?? 0) > abs(b.latest?.changePercent ?? 0)
            }
        }
    }
}

/// Reusable disclaimer footer (reuses the canonical StockSageMini text).
struct MarketDisclaimerFooter: View {
    var body: some View {
        Text(StockSageMini.disclaimer)
            .font(.caption2).foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .padding(.horizontal, DS.Space.lg).padding(.vertical, DS.Space.sm)
            .frame(maxWidth: .infinity, alignment: .leading)

            .background(DS.Palette.codeSurfaceSide)
            .overlay(Rectangle().fill(Color.white.opacity(0.06)).frame(height: 1), alignment: .top)
    }
}

struct BestOpportunityActionCard: View {
    let symbol: String
    let actionLabel: String
    let actionColor: Color
    let actionTextColor: Color
    let isCrypto: Bool
    let entryText: String
    let stopText: String?
    let sizeText: String
    let sizeIsWarning: Bool
    let evText: String

    var gateLabel: String? = nil
    var gateColor: Color = .clear
    let caveatText: String
    let varianceText: String?

    var staleAsOfText: String? = nil
    let accessibilityText: String
    let onTap: () -> Void
    let onCopy: () -> Void
    var mvFont9: CGFloat = 9
    var mvFont10: CGFloat = 10
    var mvFont11: CGFloat = 11
    var mvFont12: CGFloat = 12
    var mvFont13: CGFloat = 13
    var mvFont15: CGFloat = 15

    private var tint: Color { isCrypto ? DS.Palette.warningSoft : DS.Palette.accent }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: onTap) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: DS.Space.sm) {
                        Image(systemName: "bolt.fill").font(.system(size: mvFont12)).foregroundStyle(tint)
                        Text("Do this now").font(.system(size: mvFont11, weight: .bold)).foregroundStyle(.white)
                        Spacer()
                        Text(symbol).font(.system(size: mvFont15, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        Text(actionLabel).font(.system(size: mvFont10, weight: .bold))
                            .foregroundStyle(actionTextColor)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(actionColor, in: Capsule())
                        if let gateLabel {
                            Text(gateLabel).font(.system(size: mvFont9, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(gateColor, in: Capsule())
                                .lineLimit(1).fixedSize()
                        }
                    }
                    HStack(spacing: DS.Space.sm) {
                        Text(entryText).font(.system(size: mvFont13, weight: .semibold, design: .rounded)).foregroundStyle(.white)
                        if let stopText {
                            Text(stopText).font(.system(size: mvFont13, weight: .semibold, design: .rounded)).foregroundStyle(DS.Palette.dangerSoft)
                        }
                        Spacer(minLength: 0)
                    }

                    if let staleAsOfText {
                        Text(staleAsOfText)
                            .font(.system(size: mvFont9)).foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                    }
                    Text(sizeText)
                        .font(.system(size: mvFont9, weight: .medium))
                        .foregroundStyle(sizeIsWarning ? DS.Palette.warningSoft : DS.Palette.successSoft)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        Text(evText).font(.system(size: mvFont12, weight: .bold)).foregroundStyle(DS.Palette.successSoft)
                        Text(caveatText).font(.system(size: mvFont9)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if let varianceText {
                        Text(varianceText)
                            .font(.system(size: mvFont9, weight: .medium))
                            .foregroundStyle(DS.Palette.warningSoft).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(DS.Space.sm).frame(maxWidth: .infinity, alignment: .leading)
                .background(tint.opacity(0.08), in: RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).stroke(tint.opacity(0.35), lineWidth: 1))
            }
            .buttonStyle(LuxPressStyle())
            .accessibilityLabel(accessibilityText)
            HStack(spacing: 6) {
                Spacer()
                Button(action: onCopy) {
                    Label("Copy today's plan", systemImage: "checklist").font(.system(size: mvFont9, weight: .medium))
                }
                .buttonStyle(.plain).foregroundStyle(DS.Palette.accent)
                .help("Copy a checklist — best bet, the pre-trade gate verdict, and the size — to the clipboard. Estimates, not advice.")
            }
        }
    }
}

// MARK: - Backtest verdict color (significance-gated — AUDIT_FINDINGS_2 #1)

enum BacktestVerdict {

    static func metricColor(positive: Bool, significant: Bool) -> Color {
        guard significant else { return DS.Palette.textSecondary }

        return positive ? DS.Palette.successSoft : DS.Palette.dangerSoft
    }
}

// MARK: - Detail-sheet prev/next candidate navigation (pure index math)

enum SheetCandidateNavigation {
    /// 0-based index of the neighbor `delta` steps from `currentID` in `ids`, or nil
    /// (unknown id / out of range).
    static func neighborIndex(ids: [String], currentID: String, delta: Int) -> Int? {
        guard let i = ids.firstIndex(of: currentID) else { return nil }
        let j = i + delta
        return ids.indices.contains(j) ? j : nil
    }

    /// 1-based "N of M" position label, or nil when `currentID` is not on the board —
    /// honesty floor: never fabricate a position for an idea the board no longer shows.
    static func positionLabel(ids: [String], currentID: String) -> String? {
        guard let i = ids.firstIndex(of: currentID) else { return nil }
        return "\(i + 1) of \(ids.count)"
    }
}
