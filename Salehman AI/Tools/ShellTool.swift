import Foundation

enum Shell {

    nonisolated struct Result {
        let exitCode: Int32
        let output: String
        let timedOut: Bool
    }

    private nonisolated(unsafe) static var _workingDirectory: URL?
    private nonisolated static let wdLock = NSLock()
    nonisolated static var workingDirectory: URL? {
        get { wdLock.lock(); defer { wdLock.unlock() }; return _workingDirectory }
        set { wdLock.lock(); defer { wdLock.unlock() }; _workingDirectory = newValue }
    }

    nonisolated static func isBlocked(_ command: String) -> String? {

        return ToolPolicy.CommandRisk.isBlocked(command)
    }

    nonisolated static func run(_ command: String, timeout: TimeInterval = 60) -> Result {
        Result(exitCode: 126, output: "Process execution is disabled in this edition.", timedOut: false)
    }

    nonisolated static func runApproved(_ command: String) async -> String {
        "Process execution is disabled in this edition."
    }
}

private nonisolated final class OutputCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var _data = Data()
    func append(_ chunk: Data) {
        lock.lock(); _data.append(chunk); lock.unlock()
    }
    var data: Data {
        lock.lock(); defer { lock.unlock() }
        return _data
    }
}

private nonisolated final class AtomicBool: @unchecked Sendable {
    private let lock = NSLock()
    private var _value = false
    var value: Bool {
        lock.lock(); defer { lock.unlock() }
        return _value
    }
    func set(_ newValue: Bool) {
        lock.lock(); defer { lock.unlock() }
        _value = newValue
    }
}

