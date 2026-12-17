

import SwiftUI

@main
struct Salehman_AIApp: App {
    @StateObject private var app = AppState.shared
    /// First-run welcome flow. Persisted so it shows exactly once.
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false

    var body: some Scene {
        WindowGroup {
            RootView()
                .frame(minWidth: 720, minHeight: 560)

                .tint(DS.Palette.accent)

                .sheet(isPresented: Binding(
                    get: { !hasSeenOnboarding },
                    set: { presenting in if !presenting { hasSeenOnboarding = true } }
                )) {
                    OnboardingView { hasSeenOnboarding = true }
                }

                .sheet(isPresented: $app.showCommandPaletteRequested) {
                    CommandPalette { app.showCommandPaletteRequested = false }
                }

                .sheet(isPresented: $app.showShortcutsRequested) {
                    ShortcutsView { app.showShortcutsRequested = false }
                }

                .sheet(isPresented: $app.showAboutRequested) {
                    AboutView { app.showAboutRequested = false }
                }

                .sheet(isPresented: $app.showVoiceModeRequested) {
                    VoiceModeView { app.showVoiceModeRequested = false }
                }
        }
        .defaultSize(width: 980, height: 720)
        .windowResizability(.contentMinSize)
        .commands {

            CommandGroup(replacing: .appInfo) {
                Button("About Salehman AI") { app.showAboutRequested = true }
            }
            CommandGroup(replacing: .newItem) {
                Button("New Chat") { app.selectedTab = .chat; app.newChatRequested = true }
                    .keyboardShortcut("n", modifiers: .command)
            }
            CommandMenu("View") {
                Button("Command Palette…") { app.showCommandPaletteRequested = true }
                    .keyboardShortcut("k", modifiers: .command)

                Divider()
                Button("Today") { app.selectedTab = .today }
                    .keyboardShortcut("1", modifiers: .command)
                Button("Chat") { app.selectedTab = .chat }
                    .keyboardShortcut("2", modifiers: .command)
                Button("Code") { app.selectedTab = .code }
                    .keyboardShortcut("3", modifiers: .command)
                Button("Agents") { app.selectedTab = .agents }
                    .keyboardShortcut("4", modifiers: .command)
                if !AppTab.hidden.contains(.markets) {
                    Button("Markets") { app.selectedTab = .markets }
                        .keyboardShortcut("5", modifiers: .command)
                }
                Button("Notes") { app.selectedTab = .scratchpad }
                    .keyboardShortcut("6", modifiers: .command)
                Button("Knowledge") { app.selectedTab = .knowledge }
                    .keyboardShortcut("7", modifiers: .command)
                if !AppTab.hidden.contains(.runescape) {
                    Button("RuneScape") { app.selectedTab = .runescape }
                        .keyboardShortcut("8", modifiers: .command)
                }
                Divider()
                Button("Keyboard Shortcuts") { app.showShortcutsRequested = true }
                    .keyboardShortcut("/", modifiers: .command)
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { app.showSettingsRequested = true }
                    .keyboardShortcut(",", modifiers: .command)
            }
            CommandMenu("Conversation") {
                Button("Stop Generating") { app.stopRequested = true }
                    .keyboardShortcut(".", modifiers: .command)
                Button("Find in Conversation") { app.toggleSearchRequested = true }
                    .keyboardShortcut("f", modifiers: .command)
                Divider()
                Button("Hands-Free Voice…") { app.showVoiceModeRequested = true }
                    .keyboardShortcut("j", modifiers: .command)
                Button("Live Transcription") { app.showLiveRequested = true }
                    .keyboardShortcut("l", modifiers: .command)
            }
        }
    }
}
