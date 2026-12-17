import Foundation

enum SelfImprove {

    // MARK: - Project location

    nonisolated static let defaultRoot = FileManager.default.temporaryDirectory.appendingPathComponent("SalehmanExample-" + UUID().uuidString).path

    nonisolated static var projectRoot: String {
        UserDefaults.standard.string(forKey: "self_improve_project_root") ?? defaultRoot
    }

    nonisolated static var projectRootURL: URL { URL(fileURLWithPath: projectRoot) }

    // MARK: - Build

    nonisolated struct BuildError: Hashable {
        let file: String
        let line: Int
        let column: Int?
        let message: String
    }

    nonisolated static func parseErrors(_ output: String) -> [BuildError] {
        var seen = Set<BuildError>()
        var ordered: [BuildError] = []
        let pattern = #"^(/[^:\n]+\.(?:swift|m|mm|c|cpp|h)):(\d+):(?:(\d+):)?\s*error:\s*(.+)$"#
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else { return [] }
        let ns = output as NSString
        re.enumerateMatches(in: output, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
            guard let m else { return }
            let file = ns.substring(with: m.range(at: 1))
            let line = Int(ns.substring(with: m.range(at: 2))) ?? 0
            let colR = m.range(at: 3)
            let col: Int? = (colR.location != NSNotFound) ? Int(ns.substring(with: colR)) : nil
            let msg = ns.substring(with: m.range(at: 4))
            let err = BuildError(file: file, line: line, column: col, message: msg)
            if seen.insert(err).inserted { ordered.append(err) }
        }
        return ordered
    }

    // MARK: - Patch application

    /// Parses one `REPLACE_RANGE: a-b / WITH: ... / END` block and rewrites
    /// the file atomically. Returns true on success. Backs up first.
    nonisolated static func applyPatch(_ patch: String, to file: String) -> Bool {
        guard isInsideProject(file) else { return false }
        guard let original = try? String(contentsOfFile: file, encoding: .utf8) else { return false }
        var lines = original.components(separatedBy: "\n")

        guard let rangeMatch = patch.range(of: #"REPLACE_RANGE:\s*(\d+)\s*-\s*(\d+)"#,
                                           options: .regularExpression),
              let withRange = patch.range(of: "WITH:"),
              let endRange  = patch.range(of: "END", options: .backwards),
              withRange.upperBound <= endRange.lowerBound else {
            return false
        }

        let header = String(patch[rangeMatch])
        let nums = header.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
        guard nums.count >= 2 else { return false }
        let start = nums[0], end = nums[1]
        guard start >= 1, end >= start, end <= lines.count else { return false }

        let replacementBody = String(patch[withRange.upperBound..<endRange.lowerBound])
            .trimmingCharacters(in: CharacterSet.newlines)
        let replacementLines = replacementBody.components(separatedBy: "\n")

        backup(file: file, contents: original)
        lines.replaceSubrange((start - 1)...(end - 1), with: replacementLines)
        let final = lines.joined(separator: "\n")
        do {
            try final.write(toFile: file, atomically: true, encoding: .utf8)
            return true
        } catch {
            return false
        }
    }

    // MARK: - Safety

    /// True only when `file` resolves to something inside the configured
    /// project root. Prevents a hallucinated path from rewriting unrelated
    /// files on disk.
    nonisolated static func isInsideProject(_ file: String) -> Bool {

        let resolved = URL(fileURLWithPath: file).resolvingSymlinksInPath().standardizedFileURL.path
        let root = projectRootURL.resolvingSymlinksInPath().standardizedFileURL.path
        return resolved == root || resolved.hasPrefix(root + "/")
    }

    private nonisolated static let backupTimestamp: String = {
        let f = DateFormatter()

        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = .current
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: Date())
    }()

    nonisolated static var backupTimestampForTesting: String { backupTimestamp }

    nonisolated static var backupRoot: URL {
        if let custom = UserDefaults.standard.string(forKey: "self_improve_backup_root") {
            return URL(fileURLWithPath: custom)
        }
        return URL(fileURLWithPath: NSHomeDirectory())
            .appendingPathComponent(".salehman_ai_self_improve_backups")
    }

    /// Copies the pre-edit contents into a per-run timestamped folder. A single
    /// folder is reused for the whole loop so all edits from one invocation
    /// land together.
    nonisolated static func backup(file: String, contents: String) {
        let backupDir = backupRoot.appendingPathComponent(backupTimestamp)
        try? FileManager.default.createDirectory(at: backupDir, withIntermediateDirectories: true)
        let dest = backupDir.appendingPathComponent(URL(fileURLWithPath: file).lastPathComponent)

        guard !FileManager.default.fileExists(atPath: dest.path) else { return }
        try? contents.write(to: dest, atomically: true, encoding: .utf8)
    }
}
