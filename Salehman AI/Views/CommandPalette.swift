import SwiftUI

/// ⌘K quick-command palette — a searchable list of app actions (navigate, new
/// chat, settings, switch brain, …). Self-contained: it reads `AppState` /
/// `AppSettings` and flips the same edge-trigger flags the menu bar uses, so it
/// adds no new control paths. Presented as a sheet over the root window.
struct CommandPalette: View {
    let onClose: () -> Void
    @ObservedObject private var app = AppState.shared
    @ObservedObject private var settings = AppSettings.shared
    @State private var query = ""
    @State private var hoveredID: UUID?
    @State private var selectedIndex: Int = 0

    @State private var appeared = ProcessInfo.processInfo.arguments.contains("--qa")
    @FocusState private var searchFocused: Bool

    private struct Command: Identifiable {
        let id = UUID()
        let title: String
        let subtitle: String
        let icon: String
        let run: () -> Void
    }

    private var commands: [Command] {
        var c: [Command] = [
            .init(title: "New Chat", subtitle: "Start a fresh conversation", icon: "square.and.pencil") {
                app.selectedTab = .chat; app.newChatRequested = true },
            .init(title: "Go to Today", subtitle: "Your home dashboard at a glance", icon: "sun.max.fill") { app.selectedTab = .today },
            .init(title: "Go to Chat", subtitle: "", icon: "bubble.left.and.bubble.right.fill") { app.selectedTab = .chat },
            .init(title: "Go to Code", subtitle: "Agentic coding workspace", icon: "chevron.left.forwardslash.chevron.right") { app.selectedTab = .code },
            .init(title: "Go to Agents", subtitle: "Your specialist agent team", icon: "person.3.fill") { app.selectedTab = .agents },
        ]

        if !AppTab.hidden.contains(.markets) {
            c.append(.init(title: "Go to Markets", subtitle: "", icon: "chart.line.uptrend.xyaxis") { app.selectedTab = .markets })
        }
        if !AppTab.hidden.contains(.runescape) {
            c.append(.init(title: "Go to RuneScape", subtitle: "Live Grand Exchange item prices", icon: "building.columns.fill") { app.selectedTab = .runescape })
        }
        c += [
            .init(title: "Go to Notes", subtitle: "Your notes & tasks scratchpad", icon: "checklist") { app.selectedTab = .scratchpad },
            .init(title: "Go to Knowledge", subtitle: "Chat with your documents", icon: "books.vertical.fill") { app.selectedTab = .knowledge },
            .init(title: "Open Settings", subtitle: "Brains, keys, voice, privacy", icon: "gearshape.fill") { app.showSettingsRequested = true },
            .init(title: "Live Transcription", subtitle: "Transcribe speech in real time", icon: "waveform") { app.showLiveRequested = true },
            .init(title: "Find in Conversation", subtitle: "Search the current chat", icon: "magnifyingglass") {
                app.selectedTab = .chat; app.toggleSearchRequested = true },
            .init(title: "Stop Generating", subtitle: "Halt the current response", icon: "stop.fill") { app.stopRequested = true },
            .init(title: "Keyboard Shortcuts", subtitle: "See every ⌘ shortcut at a glance", icon: "keyboard") { app.showShortcutsRequested = true },
            .init(title: "About Salehman AI", subtitle: "Identity, capabilities, privacy", icon: "info.circle.fill") { app.showAboutRequested = true },
            .init(title: "Hands-Free Voice", subtitle: "Talk to Salehman, eyes-free", icon: "waveform") { app.showVoiceModeRequested = true },
            .init(title: "New Note", subtitle: "Open Notes and focus the add field", icon: "note.text.badge.plus") {
                app.selectedTab = .scratchpad
                app.scratchpadFocusNotesMode = true
                app.focusScratchpadAddFieldRequested = true },
            .init(title: "New Task", subtitle: "Open Notes in tasks mode", icon: "checklist.checked") {
                app.selectedTab = .scratchpad
                app.scratchpadFocusNotesMode = false
                app.focusScratchpadAddFieldRequested = true },
            .init(title: "Review Project", subtitle: "Pack folder and ask Salehman to review it", icon: "sparkles") {
                app.selectedTab = .code; app.reviewProjectRequested = true },
            .init(title: "Find in File", subtitle: "Search the open file in Code tab", icon: "doc.text.magnifyingglass") {
                app.selectedTab = .code; app.toggleCodeFindRequested = true },
        ]

        for pref in BrainPreference.selectableCases {
            c.append(.init(title: "Switch brain: \(pref.title)", subtitle: pref.subtitle, icon: pref.icon) {
                settings.brainPreference = pref })
        }
        return c
    }

    private var filtered: [Command] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return commands }
        return commands.filter { $0.title.lowercased().contains(q) || $0.subtitle.lowercased().contains(q) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "command").foregroundStyle(DS.Palette.accent)
                TextField("Type a command…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16))
                    .focused($searchFocused)
                    .onSubmit {
                        let list = filtered
                        run(selectedIndex < list.count ? list[selectedIndex] : list.first)
                    }

                    .onKeyPress(.upArrow) {
                        selectedIndex = max(0, selectedIndex - 1); return .handled
                    }
                    .onKeyPress(.downArrow) {
                        selectedIndex = min(filtered.count - 1, selectedIndex + 1); return .handled
                    }
                    .accessibilityLabel("Command search")
                Text("esc")
                    .font(.caption2).foregroundStyle(.secondary)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).stroke(
                        LinearGradient(colors: [Color.white.opacity(0.28), Color.white.opacity(0.06)],
                                       startPoint: .top, endPoint: .bottom), lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.18), radius: 1, y: 1)
            }
            .padding(16)

            Divider().overlay(DS.Palette.hairline)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, cmd in
                            let isSelected = idx == selectedIndex
                            Button { run(cmd) } label: {
                                HStack(spacing: 12) {

                                    Image(systemName: cmd.icon)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(DS.Palette.accent)
                                        .frame(width: 26, height: 26)
                                        .background(DS.Palette.accent.opacity(0.10),
                                                    in: RoundedRectangle(cornerRadius: DS.Radius.well, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: DS.Radius.well, style: .continuous)
                                            .stroke(LinearGradient(colors: [DS.Palette.accent.opacity(0.32),
                                                                            DS.Palette.accent.opacity(0.06)],
                                                                   startPoint: .top, endPoint: .bottom), lineWidth: 1))
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(cmd.title).font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                                        if !cmd.subtitle.isEmpty {
                                            Text(cmd.subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                                        }
                                    }
                                    Spacer(minLength: 4)
                                }
                                .padding(.horizontal, 12).padding(.vertical, 9)
                                .background(
                                    (hoveredID == cmd.id || isSelected)
                                        ? DS.Palette.accent.opacity(isSelected ? 0.18 : 0.10)
                                        : Color.clear,
                                    in: RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous)
                                        .stroke(isSelected ? DS.Palette.accent.opacity(0.28) : Color.clear, lineWidth: 1)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(idx)

                            .opacity(appeared ? 1 : 0)
                            .offset(y: appeared ? 0 : 8)
                            .animation(DS.Motion.lux.delay(Double(min(idx, 8)) * 0.035),
                                       value: appeared)
                            .animation(DS.Motion.magnetic, value: isSelected)
                            .transition(.opacity.combined(with: .offset(y: 6)))
                            .onHover { over in
                                withAnimation(DS.Motion.magnetic) {
                                    hoveredID = over ? cmd.id : (hoveredID == cmd.id ? nil : hoveredID)
                                    if over { selectedIndex = idx }
                                }
                            }
                        }
                        if filtered.isEmpty {
                            VStack(spacing: 10) {
                                ZStack {
                                    Circle().fill(Color.white.opacity(0.05)).frame(width: 46, height: 46)
                                    Image(systemName: "magnifyingglass")
                                        .font(.system(size: 18, weight: .light))
                                        .foregroundStyle(.secondary.opacity(0.7))
                                }
                                Text("No matching commands")
                                    .font(.system(size: 13)).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 26)
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                        }
                    }
                    .animation(DS.Motion.smooth, value: filtered.count)
                    .padding(8)
                }
                .frame(maxHeight: 340)

                .onChange(of: selectedIndex) { _, idx in
                    withAnimation { proxy.scrollTo(idx, anchor: .center) }
                }
            }
        }

        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 8)
        .animation(DS.Motion.smooth, value: appeared)
        .frame(width: 560)
        .background(
            ZStack {
                DS.Gradient.bgVertical

                Circle()
                    .fill(DS.Palette.accent.opacity(0.10))
                    .frame(width: 180, height: 180)
                    .blur(radius: 60)
                    .offset(x: 200, y: -100)
                    .allowsHitTesting(false)
            }
        )
        .onAppear { searchFocused = true; appeared = true }

        .onChange(of: query) { _, _ in selectedIndex = 0 }
    }

    private func run(_ cmd: Command?) {
        guard let cmd else { return }
        onClose()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { cmd.run() }
    }
}
