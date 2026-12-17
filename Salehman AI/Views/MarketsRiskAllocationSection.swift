import SwiftUI

// MARK: - Risk & Allocation section

struct MarketsRiskAllocationSection: View {

    @ObservedObject var store: StockSageStore = .shared
    @ObservedObject var portfolio: StockSagePortfolio = .shared

    @ScaledMetric(relativeTo: .caption2) private var mvFont7: CGFloat = 7
    @ScaledMetric(relativeTo: .caption2) private var mvFont8: CGFloat = 8
    @ScaledMetric(relativeTo: .caption2) private var mvFont9: CGFloat = 9
    @ScaledMetric(relativeTo: .caption2) private var mvFont10: CGFloat = 10
    @ScaledMetric(relativeTo: .caption2) private var mvFont11: CGFloat = 11
    @ScaledMetric(relativeTo: .caption2) private var mvFont13: CGFloat = 13

    @State private var hoverParity = false
    @State private var hoverAlloc = false
    @State private var hoverCorr = false

    var body: some View {
        VStack(alignment: .leading, spacing: DS.Space.md) {

            if !portfolio.positions.isEmpty { riskParityPanel }
            if !portfolio.positions.isEmpty { allocationPanel }
            correlationHeatmapPanel
        }
    }

    // MARK: - Recreated MarketsView helpers (pure presentation derivation)

    /// Latest traded price for a symbol from the shared store (case-insensitive).
    private func currentPrice(_ symbol: String) -> Double? {
        store.symbols.first { $0.symbol.uppercased() == symbol.uppercased() }?.latest?.price
    }

    private func holdingValue(_ symbol: String, perShare: Double, shares: Double) -> Double {
        StockSageCurrency.majorUnitValue(symbol: symbol, rawValue: perShare * shares)
    }

    private var fxRatesToUSD: [String: Double] {
        var rates: [String: Double] = ["USD": 1]
        for ccy in Set(portfolio.positions.map { StockSageCurrency.currencyForSymbol($0.symbol) }) where ccy != "USD" {
            if let r = currentPrice("\(ccy)USD=X"), r > 0 { rates[ccy] = r }
            else if let inv = currentPrice("USD\(ccy)=X"), inv > 0 { rates[ccy] = 1 / inv }
        }
        return rates
    }

    private func cardChrome(hovering: Bool) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous).fill(DS.Bezel.cardFill)
            RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
                .strokeBorder(DS.Bezel.coreInnerHighlight, lineWidth: 0.5)
        }
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.card, style: .continuous)
            .stroke(hovering ? DS.Palette.accent.opacity(0.35) : DS.Palette.surfaceStroke,
                    lineWidth: 1))
        .shadow(color: DS.Elevation.shadow1.color.opacity(hovering ? 1 : 0),
                radius: DS.Elevation.shadow1.radius, y: DS.Elevation.shadow1.y)
    }

    private func panelHeader(icon: String, title: String, subtitle: String,
                             help: String? = nil) -> some View {
        HStack(spacing: DS.Space.md) {
            Image(systemName: icon).font(.system(size: 16)).foregroundStyle(DS.Palette.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(DS.Typography.titleM).foregroundStyle(.white).help(help ?? "")
                Text(subtitle)
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - Risk parity

    private var riskParityPanel: some View {
        VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: DS.Space.md) {
                Image(systemName: "scalemass.fill").font(.system(size: 16)).foregroundStyle(DS.Palette.accent)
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
                            else { Image(systemName: "scalemass").font(.system(size: 11, weight: .semibold)) }
                        }
                        Text(store.isComputingParity ? "Sizing…" : "Balance by risk")
                            .font(.system(size: 11.5, weight: .semibold)).contentTransition(.opacity)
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
                    .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
            }
            if !store.riskParity.isEmpty {

                let parityFX = fxRatesToUSD

                let parityHoldings: [(symbol: String, value: Double)] = portfolio.positions.compactMap { p -> (symbol: String, value: Double)? in
                    guard let price = currentPrice(p.symbol),
                          let rate = parityFX[StockSageCurrency.currencyForSymbol(p.symbol)] else { return nil }
                    return (symbol: p.symbol,
                            value: holdingValue(p.symbol, perShare: price, shares: p.shares) * rate)
                }
                let parityTotal = parityHoldings.reduce(0.0) { $0 + $1.value }

                let usdWeightMap: [String: Double] = parityTotal > 0
                    ? Dictionary(parityHoldings.map { ($0.symbol.uppercased(), $0.value / parityTotal) },
                                 uniquingKeysWith: { $0 + $1 })
                    : [:]
                VStack(spacing: 1) {
                    ForEach(store.riskParity) { t in
                        parityRow(t, usdCurrentWeight: usdWeightMap[t.symbol.uppercased()])
                    }
                }
                if let vs = StockSageRiskParity.vsEqualWeight(store.riskParity) {
                    Text(vs.note).font(.caption2).foregroundStyle(DS.Palette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text("Equalizes risk, not a profit promise. Risk parity can suffer in correlation shocks — keep a cash sleeve.")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

                let band = 0.02

                let liveSymbols = Set(portfolio.positions.map { $0.symbol.uppercased() })
                let sizedSymbols = Set(store.riskParity.map { $0.symbol.uppercased() })
                    .union(store.riskParityDropped.map { $0.uppercased() })
                if liveSymbols != sizedSymbols {
                    Text("⚠︎ Holdings changed since the last risk sizing — tap “Balance by risk” again before trading on these targets.")
                        .font(.caption2).foregroundStyle(DS.Palette.warningSoft)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    let targetSymbols = Set(store.riskParity.map { $0.symbol.uppercased() })
                    let rebalHoldings = parityHoldings.filter { targetSymbols.contains($0.symbol.uppercased()) }
                    let heldSymbols = Set(rebalHoldings.map { $0.symbol.uppercased() })

                    let rebalTargets = Dictionary(store.riskParity.filter { heldSymbols.contains($0.symbol.uppercased()) }
                        .map { ($0.symbol, $0.targetWeight) },
                        uniquingKeysWith: +)
                    if let plan = StockSageRebalance.plan(holdings: rebalHoldings, targets: rebalTargets, band: band) {
                        if plan.isBalanced {
                            Text("✓ Within \(Int(band * 100))% of target — no rebalance needed.")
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
            }
        }
        .padding(DS.Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardChrome(hovering: hoverParity))
        .onHover { hoverParity = $0 }
        .animation(DS.Motion.smooth, value: hoverParity)
    }

    /// - Parameter usdCurrentWeight: when provided, replaces t.currentWeight so both the row
    ///   display and the rebalance trade lines share one USD-normalised valuation basis.
    private func parityRow(_ t: RiskParityTarget, usdCurrentWeight: Double? = nil) -> some View {
        let displayCurrent = usdCurrentWeight ?? t.currentWeight
        let displayDelta = t.targetWeight - displayCurrent
        let up = displayDelta >= 0

        let currentPct = Int((displayCurrent * 100).rounded())
        let targetPct = Int((t.targetWeight * 100).rounded())
        let deltaPct = Int((abs(displayDelta) * 100).rounded())
        return HStack(spacing: 10) {
            Text(t.symbol).font(.system(size: mvFont13, weight: .bold, design: .rounded))
                .foregroundStyle(.white).frame(width: 70, alignment: .leading).lineLimit(1)
            Text(String(format: "vol %.0f%%", t.volatility * 100)).font(.caption2).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(String(format: "%.0f%% → %.0f%%", displayCurrent * 100, t.targetWeight * 100))
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                .contentTransition(.numericText())
            Text((up ? "+" : "") + String(format: "%.0f%%", displayDelta * 100))
                .font(.system(size: mvFont11, weight: .bold))
                .foregroundStyle(up ? DS.Palette.successSoft : DS.Palette.danger)
                .frame(width: 46, alignment: .trailing)
        }
        .padding(.horizontal, DS.Space.md).padding(.vertical, 7)
        .accessibilityElement(children: .combine)

        .accessibilityLabel("\(t.symbol), \(currentPct) percent now, target \(targetPct) percent, \(up ? "add" : "trim") \(deltaPct) points")
    }

    // MARK: - Allocation breakdown

    private var allocationPanel: some View {

        let allocFX = fxRatesToUSD

        let holdings = portfolio.positions.compactMap { p -> (symbol: String, value: Double)? in
            guard let price = currentPrice(p.symbol),
                  let rate = allocFX[StockSageCurrency.currencyForSymbol(p.symbol)] else { return nil }
            return (symbol: p.symbol,
                    value: holdingValue(p.symbol, perShare: price, shares: p.shares) * rate)
        }
        let alloc = StockSageAllocation.breakdown(holdings)
        return VStack(alignment: .leading, spacing: DS.Space.sm) {
            HStack(spacing: DS.Space.md) {
                Image(systemName: "chart.bar.doc.horizontal.fill").font(.system(size: 16)).foregroundStyle(DS.Palette.accent)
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
                        currency: StockSageCurrency.currencyForSymbol(pos.symbol))
            }
            let fxRates: [String: Double] = Dictionary(uniqueKeysWithValues:
                Set(ccyHoldings.map(\.currency)).subtracting(["USD"]).compactMap { ccy -> (String, Double)? in

                    if let r = currentPrice("\(ccy)USD=X"), r > 0 { return (ccy, r) }
                    if let inv = currentPrice("USD\(ccy)=X"), inv > 0 { return (ccy, 1.0 / inv) }
                    return nil
                })

            if let cb = StockSageCurrency.breakdown(holdings: ccyHoldings, ratesToBase: fxRates, base: "USD"),
               cb.hasFXRisk || cb.exposures.count > 1 || !cb.unpriced.isEmpty {
                Text("Currency exposure (base USD)").font(.system(size: mvFont10, weight: .semibold)).foregroundStyle(.secondary)
                ForEach(cb.exposures) { e in
                    HStack(spacing: 8) {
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
        .padding(DS.Space.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardChrome(hovering: hoverAlloc))
        .onHover { hoverAlloc = $0 }
        .animation(DS.Motion.smooth, value: hoverAlloc)
    }

    private func allocationGroup(_ title: String, _ slices: [AllocationBreakdown.Slice]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: mvFont10, weight: .semibold)).foregroundStyle(.secondary)
            ForEach(slices) { s in
                HStack(spacing: 8) {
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

    // MARK: - Correlation heatmap

    @ViewBuilder private var correlationHeatmapPanel: some View {
        if let c = store.correlation, c.symbols.count >= 2 {
            VStack(alignment: .leading, spacing: DS.Space.sm) {
                HStack(spacing: DS.Space.md) {
                    Image(systemName: "square.grid.3x3.fill").font(.system(size: 16)).foregroundStyle(DS.Palette.accent)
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
                                    Rectangle().fill(correlationColor(v))
                                        .frame(width: 26, height: 18)
                                        .overlay(Text(String(format: "%.1f", v))
                                            .font(.system(size: mvFont7, weight: .bold)).foregroundStyle(.white.opacity(0.92)))
                                        .accessibilityElement(children: .ignore)
                                        .accessibilityLabel("\(c.symbols[i]) vs \(c.symbols[j]), correlation \(String(format: "%.1f", v))")
                                }
                            }
                        }
                    }
                }
                if let cluster = StockSageCorrelationCluster.largest(c) {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "link").font(.system(size: 11)).foregroundStyle(DS.Palette.danger)
                        Text(cluster.note).font(.caption2).foregroundStyle(DS.Palette.danger)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Text("Pairwise daily-return correlation over the overlapping window — lower (greener) off-diagonal = better diversified.")
                    .font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(DS.Space.md)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardChrome(hovering: hoverCorr))
            .onHover { hoverCorr = $0 }
            .animation(DS.Motion.smooth, value: hoverCorr)

            .accessibilityElement(children: .contain)
            .accessibilityLabel("Correlation heatmap, \(c.symbols.count) symbols")
        }
    }

    private func correlationColor(_ v: Double) -> Color {
        if v > 0 { return DS.Palette.danger.opacity(0.22 + min(v, 1) * 0.55) }
        return DS.Palette.successSoft.opacity(0.22 + min(-v, 1) * 0.55)
    }
}

#if DEBUG
#Preview("Risk & Allocation section") {
    MarketsRiskAllocationSection()
        .padding(DS.Space.lg)
        .frame(width: 480)
        .background(DS.Gradient.bg)
}
#endif
