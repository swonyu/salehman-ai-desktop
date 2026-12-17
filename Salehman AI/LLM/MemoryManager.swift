import Foundation
#if canImport(Combine)
import Combine
#endif

nonisolated enum ByteConstants {

    static let bytesPerGB = 1_073_741_824
}

actor MemoryManager {
    static let shared = MemoryManager()

    // MARK: - Public surface

    enum Pressure: Int, Comparable, Sendable {
        case normal = 0, warning = 1, critical = 2
        static func < (a: Pressure, b: Pressure) -> Bool { a.rawValue < b.rawValue }
    }

    enum Thermal: Int, Comparable, Sendable {
        case nominal = 0, fair = 1, serious = 2, critical = 3
        static func < (a: Thermal, b: Thermal) -> Bool { a.rawValue < b.rawValue }

        init(_ state: ProcessInfo.ThermalState) {
            switch state {
            case .nominal:  self = .nominal
            case .fair:     self = .fair
            case .serious:  self = .serious
            case .critical: self = .critical
            @unknown default: self = .nominal
            }
        }
    }

    func concurrencyLimit() -> Int {
        Self.concurrencyLimit(pressure: pressure, thermal: thermal, physicalGB: physicalGB)
    }

    /// Background eviction hook — call when entering low-memory states. Tells
    /// Ollama to drop loaded models from RAM immediately.
    func evictOllamaIfNeeded() async {
        guard pressure >= .warning else { return }
        await OllamaClient.unloadAll()
    }

    // MARK: - Pure policy (testable without OS signals)

    /// Pure mapping `(pressure, thermal, RAM)` → max concurrent agents.
    /// Kept `static` so the unit tests can drive it directly.
    nonisolated static func concurrencyLimit(pressure: Pressure,
                                             thermal: Thermal,
                                             physicalGB: Int) -> Int {

        if pressure >= .critical || thermal >= .critical { return 1 }
        if pressure >= .warning  || thermal >= .serious  { return 1 }
        if thermal == .fair                              { return 2 }

        if physicalGB >= 24 { return 4 }
        if physicalGB >= 16 { return 2 }
        return 1
    }

    nonisolated static func shouldRefuseHeavyModel(pressure: Pressure,
                                                   thermal: Thermal,
                                                   physicalGB: Int) -> Bool {
        if physicalGB < 24      { return true }
        if pressure >= .warning { return true }
        if thermal  >= .serious { return true }
        return false
    }

    // MARK: - Raw signal state (actor-isolated)

    private var pressure: Pressure = .normal
    private var thermal:  Thermal  = .nominal
    private let physicalGB: Int

    // MARK: - OS subscriptions

    private let pressureSource: DispatchSourceMemoryPressure

    nonisolated(unsafe) private var thermalObserver: NSObjectProtocol?

    private init() {
        let gb = Int((Double(ProcessInfo.processInfo.physicalMemory) / Double(ByteConstants.bytesPerGB)).rounded())
        self.physicalGB = max(gb, 1)
        self.thermal    = Thermal(ProcessInfo.processInfo.thermalState)

        self.pressureSource = DispatchSource.makeMemoryPressureSource(
            eventMask: [.warning, .critical],
            queue: DispatchQueue.global(qos: .utility))

        self.pressureSource.setEventHandler { [weak self] in
            guard let self else { return }
            let raw = self.pressureSource.data
            let next: Pressure
            if raw.contains(.critical)     { next = .critical }
            else if raw.contains(.warning) { next = .warning  }
            else                           { next = .normal   }
            Task { await self.applyPressure(next) }
        }
        self.pressureSource.resume()

        self.thermalObserver = NotificationCenter.default.addObserver(
            forName: ProcessInfo.thermalStateDidChangeNotification,
            object: nil, queue: nil) { [weak self] _ in
                guard let self else { return }
                let next = Thermal(ProcessInfo.processInfo.thermalState)
                Task { await self.applyThermal(next) }
            }
    }

    // MARK: - Mutators (single coherent entry point per signal)

    private func applyPressure(_ next: Pressure) {
        guard next != pressure else { return }
        pressure = next

        if pressure >= .warning {
            Task { await self.evictOllamaIfNeeded() }
        }
    }

    private func applyThermal(_ next: Thermal) {
        thermal = next
    }
}
