import SwiftUI
import Combine
import AppKit

@MainActor
final class CommandApprovalCenter: ObservableObject {
    static let shared = CommandApprovalCenter()

    struct Pending: Identifiable {
        let id = UUID()
        let command: String
        let resume: (Bool) -> Void
    }

    @Published var pending: Pending?

    @Published var confirmationEnabled: Bool {
        didSet { UserDefaults.standard.set(confirmationEnabled, forKey: Self.key) }
    }

    private var sessionBypass = false
    private var resignActiveObserver: NSObjectProtocol?

    private static let key = "confirmCommandsEnabled"

    private init() {

        if UserDefaults.standard.object(forKey: Self.key) == nil {
            self.confirmationEnabled = true
        } else {
            self.confirmationEnabled = UserDefaults.standard.bool(forKey: Self.key)
        }

        resignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }

            Task { @MainActor in self.sessionBypass = false }
        }
    }

    isolated deinit {
        if let resignActiveObserver { NotificationCenter.default.removeObserver(resignActiveObserver) }
    }

    func requestApproval(_ command: String) async -> Bool {

        if AppSettings.shared.unrestrictedTools { return true }

        if !confirmationEnabled { return true }

        if ToolPolicy.CommandRisk.isDefinitelySafe(command) { return true }

        if sessionBypass && !ToolPolicy.CommandRisk.looksRisky(command) { return true }
        return await withCheckedContinuation { continuation in
            self.pending = Pending(command: command) { approved in
                continuation.resume(returning: approved)
            }
        }
    }

    /// User tapped Run (once) or Cancel.
    func resolve(_ approved: Bool) {
        let p = pending
        pending = nil
        p?.resume(approved)
    }

    func alwaysAllow() {
        sessionBypass = true
        resolve(true)
    }

}
