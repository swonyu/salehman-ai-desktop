import SwiftUI
import Combine
import AppKit

/// Central, persisted settings the user controls from the Settings panel.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    enum ResponseMode: String, CaseIterable, Identifiable {
        case fast, balanced, full
        var id: String { rawValue }
        var title: String {
            switch self {
            case .fast: return "Low"
            case .balanced: return "Balanced"
            case .full: return "Maximum"
            }
        }
        var detail: String {
            switch self {
            case .fast: return "Lightest load · 1 agent · instant replies"
            case .balanced: return "Medium load · 2 agents · streamed & polished"
            case .full: return "Heaviest · all 15 agents · best on powerful Macs"
            }
        }
        var icon: String {
            switch self {
            case .fast: return "leaf.fill"
            case .balanced: return "gauge.medium"
            case .full: return "bolt.fill"
            }
        }
    }

    @Published var brainPreference: BrainPreference {
        didSet { UserDefaults.standard.set(brainPreference.rawValue, forKey: Keys.brainPreference) }
    }

    @Published var customModelName: String {
        didSet { UserDefaults.standard.set(customModelName, forKey: Keys.customModel) }
    }

    @Published var customMLXModelPath: String {
        didSet { UserDefaults.standard.set(customMLXModelPath, forKey: Keys.customMLXModelPath) }
    }

    @Published var unslothStudioEndpoint: String {
        didSet { UserDefaults.standard.set(unslothStudioEndpoint, forKey: Keys.unslothStudioEndpoint) }
    }

    @Published var unslothStudioModel: String {
        didSet { UserDefaults.standard.set(unslothStudioModel, forKey: Keys.unslothStudioModel) }
    }

    @Published var ollamaServerURL: String {
        didSet { UserDefaults.standard.set(ollamaServerURL, forKey: Keys.ollamaServerURL) }
    }

    @Published var vllmEndpoint: String {
        didSet { UserDefaults.standard.set(vllmEndpoint, forKey: Keys.vllmEndpoint) }
    }
    /// Model id passed to vLLM's OpenAI-compatible `{"model": …}` body. vLLM
    /// typically serves a single model; blank falls back to a `"local"` sentinel.
    @Published var vllmModel: String {
        didSet { UserDefaults.standard.set(vllmModel, forKey: Keys.vllmModel) }
    }
    /// Brains the user checked (✓) for ROTATION. When ≥2 are selected the app
    /// cycles to the next one on each sent message (`advanceRotation`). Persisted
    /// as raw values; list order IS the rotation order.
    @Published var rotationBrains: [BrainPreference] {
        didSet { UserDefaults.standard.set(rotationBrains.map(\.rawValue), forKey: Keys.rotationBrains) }
    }
    @Published var responseMode: ResponseMode { didSet { UserDefaults.standard.set(responseMode.rawValue, forKey: "set_responseMode") } }
    @Published var autoSpeak: Bool    { didSet { UserDefaults.standard.set(autoSpeak, forKey: Keys.autoSpeak) } }

    @Published var speechRate: Double { didSet { UserDefaults.standard.set(speechRate, forKey: Keys.speechRate) } }
    /// Selected voice identifier; empty = automatic (by language).
    @Published var speechVoiceID: String { didSet { UserDefaults.standard.set(speechVoiceID, forKey: Keys.speechVoiceID) } }
    @Published var webAccess: Bool    { didSet { UserDefaults.standard.set(webAccess, forKey: Keys.webAccess) } }
    @Published var useVision: Bool    { didSet { UserDefaults.standard.set(useVision, forKey: Keys.vision) } }
    @Published var autonomousMode: Bool { didSet { UserDefaults.standard.set(autonomousMode, forKey: Keys.autonomousMode) } }

    @Published var offlineOnly: Bool { didSet { UserDefaults.standard.set(offlineOnly, forKey: Keys.offlineOnly) } }
    @Published var hideFromCapture: Bool {
        didSet { UserDefaults.standard.set(hideFromCapture, forKey: Keys.hideCapture); applyCapturePrivacy() }
    }

    @Published var unrestrictedTools: Bool {
        didSet {
            UserDefaults.standard.set(unrestrictedTools, forKey: Keys.unrestrictedTools)
            if unrestrictedTools && privateMode { privateMode = false }
        }
    }

    @Published var privateMode: Bool {
        didSet {
            UserDefaults.standard.set(privateMode, forKey: Keys.privateMode)
            if privateMode {
                if unrestrictedTools { unrestrictedTools = false }
                if !offlineOnly { offlineOnly = true }
                if !hideFromCapture { hideFromCapture = true }
            }
        }
    }

    @Published var salehmanLeader: Bool {
        didSet { UserDefaults.standard.set(salehmanLeader, forKey: Keys.salehmanLeader) }
    }

    /// Self-improvement loop: after Salehman answers, a self-critic pass analyses
    /// the reply and Salehman revises it via `SelfCritique.refine`. Smarter replies,
    /// but ~2–3× slower — **default OFF for speed**; turn ON for max-quality
    /// single answers.
    @Published var salehmanRefine: Bool {
        didSet { UserDefaults.standard.set(salehmanRefine, forKey: Keys.salehmanRefine) }
    }

    @Published var salehmanEffort: Effort {
        didSet { UserDefaults.standard.set(salehmanEffort.rawValue, forKey: Keys.salehmanEffort) }
    }

    @Published var autoContinue: Bool {
        didSet { UserDefaults.standard.set(autoContinue, forKey: Keys.autoContinue) }
    }

    enum Keys {
        nonisolated static let autoSpeak = "set_autoSpeak"
        nonisolated static let webAccess = "set_webAccess"
        nonisolated static let vision    = "set_useVision"
        nonisolated static let autonomousMode = "set_autonomousMode"
        nonisolated static let offlineOnly    = "set_offlineOnly"
        nonisolated static let hideCapture = "set_hideCapture"
        nonisolated static let unrestrictedTools = "set_unrestrictedTools"
        nonisolated static let salehmanLeader    = "set_salehmanLeader"
        nonisolated static let salehmanRefine    = "set_salehmanRefine"
        nonisolated static let salehmanEffort    = "set_salehmanEffort"
        nonisolated static let autoContinue      = "set_autoContinue"
        nonisolated static let privateMode       = "set_privateMode"
        nonisolated static let speechRate = "set_speechRate"
        nonisolated static let speechVoiceID = "set_speechVoiceID"
        nonisolated static let brainPreference = "set_brainPreference"
        nonisolated static let customModel        = "set_customModelName"
        nonisolated static let customMLXModelPath = "set_customMLXModelPath"
        nonisolated static let unslothStudioEndpoint = "set_unslothStudioEndpoint"
        nonisolated static let unslothStudioModel    = "set_unslothStudioModel"
        nonisolated static let vllmEndpoint = "set_vllmEndpoint"
        nonisolated static let vllmModel    = "set_vllmModel"
        nonisolated static let ollamaServerURL = "set_ollamaServerURL"
        nonisolated static let rotationBrains  = "set_rotationBrains"
    }

    nonisolated static var customMLXModelPathCurrent: String {
        (UserDefaults.standard.string(forKey: Keys.customMLXModelPath) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated static var customModelNameCurrent: String {
        (UserDefaults.standard.string(forKey: Keys.customModel) ?? "salehman")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated static var unslothStudioEndpointCurrent: String {
        (UserDefaults.standard.string(forKey: Keys.unslothStudioEndpoint) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Nonisolated read of the model id passed to the local server.
    /// Falls back to a harmless `"local"` sentinel when the user leaves it
    /// blank — most single-model servers ignore the field anyway.
    nonisolated static var unslothStudioModelCurrent: String {
        let stored = (UserDefaults.standard.string(forKey: Keys.unslothStudioModel) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return stored.isEmpty ? "local" : stored
    }

    /// Nonisolated reads for the vLLM endpoint + model (mirrors Unsloth Studio).
    nonisolated static var vllmEndpointCurrent: String {
        (UserDefaults.standard.string(forKey: Keys.vllmEndpoint) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    nonisolated static var vllmModelCurrent: String {
        let stored = (UserDefaults.standard.string(forKey: Keys.vllmModel) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return stored.isEmpty ? "local" : stored
    }

    /// Nonisolated read of the Ollama base URL — trimmed, trailing slash stripped, and
    /// falling back to localhost when blank so a stray space or empty field can never
    /// produce a malformed request. Single source of truth for `OllamaClient.base`.
    nonisolated static let ollamaDefaultURL = "http://localhost:11434"
    nonisolated static var ollamaBaseURLCurrent: String {
        var s = (UserDefaults.standard.string(forKey: Keys.ollamaServerURL) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        if s.isEmpty { return ollamaDefaultURL }

        let lower = s.lowercased()
        if !lower.hasPrefix("http://"), !lower.hasPrefix("https://") { s = "http://" + s }
        return s
    }

    /// Rotation mode is active when the user checked ≥2 brains to cycle through.
    var isRotating: Bool { rotationBrains.count >= 2 }

    /// Toggle a brain's membership in the rotation set (✓ in the Brain grid).
    /// List order = rotation order.
    func toggleRotation(_ pref: BrainPreference) {
        if let i = rotationBrains.firstIndex(of: pref) { rotationBrains.remove(at: i) }
        else { rotationBrains.append(pref) }
    }

    /// Advance the active brain to the NEXT model in the rotation set. Called once
    /// per sent message when rotation is active. Mutating `brainPreference` reuses
    /// the entire single-pin routing — and the highlighted Brain cell visibly
    /// moves so the user can see the rotation happening.
    func advanceRotation() {
        guard isRotating else { return }
        if let i = rotationBrains.firstIndex(of: brainPreference) {
            brainPreference = rotationBrains[(i + 1) % rotationBrains.count]
        } else {
            brainPreference = rotationBrains[0]
        }
    }

    nonisolated static var salehmanLeaderEnabled: Bool { boolDefaultTrue(Keys.salehmanLeader) }
    nonisolated static var salehmanRefineEnabled: Bool { UserDefaults.standard.bool(forKey: Keys.salehmanRefine) }
    /// Thread-safe read of the Effort dial (validate-or-default, like the
    /// `*ModelCurrent` accessors) so the answer path reads it off the main actor.
    nonisolated static var salehmanEffortCurrent: Effort {
        Effort(rawValue: UserDefaults.standard.string(forKey: Keys.salehmanEffort) ?? "") ?? .instant
    }
    /// Auto-continue switch (defaults ON) — read off-main by the chat send loop.
    nonisolated static var autoContinueEnabled: Bool { boolDefaultTrue(Keys.autoContinue) }

    /// Thread-safe read of the Offline / Local-Only switch so `ToolPolicy` can
    /// gate the external tools from outside the main actor. Defaults OFF (opt-in).
    nonisolated static var isOfflineOnly: Bool { UserDefaults.standard.object(forKey: Keys.offlineOnly) == nil || UserDefaults.standard.bool(forKey: Keys.offlineOnly) }

    nonisolated static var unrestrictedToolsEnabled: Bool { false }

    func applyCapturePrivacy() {
        let type: NSWindow.SharingType = hideFromCapture ? .none : .readOnly
        for window in NSApplication.shared.windows { window.sharingType = type }
    }

    private var captureObservers: [NSObjectProtocol] = []

    private func installCaptureObservers() {
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            NSWindow.didBecomeKeyNotification,
            NSWindow.didBecomeMainNotification,
            NSWindow.didChangeScreenNotification,
            NSWindow.didChangeOcclusionStateNotification,
            NSWindow.didExposeNotification,
        ]
        for name in names {
            let obs = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }

                    self.applyCapturePrivacy()
                }
            }
            captureObservers.append(obs)
        }
    }

    private init() {
        let d = UserDefaults.standard
        responseMode = ResponseMode(rawValue: d.string(forKey: "set_responseMode") ?? "fast") ?? .fast
        autoSpeak    = d.object(forKey: Keys.autoSpeak) == nil ? false : d.bool(forKey: Keys.autoSpeak)
        speechRate   = d.object(forKey: Keys.speechRate) == nil ? 0.5 : d.double(forKey: Keys.speechRate)
        speechVoiceID = d.string(forKey: Keys.speechVoiceID) ?? ""
        webAccess    = false
        useVision    = AppSettings.boolDefaultTrue(Keys.vision)
        autonomousMode = d.bool(forKey: Keys.autonomousMode)
        offlineOnly    = d.object(forKey: Keys.offlineOnly) == nil || d.bool(forKey: Keys.offlineOnly)
        hideFromCapture = d.bool(forKey: Keys.hideCapture)
        unrestrictedTools = d.bool(forKey: Keys.unrestrictedTools)
        salehmanLeader = AppSettings.boolDefaultTrue(Keys.salehmanLeader)
        salehmanRefine  = UserDefaults.standard.bool(forKey: Keys.salehmanRefine)
        salehmanEffort = Effort(rawValue: d.string(forKey: Keys.salehmanEffort) ?? "") ?? .instant
        autoContinue = AppSettings.boolDefaultTrue(Keys.autoContinue)
        privateMode = d.bool(forKey: Keys.privateMode)

        let savedBrain = BrainPreference(rawValue: d.string(forKey: Keys.brainPreference) ?? "") ?? .salehman
        let normalizedBrain = BrainPreference.selectableCases.contains(savedBrain) ? savedBrain : .salehman
        if normalizedBrain != savedBrain { d.set(normalizedBrain.rawValue, forKey: Keys.brainPreference) }
        brainPreference = normalizedBrain
        customModelName = d.string(forKey: Keys.customModel) ?? "salehman"
        customMLXModelPath = d.string(forKey: Keys.customMLXModelPath) ?? ""
        unslothStudioEndpoint = d.string(forKey: Keys.unslothStudioEndpoint) ?? ""
        unslothStudioModel    = d.string(forKey: Keys.unslothStudioModel)    ?? ""
        vllmEndpoint = d.string(forKey: Keys.vllmEndpoint) ?? ""
        vllmModel    = d.string(forKey: Keys.vllmModel)    ?? ""
        ollamaServerURL = d.string(forKey: Keys.ollamaServerURL) ?? AppSettings.ollamaDefaultURL
        rotationBrains = (d.array(forKey: Keys.rotationBrains) as? [String] ?? []).compactMap(BrainPreference.init(rawValue:))
        installCaptureObservers()
    }

    nonisolated static var brainPreferenceCurrent: BrainPreference {
        let raw = UserDefaults.standard.string(forKey: Keys.brainPreference) ?? ""
        return BrainPreference(rawValue: raw) ?? .salehman
    }

    /// Thread-safe reads for tools running off the main actor.
    nonisolated static func boolDefaultTrue(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) == nil ? true : UserDefaults.standard.bool(forKey: key)
    }

    func applyRecommendedMode() { responseMode = MachineInfo.recommendedMode }
}

nonisolated enum BrainPreference: String, CaseIterable, Identifiable {
    case auto, ollama
    case salehman
    case unslothStudio
    case vllm
    case uncensored

    var id: String { rawValue }

    /// The app is local-only — there are no paid cloud brains, so this is always
    /// false. Kept so the Brain grid and Settings can consult one source of truth.
    var isPaid: Bool { false }

    static var selectableCases: [BrainPreference] { [.salehman, .auto, .unslothStudio, .uncensored] }

    var title: String {
        switch self {
        case .auto:        return "Auto"
        case .ollama:      return "Ollama qwen-coder"
        case .salehman:    return "Salehman AI"
        case .unslothStudio: return "Custom server (local / cloud GPU)"
        case .vllm:          return "vLLM (local server)"
        case .uncensored:    return "Uncensored (Local · web)"
        }
    }
    var subtitle: String {
        switch self {
        case .auto:        return "Local-first · Ollama qwen-coder when reachable"
        case .ollama:      return "Local · qwen2.5-coder:7b · honors response mode (full = 15 agents)"
        case .salehman:    return "Your own model — vLLM (RunPod or local), Unsloth Studio, on-device MLX, or Ollama. Resolution order: vLLM → Unsloth Studio → MLX → Ollama. No third-party cloud."
        case .unslothStudio: return "Your fine-tune on a FREE cloud GPU (Kaggle/Colab → Ollama → cloudflared URL) or any local OpenAI-compatible server. Set the endpoint + model in Settings · no key needed"
        case .vllm:          return "Local · high-throughput vLLM server over OpenAI-compatible HTTP (`vllm serve`, :8000/v1) · no key needed"
        case .uncensored:    return "Unfiltered local model via Ollama — small (~3B), on-device, free, no key. Can use web search to find anything online (lawful personal use). Pull it: `ollama pull \(OllamaClient.uncensoredModel)`"
        }
    }
    var icon: String {
        switch self {
        case .auto:        return "sparkles"
        case .ollama:      return "cpu"
        case .salehman:    return "brain.head.profile"
        case .unslothStudio: return "server.rack"
        case .vllm:          return "speedometer"
        case .uncensored:    return "eye.trianglebadge.exclamationmark.fill"
        }
    }
}

enum MachineInfo {
    static var memoryGB: Int {
        Int((Double(ProcessInfo.processInfo.physicalMemory) / Double(ByteConstants.bytesPerGB)).rounded())
    }
    static var cores: Int { ProcessInfo.processInfo.processorCount }

    static var summary: String { "\(memoryGB) GB RAM · \(cores) cores" }

    static var recommendedMode: AppSettings.ResponseMode {
        if memoryGB >= 24 && cores >= 10 { return .full }
        if memoryGB >= 16 { return .balanced }
        return .fast
    }
}
