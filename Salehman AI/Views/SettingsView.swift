import SwiftUI
import AVFoundation
import AppKit

struct SettingsView: View {
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var approval = CommandApprovalCenter.shared
    @Environment(\.dismiss) private var dismiss

    @State private var ollamaUp = false
    @State private var hasVision = false
    @State private var hasCoder = false
    @State private var hasUncensored = false
    @State private var showMemory = false

    @State private var unslothStudioTestStatus: String? = nil
    @State private var unslothStudioTesting: Bool = false
    @State private var vllmTestStatus: String? = nil
    @State private var vllmTesting: Bool = false
    @State private var vllmKeySaved: Bool = (KeychainStore.read(.vllmAPIKey) != nil)
    @State private var vllmKeyDraft: String = ""

    @State private var unslothStudioKeySaved: Bool = (KeychainStore.read(.unslothStudioAPIKey) != nil)
    @State private var unslothStudioKeyDraft: String = ""

    @State private var activeBrain = ActiveBrainProbe()

    @State private var mlxState: MLXSalehmanEngine.State = .unavailable(reason: "")

    enum LocalModelProbe: Equatable {
        case checking
        case installed(String)
        case missing(String)
        case ollamaDown
    }
    @State private var localModelProbe: LocalModelProbe = .checking

    @State private var appeared = ProcessInfo.processInfo.arguments.contains("--qa")
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var voices: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("en") || $0.language.hasPrefix("ar") }
            .sorted { $0.name < $1.name }
    }

    var body: some View {
        ZStack {

            DS.Palette.codeSurfaceSide.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared ? 0 : 10)
                        .animation(DS.Motion.entrance, value: appeared)

                    section("Study edition", "Web access, automatic app control and terminal commands are disabled.") {
                        Label(PublicAccess.localModelsEnabled
                              ? "Local model access enabled for this launch"
                              : "Model access is off. See the project guide to enable a loopback server.",
                              systemImage: "lock.shield")
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(14)
                    }
                    section("Intelligence", "How Salehman thinks — local-first: vLLM → Unsloth Studio → MLX → Ollama.") {
                        toggle("Salehman leads",
                               "Every brain's answer gets a final pass through Salehman, so Salehman always owns the last word. On by default. When Salehman is already the picked brain there's no re-pass — but Effort above Instant still self-critiques its draft. Off = no extra passes for any brain. If Salehman isn't reachable, the draft answer stands.",
                               "crown.fill", $settings.salehmanLeader)
                        toggle("Self-improve loop",
                               "After Salehman answers, a self-critic pass analyzes the reply and Salehman revises it — smarter answers, but ~2–3× slower. OFF by default for speed; turn on for max quality.",
                               "arrow.triangle.2.circlepath", $settings.salehmanRefine)
                        toggle("Auto-continue",
                               "When a reply looks unfinished (hit the tool-call limit, an open code block, or 'shall I continue?'), automatically keep going without you typing 'continue' — up to a few times per message. On by default; press Stop to halt.",
                               "forward.end.alt.fill", $settings.autoContinue)
                        effortRow
                    }

                    section("Brain", "Which model answers. Tap a cell to pin one; hover for details. The dot is green when that brain is reachable, orange when not.") {
                        activeBrainStatusRow

                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 150), spacing: 8)],
                            spacing: 8
                        ) {

                            ForEach(BrainPreference.selectableCases) { pref in
                                brainGridCell(pref)
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)

                        if settings.isRotating {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .foregroundStyle(DS.Palette.accent)
                                Text("Rotation on — cycling \(settings.rotationBrains.count) models, one per message:  \(settings.rotationBrains.map(\.title).joined(separator: "  →  "))")
                                    .font(.caption).foregroundStyle(.white.opacity(0.9))
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer()
                            }
                            .padding(.horizontal, 14).padding(.bottom, 10)
                            .transition(.opacity.combined(with: .offset(y: -4)))
                        }
                    }

                    section("Salehman engine", "To use a local model server, launch with STUDY_LOCAL_MODELS=1 and choose an HTTP endpoint on localhost or 127.0.0.1 with a port from 1024 to 65535.") {
                        mlxEngineRow

                        customMLXModelRow

                        Divider().overlay(DS.Palette.hairline).padding(.horizontal, 14)

                        HStack(spacing: 10) {
                            Image(systemName: "brain.head.profile")
                                .foregroundStyle(DS.Palette.accent)
                            TextField("Optional Ollama model name (default: salehman)", text: $settings.customModelName)
                                .textFieldStyle(.plain)
                                .autocorrectionDisabled(true)
                                .padding(8)
                                .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous).stroke(DS.Palette.surfaceStroke, lineWidth: 1))
                                .accessibilityLabel("Your custom Ollama model name")
                        }
                        .padding(.horizontal, 14).padding(.vertical, 11)

                        ollamaServerURLRow

                        salehmanModelStatusRow
                    }

                    section("Unsloth Studio (local server)", "Connect to a local OpenAI-compatible inference server — typically Unsloth Studio on http://localhost:8000/v1, but also valid for mlx_lm.server (:8080/v1), LM Studio, or llama.cpp. Pick \u{201C}Unsloth Studio\u{201D} in the Brain grid above to route chat here. No key needed. Loopback URLs (localhost / 127.0.0.1) also satisfy Knowledge's on-device privacy guarantee.") {
                        unslothStudioEndpointRow
                        unslothStudioModelRow
                        unslothStudioTestRow
                        unslothStudioKeyRow
                    }

                    section("vLLM", "Only HTTP on the local computer is supported in this edition.") {
                        vllmEndpointRow
                        vllmModelRow
                        vllmKeyRow
                        vllmTestRow
                    }

                    section("Performance", "Your Mac: \(MachineInfo.summary). Higher = smarter but heavier.") {
                        HStack(spacing: 10) {
                            Image(systemName: "sparkle.magnifyingglass").foregroundStyle(DS.Palette.accent)
                            Text("Recommended for your Mac: \(MachineInfo.recommendedMode.title)")
                                .font(.caption).foregroundStyle(.white.opacity(0.9))
                            Spacer()
                            Button { settings.applyRecommendedMode() } label: {
                                Text("Use")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(DS.Palette.accent, in: Capsule())
                                    .shadow(color: DS.Palette.accent.opacity(0.25), radius: 4, y: 1)
                            }
                            .buttonStyle(LuxPressStyle())
                        }
                        .padding(.horizontal, 14).padding(.vertical, 11)

                        ForEach(AppSettings.ResponseMode.allCases) { mode in
                            modeRow(mode)
                        }
                    }

                    section("Capabilities", nil) {
                        toggle("Image vision", "Understand images with qwen2.5vl", "eye", $settings.useVision)
                        toggle("Autonomous Mode",
                               "Agents can chain tasks, self-correct, and continue working with minimal input",
                               "sparkles",
                               $settings.autonomousMode)
                    }

                    section("Voice", nil) {
                        toggle("Auto-speak replies", "Read every answer aloud", "speaker.wave.2", $settings.autoSpeak)
                        speedRow
                        voiceRow
                        previewRow
                    }

                    section("Privacy", "Check your sharing preview before showing sensitive content.") {
                        toggle("Hide from screen capture", "Request window exclusion. Some capture tools may still include this window.", "eye.slash", $settings.hideFromCapture)
                        memoryRow
                    }

                    section("Status", nil) {
                        statusRow("Ollama server", ollamaUp)
                        statusRow("Vision model (qwen2.5vl)", hasVision)

                        statusRow("Coding model (any qwen2.5-coder)", hasCoder)
                    }
                }
                .padding(24)
                .frame(maxWidth: 520)
            }
        }
        .frame(width: 560, height: 640)
        .preferredColorScheme(.dark)
        .onAppear { withAnimation(DS.Motion.smooth) { appeared = true } }
        .sheet(isPresented: $showMemory) { MemoryView() }
        .task {

            var ranActiveBrainTestOnce = false
            while !Task.isCancelled {

                async let up      = OllamaClient.isUp()
                async let vision  = OllamaClient.hasModel(OllamaClient.visionModel)
                async let active  = OllamaClient.activeCodeModel()
                async let unc     = OllamaClient.hasModel(OllamaClient.uncensoredModel)
                let (u, v, a, uc) = await (up, vision, active, unc)

                if Task.isCancelled { break }
                ollamaUp  = u
                hasVision = v
                hasCoder  = (a != nil)
                hasUncensored = uc
                if !ranActiveBrainTestOnce, activeBrainIsLocal {
                    await testActiveBrain()
                    ranActiveBrainTestOnce = true
                }
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
        }
        .onChange(of: settings.brainPreference) { _, _ in
            activeBrain.invalidate()
            if activeBrainIsLocal { Task { await testActiveBrain() } }
        }
    }

    private var header: some View {
        HStack(spacing: DS.Space.md) {

            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous)
                    .fill(DS.Gradient.brand)
                    .frame(width: 36, height: 36)
                    .dsShadow(DS.Elevation.accentGlow(0.38))
                    .overlay(
                        RoundedRectangle(cornerRadius: DS.Radius.chip, style: .continuous)
                            .stroke(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.02)],
                                                   startPoint: .top, endPoint: .bottom),
                                    lineWidth: 0.75)
                    )
                if reduceMotion {

                    Image(systemName: "gear")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.white)
                } else {
                    KeyframeAnimator(initialValue: CGFloat(1.0), trigger: appeared) { scale in
                        Image(systemName: "gear")
                            .font(.system(size: 16, weight: .bold))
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
            VStack(alignment: .leading, spacing: 2) {
                Text("Settings")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Eyebrow(text: "App Configuration")
            }
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "xmark.circle.fill").font(.system(size: 20)).foregroundStyle(.secondary)
            }.buttonStyle(.plain).help("Close").accessibilityLabel("Close")
        }
    }

    @ViewBuilder
    private func section<Content: View>(_ title: String, _ subtitle: String?, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {

            Text(title.uppercased())
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(1.2)
                .foregroundStyle(DS.Palette.textSecondary)

                .accessibilityAddTraits(.isHeader)
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(DS.Palette.textSecondary)
            }
            VStack(spacing: 1) { content() }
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
    }

    private func modeRow(_ mode: AppSettings.ResponseMode) -> some View {
        let sel = settings.responseMode == mode
        return Button { settings.responseMode = mode } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: DS.Radius.well, style: .continuous)
                        .fill(DS.Palette.accent.opacity(sel ? 0.18 : 0.09))
                        .frame(width: 26, height: 26)
                    Image(systemName: mode.icon)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(sel ? DS.Palette.accent : .secondary)
                }
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.well, style: .continuous)
                    .stroke(LinearGradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0.04)],
                                           startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
                VStack(alignment: .leading, spacing: 1) {
                    Text(mode.title).font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                    Text(mode.detail).font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                if sel {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(DS.Palette.successSoft)
                        .transition(.opacity.combined(with: .scale(scale: 0.6)))
                }
            }
            .animation(DS.Motion.snappy, value: sel)
            .padding(.horizontal, 14).padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func brainReady(_ pref: BrainPreference) -> Bool {
        brainReadiness.ready(pref)
    }

    private var brainReadiness: BrainReadiness {
        BrainReadiness(
            ollamaUp: ollamaUp,
            hasCoder: hasCoder,
            customModelNamed: !settings.customModelName
                .trimmingCharacters(in: .whitespaces).isEmpty,
            hasUncensored: hasUncensored,
            unslothConfigured: UnslothStudio.isConfigured,
            vllmConfigured: VLLM.isConfigured
        )
    }

    /// Compact selectable cell for the Brain picker grid. Replaces the old
    /// full-width `brainRow` — a 3-column adaptive grid keeps the selectable
    /// brains glanceable without a long scroll (the list was much longer before
    /// paid providers were hidden — see `selectableCases`). The full subtitle
    /// text moves to a `.help(...)` tooltip so detail isn't lost, just on hover.
    // MARK: - MLX standalone engine row

    private var mlxEngineRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "cpu.fill")
                .foregroundStyle(DS.Palette.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("Standalone on-device engine")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Text(mlxStatusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.opacity)
                    .animation(DS.Motion.smooth, value: mlxStatusText)
            }
            Spacer(minLength: 8)
            mlxStatusControl
        }
        .animation(DS.Motion.smooth, value: mlxState)
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .task(id: "mlx-poll") {

            while !Task.isCancelled {
                mlxState = await MLXSalehmanEngine.shared.state
                let napNanos: UInt64 = {
                    if case .ready = mlxState { return 5_000_000_000 }
                    return 500_000_000
                }()
                try? await Task.sleep(nanoseconds: napNanos)
            }
        }
    }

    // MARK: - Custom MLX model folder row

    private var customMLXModelRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "folder.fill.badge.gearshape")
                .foregroundStyle(DS.Palette.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("Your fine-tuned MLX weights")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Text(customMLXSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 8)
            Button("Choose…") { pickMLXModelFolder() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel("Choose fine-tuned MLX model folder")
            if !settings.customMLXModelPath.isEmpty {
                Button("Clear") {
                    settings.customMLXModelPath = ""

                    Task { await MLXSalehmanEngine.shared.unload() }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel("Clear custom MLX model path")
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    private var customMLXSubtitle: String {
        let path = settings.customMLXModelPath
        if path.isEmpty {
            return "Using the default model. Click Choose… to point Salehman at a local folder of your fine-tuned weights (safetensors + tokenizer + config.json)."
        }
        return path
    }

    private func pickMLXModelFolder() {
        let panel = NSOpenPanel()
        panel.title = "Pick the folder with your fine-tuned MLX weights"
        panel.prompt = "Use Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        if panel.runModal() == .OK, let url = panel.url {
            settings.customMLXModelPath = url.path

            Task { await MLXSalehmanEngine.shared.unload() }
        }
    }

    private var mlxStatusText: String {
        switch mlxState {
        case .unavailable(let reason): return reason
        case .downloading(let p):      return String(format: "Downloading… %.0f%%", p * 100)
        case .loading:                 return "Loading into memory…"
        case .ready:                   return "Ready — runs standalone, no Ollama needed"
        }
    }

    @ViewBuilder private var mlxStatusControl: some View {
        if !MLXSalehmanEngine.isPackageLinked {

            Text("Add package")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(DS.Palette.warningSoft.opacity(0.22), in: Capsule())
                .help("""
                Add MLX Swift Examples via Xcode → File → Add Package Dependencies:
                https://github.com/ml-explore/mlx-swift-examples

                Then add the MLXLLM and MLXLMCommon products to the "Salehman AI" target.
                Rebuild, then tap "Download Model".
                """)
                .accessibilityLabel("Add MLX-Swift package in Xcode")
        } else {
            switch mlxState {
            case .unavailable:
                Button { Task { await MLXSalehmanEngine.shared.downloadAndLoad() } } label: {
                    Text("Download Model")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(DS.Palette.accent, in: Capsule())
                        .shadow(color: DS.Palette.accent.opacity(0.25), radius: 4, y: 1)
                }
                .buttonStyle(LuxPressStyle())
                .accessibilityLabel("Download standalone Salehman model")

            case .downloading(let p):
                ProgressView(value: p)
                    .frame(width: 80)
                    .progressViewStyle(.linear)
                    .tint(DS.Palette.accent)
                    .transition(.opacity)

            case .loading:
                ProgressView()
                    .controlSize(.small)
                    .transition(.opacity)

            case .ready:
                Label("Ready", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(DS.Palette.successSoft)
                    .labelStyle(.titleAndIcon)
                    .transition(.opacity)
            }
        }
    }

    private static func isOrchestrationMode(_ pref: BrainPreference) -> Bool {
        pref == .auto
    }

    private func brainGridCell(_ pref: BrainPreference) -> some View {
        let selected = settings.brainPreference == pref
        let inRotation = settings.rotationBrains.contains(pref)
        let ready = brainReady(pref)

        let statusText = ready ? "Connected" : "Offline"
        let statusColor = ready ? DS.Palette.successSoft : DS.Palette.warningSoft
        return ZStack(alignment: .topLeading) {
        Button { settings.brainPreference = pref } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Group {
                        if Self.isOrchestrationMode(pref) {

                            Image(systemName: pref.icon)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(LinearGradient(
                                    colors: [Color(red: 0.62, green: 0.40, blue: 0.95), DS.Palette.accent],
                                    startPoint: .topLeading, endPoint: .bottomTrailing))
                        } else {
                            Image(systemName: pref.icon)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(selected ? DS.Palette.accent : .secondary)
                        }
                    }
                    .padding(.leading, 18)
                    Spacer()
                    Circle()
                        .fill(statusColor)
                        .frame(width: 8, height: 8)
                        .shadow(color: statusColor.opacity(0.5), radius: 3, y: 1)
                        .animation(DS.Motion.smooth, value: ready)
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(DS.Palette.successSoft)
                            .transition(.opacity.combined(with: .scale(scale: 0.6)))
                    }
                }
                Text(pref.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(statusText)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(statusColor)
                    .contentTransition(.opacity)
                    .animation(DS.Motion.smooth, value: ready)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                (selected ? DS.Palette.accent.opacity(0.15) : Color.white.opacity(0.05)),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(selected
                        ? LinearGradient(colors: [DS.Palette.accent.opacity(0.70),
                                                  DS.Palette.accent.opacity(0.20)],
                                         startPoint: .top, endPoint: .bottom)
                        : LinearGradient(colors: [Color.white.opacity(0.12),
                                                  Color.white.opacity(0.04)],
                                         startPoint: .top, endPoint: .bottom),
                            lineWidth: 1)
            )
            .contentShape(Rectangle())
            .animation(DS.Motion.snappy, value: selected)
        }
        .buttonStyle(.plain)
        .help(pref.subtitle)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(pref.title), \(statusText)")
        .accessibilityHint(pref.subtitle)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)

        Button { withAnimation(DS.Motion.snappy) { settings.toggleRotation(pref) } } label: {
            Image(systemName: inRotation ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(inRotation ? DS.Palette.accent : Color.white.opacity(0.35))
                .contentTransition(.symbolEffect(.replace))
                .animation(DS.Motion.smooth, value: inRotation)
                .padding(8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(inRotation ? "In rotation — click to remove" : "Add to rotation (cycle through ≥2 models)")
        .accessibilityLabel("\(pref.title) rotation")
        .accessibilityValue(inRotation ? "in rotation" : "not in rotation")
        .accessibilityAddTraits(.isButton)
        }
    }

    // MARK: - Unsloth Studio rows (local OpenAI-compatible server)

    private var unslothStudioEndpointRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "link").foregroundStyle(DS.Palette.accent)
            TextField("Endpoint URL (e.g. http://localhost:8000/v1)",
                      text: $settings.unslothStudioEndpoint)
                .textFieldStyle(.plain)
                .autocorrectionDisabled(true)
                .padding(8)
                .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous).stroke(DS.Palette.surfaceStroke, lineWidth: 1))
                .accessibilityLabel("Unsloth Studio endpoint URL")
            Button("Use :8000") {
                settings.unslothStudioEndpoint = "http://localhost:8000/v1"
            }
            .buttonStyle(.bordered).controlSize(.small)
            .accessibilityLabel("Fill with Unsloth Studio's default localhost URL")
            .help("Fill with Unsloth Studio's default localhost URL")
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
    }

    private var unslothStudioModelRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "shippingbox.fill").foregroundStyle(DS.Palette.accent)
            TextField("Model name (whatever your server has loaded — leave blank if unsure)",
                      text: $settings.unslothStudioModel)
                .textFieldStyle(.plain)
                .autocorrectionDisabled(true)
                .padding(8)
                .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous).stroke(DS.Palette.surfaceStroke, lineWidth: 1))
                .accessibilityLabel("Unsloth Studio model name")
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
    }

    private var unslothStudioTestRow: some View {
        HStack(spacing: 10) {
            Button {
                Task {
                    unslothStudioTesting = true

                    unslothStudioTestStatus = (await UnslothStudio.testConnection()) ?? ""
                    unslothStudioTesting = false
                }
            } label: {
                HStack(spacing: 6) {
                    if unslothStudioTesting {
                        ProgressView().controlSize(.small)
                            .transition(.opacity)
                    }
                    Text("Test connection")
                }
                .animation(DS.Motion.smooth, value: unslothStudioTesting)
            }
            .buttonStyle(.bordered).controlSize(.small)
            .disabled(unslothStudioTesting || settings.unslothStudioEndpoint.isEmpty)
            .accessibilityLabel("Test Unsloth Studio connection")

            if let status = unslothStudioTestStatus {
                Text(status.isEmpty ? "Connected ✓" : status)
                    .font(.caption)
                    .foregroundStyle(status.isEmpty ? DS.Palette.successSoft : DS.Palette.warningSoft)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    .transition(.opacity.combined(with: .offset(y: -4)))
            }
            Spacer(minLength: 0)
        }
        .animation(DS.Motion.smooth, value: unslothStudioTestStatus == nil)
        .padding(.horizontal, 14).padding(.vertical, 11)
    }

    // MARK: vLLM rows (keyless local OpenAI-compatible server)

    private var ollamaServerURLRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "server.rack").foregroundStyle(DS.Palette.accent)
            TextField("Ollama server URL (default: http://localhost:11434)",
                      text: $settings.ollamaServerURL)
                .textFieldStyle(.plain)
                .autocorrectionDisabled(true)
                .padding(8)
                .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous).stroke(DS.Palette.surfaceStroke, lineWidth: 1))
                .accessibilityLabel("Ollama server URL")
            Button("Localhost") {
                settings.ollamaServerURL = AppSettings.ollamaDefaultURL
            }
            .buttonStyle(.bordered).controlSize(.small)
            .accessibilityLabel("Reset Ollama URL to localhost")
            .help("Reset to the local Ollama (http://localhost:11434)")
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
    }

    private var vllmEndpointRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "link").foregroundStyle(DS.Palette.accent)
            TextField("Endpoint URL (e.g. http://localhost:8000/v1)",
                      text: $settings.vllmEndpoint)
                .textFieldStyle(.plain)
                .autocorrectionDisabled(true)
                .padding(8)
                .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous).stroke(DS.Palette.surfaceStroke, lineWidth: 1))
                .accessibilityLabel("vLLM endpoint URL")
            Button("Use :8000") {
                settings.vllmEndpoint = "http://localhost:8000/v1"
            }
            .buttonStyle(.bordered).controlSize(.small)
            .accessibilityLabel("Fill with vLLM's default localhost URL")
            .help("Fill with vLLM's default localhost URL")
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
    }

    private var vllmModelRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "shippingbox.fill").foregroundStyle(DS.Palette.accent)
            TextField("Model name (what you passed to `vllm serve` — leave blank if unsure)",
                      text: $settings.vllmModel)
                .textFieldStyle(.plain)
                .autocorrectionDisabled(true)
                .padding(8)
                .background(Color.white.opacity(0.09), in: RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.small, style: .continuous).stroke(DS.Palette.surfaceStroke, lineWidth: 1))
                .accessibilityLabel("vLLM model name")
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
    }

    private var vllmTestRow: some View {
        HStack(spacing: 10) {
            Button {
                Task {
                    vllmTesting = true
                    vllmTestStatus = (await VLLM.testConnection()) ?? ""
                    vllmTesting = false
                }
            } label: {
                HStack(spacing: 6) {
                    if vllmTesting {
                        ProgressView().controlSize(.small)
                            .transition(.opacity)
                    }
                    Text("Test connection")
                }
                .animation(DS.Motion.smooth, value: vllmTesting)
            }
            .buttonStyle(.bordered).controlSize(.small)
            .disabled(vllmTesting || settings.vllmEndpoint.isEmpty)
            .accessibilityLabel("Test vLLM connection")

            if let status = vllmTestStatus {
                Text(status.isEmpty ? "Connected ✓" : status)
                    .font(.caption)
                    .foregroundStyle(status.isEmpty ? DS.Palette.successSoft : DS.Palette.warningSoft)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    .transition(.opacity.combined(with: .offset(y: -4)))
            }
            Spacer(minLength: 0)
        }
        .animation(DS.Motion.smooth, value: vllmTestStatus == nil)
        .padding(.horizontal, 14).padding(.vertical, 11)
    }

    private var vllmKeyRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "key.fill").foregroundStyle(.secondary).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text("vLLM API key (optional)").font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                Text(vllmKeySaved
                     ? "Saved in macOS Keychain · sent to the configured local vLLM port when enabled"
                     : "Only needed if your local vLLM server requires a token.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            SecureField("token", text: $vllmKeyDraft)
                .textFieldStyle(.plain).frame(width: 140)
                .multilineTextAlignment(.trailing).foregroundStyle(.white)
                .accessibilityLabel("vLLM API key")
            Button("Save") {
                let trimmed = vllmKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                _ = KeychainStore.write(trimmed, to: .vllmAPIKey)
                vllmKeyDraft = ""
                vllmKeySaved = true
            }
            .buttonStyle(.bordered).controlSize(.small)
            .disabled(vllmKeyDraft.trimmingCharacters(in: .whitespaces).isEmpty)
            if vllmKeySaved {
                Button("Clear") {
                    _ = KeychainStore.delete(.vllmAPIKey)
                    vllmKeySaved = false
                }
                .buttonStyle(.bordered).controlSize(.small).tint(.red)
                .accessibilityLabel("Clear vLLM API key")
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .animation(DS.Motion.smooth, value: vllmKeySaved)
    }

    private var unslothStudioKeyRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "key.fill").foregroundStyle(.secondary).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text("Unsloth API key (optional)").font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                Text(unslothStudioKeySaved
                     ? "Saved in macOS Keychain · available only to the configured local server"
                     : "Only needed for the Claude Code env-var snippet — leave blank if you don't have one.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            SecureField("key-unsloth-…", text: $unslothStudioKeyDraft)
                .textFieldStyle(.plain).frame(width: 140)
                .multilineTextAlignment(.trailing).foregroundStyle(.white)
                .accessibilityLabel("Unsloth API key")
            Button("Save") {
                let trimmed = unslothStudioKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                _ = KeychainStore.write(trimmed, to: .unslothStudioAPIKey)
                unslothStudioKeyDraft = ""
                unslothStudioKeySaved = true
            }
            .buttonStyle(.bordered).controlSize(.small)
            .disabled(unslothStudioKeyDraft.trimmingCharacters(in: .whitespaces).isEmpty)
            if unslothStudioKeySaved {
                Button("Clear") {
                    _ = KeychainStore.delete(.unslothStudioAPIKey)
                    unslothStudioKeySaved = false
                }
                .buttonStyle(.bordered).controlSize(.small).tint(.red)
                .accessibilityLabel("Clear Unsloth API key")
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
        .animation(DS.Motion.smooth, value: unslothStudioKeySaved)
    }

    @ViewBuilder
    private func collapsibleGroup<Content: View>(
        _ title: String,
        configured: Int,
        total: Int,
        isExpanded: Binding<Bool>,
        @ViewBuilder _ content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(DS.Motion.snappy) { isExpanded.wrappedValue.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isExpanded.wrappedValue ? 90 : 0))
                    Text(title.uppercased())
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(configured)/\(total) set")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary.opacity(0.7))
                        .contentTransition(.numericText())
                        .animation(DS.Motion.smooth, value: configured)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Color.white.opacity(0.06), in: Capsule())
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded.wrappedValue {
                VStack(alignment: .leading, spacing: 14) { content() }
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    /// 14B-readiness status row under the custom-model-name field: is a model
    /// with the typed name (default "salehman") actually pulled in Ollama?
    /// Uses the SAME accessors the engine routes by (`customModelNameCurrent`,
    /// `OllamaClient.hasModel`), so what this row says is what the brain does.
    private var salehmanModelStatusRow: some View {
        HStack(spacing: 6) {
            switch localModelProbe {
            case .checking:
                ProgressView().controlSize(.small)
                    .transition(.opacity)
                Text("Checking for your local model…")
                    .font(.caption2).foregroundStyle(.secondary)
                    .transition(.opacity)
            case .installed(let name):
                Image(systemName: "checkmark.circle.fill").foregroundStyle(DS.Palette.successSoft)
                    .transition(.opacity)
                Text("\"\(name)\" is installed — Salehman's offline floor is ready.")
                    .font(.caption2).foregroundStyle(.secondary)
                    .transition(.opacity)
            case .missing(let name):
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(DS.Palette.warningSoft)
                    .transition(.opacity)
                Text("Ollama is running but has no \"\(name)\" model yet. When the fine-tuned GGUF lands, run the create command from its folder.")
                    .font(.caption2).foregroundStyle(.secondary)
                    .transition(.opacity)
                Button {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString("ollama create \(name) -f Modelfile", forType: .string)
                } label: { Image(systemName: "doc.on.doc") }
                    .buttonStyle(.bordered).controlSize(.small)
                    .help("Copy \"ollama create \(name) -f Modelfile\"")
                    .accessibilityLabel("Copy the ollama create command")
                    .transition(.opacity)
            case .ollamaDown:
                Image(systemName: "circle.dashed").foregroundStyle(.secondary)
                    .transition(.opacity)
                Text("Ollama isn't running — can't check for your local model.")
                    .font(.caption2).foregroundStyle(.secondary)
                    .transition(.opacity)
            }
            Spacer()
            Button {
                Task { await probeLocalModel() }
            } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.plain).foregroundStyle(.secondary)
                .help("Re-check").accessibilityLabel("Re-check local model status")
        }
        .animation(DS.Motion.smooth, value: localModelProbe)
        .padding(.horizontal, 14).padding(.bottom, 11)
        .task { await probeLocalModel() }
        .onChange(of: settings.customModelName) { Task { await probeLocalModel() } }
    }

    /// Probe Ollama for the model named in Settings. Cheap: `isUp` is a
    /// localhost ping and `hasModel` reads a 30s-cached model list.
    private func probeLocalModel() async {
        localModelProbe = .checking
        guard await OllamaClient.isUp() else { localModelProbe = .ollamaDown; return }
        let name = AppSettings.customModelNameCurrent
        localModelProbe = await OllamaClient.hasModel(name) ? .installed(name) : .missing(name)
    }

    /// Branch-aware cost: `.salehman` brain uses refine-only path (no fan-out),
    /// so its call count is `approxRefineCalls`, not `approxModelCalls`.
    private var effortCallsHint: String {
        let e = settings.salehmanEffort
        let n = settings.brainPreference == .salehman ? e.approxRefineCalls : e.approxModelCalls
        let calls = n == 0 ? "no extra calls" : "~\(n) extra model call\(n == 1 ? "" : "s")"
        return "\(e.subtitle) · \(calls)/reply"
    }

    private var effortRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "gauge.with.dots.needle.67percent")
                .foregroundStyle(.secondary).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text("Effort").font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                Text(effortCallsHint)
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            Picker("Effort", selection: $settings.salehmanEffort) {
                ForEach(Effort.allCases) { e in
                    Text(e.displayName).tag(e)
                }
            }
            .labelsHidden().pickerStyle(.menu).frame(width: 150)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
    }

    private var activeBrainStatusRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.seal.fill").foregroundStyle(DS.Palette.accent).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text("Is \"\(settings.brainPreference.title)\" working?")
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                Text(activeBrainIsLocal
                     ? "Live check — auto-pings the selected brain."
                     : "Tap ↻ to check (sends one small local request).")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            workingBadge(testing: activeBrain.testing, working: activeBrain.working)
            Button { Task { await testActiveBrain() } } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.bordered).controlSize(.small).disabled(activeBrain.testing)
            .help("Test the selected brain").accessibilityLabel("Test the selected brain")
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
    }

    private var activeBrainIsLocal: Bool {
        switch settings.brainPreference {
        case .auto, .ollama: return true
        default:             return false
        }
    }

    /// Ping the pinned brain and decide if it actually answered. Failure
    /// sentinels: an empty reply or the canonical off-message.
    private func testActiveBrain() async {

        let pinned = settings.brainPreference
        activeBrain.begin()
        let reply = await LocalLLM.generate("ping", maxTokens: 5)
        let working = BrainPing.verdict(reply: reply, offMessage: LocalLLM.offMessage)
        activeBrain.finish(verdict: working,
                           superseded: settings.brainPreference != pinned)
    }

    /// Reusable "is this brain actually working" badge: spinner while testing,
    /// then a green ✓ Working / red ✗ Not working / grey "Not tested".
    @ViewBuilder
    private func workingBadge(testing: Bool, working: Bool?) -> some View {
        HStack(spacing: 6) {
            if testing {
                ProgressView().controlSize(.mini)
                    .transition(.opacity)
                Text("Checking…").font(.caption2).foregroundStyle(.secondary)
                    .transition(.opacity)
            } else if let working {
                Image(systemName: working ? "checkmark.circle.fill" : "xmark.octagon.fill")
                    .foregroundStyle(working ? DS.Palette.successSoft : DS.Palette.warningSoft)
                    .contentTransition(.symbolEffect(.replace))
                    .animation(DS.Motion.smooth, value: working)
                    .transition(.opacity)
                Text(working ? "Working" : "Not working")
                    .font(.caption2).foregroundStyle(working ? DS.Palette.successSoft : DS.Palette.warningSoft)
                    .transition(.opacity)
            } else {
                Image(systemName: "circle.dashed").foregroundStyle(.secondary)
                    .transition(.opacity)
                Text("Not tested").font(.caption2).foregroundStyle(.secondary)
                    .transition(.opacity)
            }
        }
        .animation(DS.Motion.smooth, value: testing)
    }

    private func toggle(_ title: String, _ subtitle: String, _ icon: String, _ binding: Binding<Bool>) -> some View {
        HStack(spacing: 12) {

            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.well, style: .continuous)
                    .fill(DS.Palette.accent.opacity(0.12))
                    .frame(width: 26, height: 26)
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DS.Palette.accent)
            }
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.well, style: .continuous)
                .stroke(LinearGradient(colors: [Color.white.opacity(0.20), Color.white.opacity(0.04)],
                                       startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                Text(subtitle).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: binding).labelsHidden().toggleStyle(.switch).tint(DS.Palette.accent)
                .accessibilityLabel(title)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
    }

    // MARK: Voice rows
    private var speedRow: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.well, style: .continuous)
                    .fill(DS.Palette.accent.opacity(0.12))
                    .frame(width: 26, height: 26)
                Image(systemName: "speedometer")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DS.Palette.accent)
            }
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.well, style: .continuous)
                .stroke(LinearGradient(colors: [Color.white.opacity(0.20), Color.white.opacity(0.04)],
                                       startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
            VStack(alignment: .leading, spacing: 1) {
                Text("Speaking speed").font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                Text("How fast replies are read aloud").font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            Slider(value: $settings.speechRate, in: 0...1).frame(width: 150).tint(DS.Palette.accent)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
    }

    private var voiceRow: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.well, style: .continuous)
                    .fill(DS.Palette.accent.opacity(0.12))
                    .frame(width: 26, height: 26)
                Image(systemName: "person.wave.2")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(DS.Palette.accent)
            }
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.well, style: .continuous)
                .stroke(LinearGradient(colors: [Color.white.opacity(0.20), Color.white.opacity(0.04)],
                                       startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
            Text("Voice").font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
            Spacer()
            Picker("Voice", selection: $settings.speechVoiceID) {
                Text("Automatic").tag("")
                ForEach(voices, id: \.identifier) { v in
                    Text("\(v.name) (\(v.language))").tag(v.identifier)
                }
            }
            .labelsHidden().frame(width: 210)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
    }

    private var previewRow: some View {
        HStack {
            Spacer()
            Button {
                SpeechOut.shared.speak("Hi, this is how I'll sound when reading your replies.", id: UUID())
            } label: {
                Label("Preview voice", systemImage: "play.circle.fill")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.bordered).controlSize(.small).tint(DS.Palette.accent)
            Spacer()
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
    }

    private var memoryRow: some View {
        Button { showMemory = true } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: DS.Radius.well, style: .continuous)
                        .fill(DS.Palette.accent.opacity(0.12))
                        .frame(width: 26, height: 26)
                    Image(systemName: "brain")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(DS.Palette.accent)
                }
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.well, style: .continuous)
                    .stroke(LinearGradient(colors: [Color.white.opacity(0.20), Color.white.opacity(0.04)],
                                           startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Manage memory").font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                    Text("See and delete what Salehman AI remembers about you").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func statusRow(_ title: String, _ ok: Bool) -> some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: DS.Radius.well, style: .continuous)
                    .fill((ok ? DS.Palette.successSoft : DS.Palette.warningSoft).opacity(0.14))
                    .frame(width: 26, height: 26)
                Image(systemName: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ok ? DS.Palette.successSoft : DS.Palette.warningSoft)
                    .contentTransition(.symbolEffect(.replace))
                    .animation(DS.Motion.smooth, value: ok)
            }
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.well, style: .continuous)
                .stroke(LinearGradient(colors: [Color.white.opacity(0.20), Color.white.opacity(0.04)],
                                       startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
            Text(title).font(.system(size: 14)).foregroundStyle(.white)
            Spacer()
            Text(ok ? "Ready" : "Off").font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
    }
}

