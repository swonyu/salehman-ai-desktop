import SwiftUI

/// Frosted segmented tab bar matching the app's dark DS aesthetic. Left: brand
/// logo + name. Center: the tab pills. Right: a live market-status dot.
struct TabSwitcherBar: View {
    @Binding var selection: AppTab
    @ObservedObject private var market = MarketStore.shared

    @ObservedObject private var app = AppState.shared
    @ObservedObject private var scratchpad = ScratchpadStore.shared

    @State private var marketHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Namespace private var tabHighlight

    @State private var barWidth: CGFloat = 0
    /// Scales with the tab count so adding a 6th/7th tab raises the collapse
    /// point automatically instead of silently re-introducing the clip.
    private var labelThreshold: CGFloat { CGFloat(AppTab.pills.count) * 92 + 380 }
    private var showAllLabels: Bool { barWidth == 0 || barWidth >= labelThreshold }

    var body: some View {
        HStack(spacing: DS.Space.md) {

            HStack(spacing: DS.Space.sm) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(DS.Gradient.brand).frame(width: 36, height: 36)
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .stroke(LinearGradient(colors: [.white.opacity(0.48), .white.opacity(0.02)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 0.75)
                        )
                    Image(systemName: "sparkles").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                }
                .shadow(color: DS.Palette.accent.opacity(0.30), radius: 8, y: 2)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Salehman")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                    Text("AI")
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .tracking(1.5)
                        .foregroundStyle(DS.Palette.accent)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Salehman AI")

            Spacer(minLength: DS.Space.md)

            HStack(spacing: 4) {
                ForEach(AppTab.pills) { tab in pill(tab) }
            }
            .padding(4)
            .background(Color.white.opacity(0.07), in: Capsule())
            .overlay(Capsule().stroke(
                LinearGradient(colors: [Color.white.opacity(0.14), Color.white.opacity(0.04)],
                               startPoint: .top, endPoint: .bottom), lineWidth: 1))

            Spacer(minLength: DS.Space.md)

            HStack(spacing: 8) {

                let cornerTabs = AppTab.corner.filter { !AppTab.hidden.contains($0) }
                HStack(spacing: 6) {
                    ForEach(cornerTabs) { tab in
                        let pending = tab == .scratchpad ? scratchpad.pendingTaskCount : 0
                        CircleIconButton(systemName: tab.icon,
                                         size: 28, iconSize: 13,
                                         tint: Color.white.opacity(0.70),
                                         filled: selection == tab,
                                         help: "\(tab.title) (⌘\(tab == .scratchpad ? "6" : "7"))",
                                         accessibilityLabel: tab.title) {
                            withAnimation(DS.Motion.snappy) { selection = tab }
                        }
                        .overlay(alignment: .topTrailing) {
                            if pending > 0 {
                                Text(pending > 9 ? "9+" : "\(pending)")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, pending > 9 ? 3.5 : 0)
                                    .frame(minWidth: 14, minHeight: 14)
                                    .background(DS.Palette.accent, in: Capsule())
                                    .offset(x: 4, y: -4)
                                    .transition(.scale(scale: 0.6).combined(with: .opacity))
                                    .animation(DS.Motion.spring, value: pending)
                                    .accessibilityLabel("\(pending) pending task\(pending == 1 ? "" : "s")")
                            }
                        }
                    }
                }

                if !AppTab.hidden.contains(.markets) {

                HStack(spacing: 7) {
                    ZStack {
                        if market.session.isOpen {
                            if reduceMotion {

                                Circle()
                                    .fill(DS.Palette.successSoft)
                                    .frame(width: 8, height: 8)
                                    .shadow(color: DS.Palette.successSoft.opacity(0.50), radius: 3)
                            } else {

                                PhaseAnimator([false, true]) { pulsing in
                                    ZStack {
                                        Circle()
                                            .fill(DS.Palette.successSoft)
                                            .frame(width: 8, height: 8)
                                            .shadow(color: DS.Palette.successSoft.opacity(pulsing ? 0.80 : 0.20),
                                                    radius: pulsing ? 5 : 1)
                                        Circle()
                                            .stroke(DS.Palette.successSoft.opacity(pulsing ? 0.50 : 0.08), lineWidth: 1.5)
                                            .frame(width: 8, height: 8)
                                            .scaleEffect(pulsing ? 2.6 : 1.7)
                                    }
                                } animation: { pulsing in
                                    pulsing ? .easeIn(duration: 1.5) : .easeOut(duration: 2.2)
                                }
                            }
                        } else {
                            Circle()
                                .fill(Color.secondary)
                                .frame(width: 8, height: 8)
                        }
                    }
                    Text(market.session.shortLabel)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(market.session.isOpen ? Color.white : .secondary)
                }
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(market.session.isOpen ? DS.Palette.successSoft.opacity(0.12) : Color.white.opacity(0.04),
                            in: Capsule())
                .overlay(
                    Capsule().stroke(
                        LinearGradient(colors: [Color.white.opacity(marketHovering ? 0.28 : 0.14),
                                                Color.white.opacity(marketHovering ? 0.06 : 0.02)],
                                       startPoint: .top, endPoint: .bottom), lineWidth: 1)
                )
                .scaleEffect(marketHovering ? 1.04 : 1.0)
                .animation(DS.Motion.smooth, value: market.session.isOpen)
                .onHover { h in withAnimation(DS.Motion.press) { marketHovering = h } }
                .help(market.session.isOpen ? "Market is open" : "Market is closed")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Market")
                .accessibilityValue(market.session.isOpen ? "Open" : "Closed")
                }

                if !cornerTabs.isEmpty || !AppTab.hidden.contains(.markets) {
                    RoundedRectangle(cornerRadius: 0.5, style: .continuous)
                        .fill(Color.white.opacity(0.10))
                        .frame(width: 1, height: 16)
                        .padding(.horizontal, 2)
                        .accessibilityHidden(true)
                }

                CircleIconButton(systemName: "gearshape.fill",
                                 size: 28, iconSize: 13,
                                 help: "Settings (⌘,)",
                                 accessibilityLabel: "Open Settings") {
                    app.showSettingsRequested = true
                }
            }
            .frame(minWidth: 96, alignment: .trailing)
        }
        .padding(.horizontal, DS.Space.lg)
        .padding(.vertical, DS.Space.sm)
        .background(DS.Palette.codeSurfaceSide)
        .background(
            GeometryReader { proxy in
                Color.clear
                    .onAppear { barWidth = proxy.size.width }
                    .onChange(of: proxy.size.width) { _, w in
                        withAnimation(DS.Motion.snappy) { barWidth = w }
                    }
            }
        )
    }

    private func pill(_ tab: AppTab) -> some View {
        let selected = selection == tab
        return Button {
            withAnimation(DS.Motion.snappy) { selection = tab }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: tab.icon).font(.system(size: 12, weight: .semibold))

                if showAllLabels || selected {
                    Text(tab.title).font(.system(size: 13, weight: .semibold))
                        .fixedSize()
                        .transition(.opacity.combined(with: .scale(scale: 0.8, anchor: .leading)))
                }
            }

            .foregroundStyle(selected ? Color.white : Color.white.opacity(0.70))
            .padding(.horizontal, DS.Space.md).padding(.vertical, 7)
            .background {

                if selected {
                    Capsule()
                        .fill(DS.Gradient.brand)
                        .matchedGeometryEffect(id: "tabHighlight", in: tabHighlight)
                        .shadow(color: DS.Palette.accent.opacity(0.4), radius: 6, y: 2)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)

        .help(tab.title)
        .accessibilityLabel(tab.title)
        .accessibilityHint("Show the \(tab.title) tab")
        .accessibilityAddTraits(selected ? [.isSelected] : [])

        .overlay(alignment: .topTrailing) {
            if tab == .chat && app.chatHasUnread && !selected {
                Circle()
                    .fill(DS.Palette.accent)
                    .frame(width: 7, height: 7)
                    .shadow(color: DS.Palette.accent.opacity(0.6), radius: 3)
                    .offset(x: 3, y: -3)
                    .transition(.scale(scale: 0.4).combined(with: .opacity))
                    .animation(DS.Motion.spring, value: app.chatHasUnread)
                    .accessibilityLabel("New message in Chat")
            }
        }
    }
}
