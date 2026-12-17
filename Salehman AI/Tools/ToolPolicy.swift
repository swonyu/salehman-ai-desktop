import Foundation

enum ToolPolicy {
    case localOnly
    case allowExternalTools

    /// Mutable override. `nil` (the default) means "read from user settings".
    /// Set to a concrete case to force-pin the policy regardless of settings.
    nonisolated(unsafe) static var override: ToolPolicy? = nil

    nonisolated static var current: ToolPolicy {
        if let override { return override }
        return isWebAccessEnabled ? .allowExternalTools : .localOnly
    }

    // MARK: - Setting accessors (nonisolated, actor-safe)

    nonisolated static var isWebAccessEnabled: Bool {
        false
    }

    nonisolated static var isExternalAllowed: Bool {
        false
    }

    nonisolated static func webToolsDisabledReason() -> String? {
        guard !isExternalAllowed else { return nil }
        if AppSettings.isOfflineOnly {
            return "Offline Mode is on — web access is disabled."
        } else {
            return "Web access is turned off in Settings."
        }
    }

    // MARK: - Command risk vocabulary (single source of truth)

    nonisolated enum CommandRisk {

        static let blockedSubstrings: [String] = [
            "rm -rf /", "rm -rf /*", "rm -rf ~", "rm -rf ~/", "rm -fr /", "rm -rf .", "rm -rf *",
            ":(){", "fork()",
            "mkfs", "diskutil erasedisk", "diskutil erasevolume", "diskutil reformat",
            "diskutil partitiondisk", "dd if=", "of=/dev/",
            "/dev/disk", "/dev/rdisk", "/dev/sd", "> /dev/", ">/dev/",
            "> /etc/", ">/etc/", "csrutil disable", "spctl --master-disable", "nvram ",
            "chmod -r 000", "chmod 000", "chmod -r ", "chown -r", "chgrp -r",
        ]

        /// Destructive command *names* (leading token after path-strip, per
        /// ;|&|\n\r` segment). "eval"/"exec"/"source" close the variable bypass.
        static let blockedLeadingCommands: Set<String> = [
            "shutdown", "reboot", "halt", "poweroff",
            "sudo", "su", "doas",
            "killall", "mkfs", "fdisk", "newfs_apfs", "newfs_hfs", "diskutil",
            "eval", "exec", "source", "launchctl", "chgrp",
        ]

        static let riskyMarkers: [String] = [

            "rm ", "rmdir", "mv ", "trash", "delete", "truncate", "format",

            ">",

            "sudo", "doas", "chmod", "chown", "chgrp",

            "kill ", "killall", "git push", "git reset --hard", "git clean",

            "python -c", "python3 -c", "node -e", "ruby -e", "perl -e", "php -r",
            "bash -c", "sh -c", "zsh -c", "osascript",

            "tee ", "cp ", "ln ", "scp ", "ditto ", "curl ", "wget ",

            "defaults write", "crontab", "launchctl", "systemsetup",

            "swift package", "swift build", "swift test",
        ]

        static let safeLeadingCommands: Set<String> = [
            "ls", "pwd", "echo", "cat", "head", "tail", "wc", "grep", "egrep", "fgrep",
            "which", "whoami", "id", "date", "cal", "hostname", "uname", "arch",
            "df", "du", "file", "stat", "basename", "dirname", "realpath",
            "tree", "uptime", "sw_vers", "ps", "diff", "cmp", "nl", "cut",
        ]

        private static let intentHiders: [String] = ["$(", "${", "`", "<(", ">("]

        static func isDefinitelySafe(_ command: String) -> Bool {
            let lower = command.lowercased()

            if looksRisky(lower) { return false }
            if intentHiders.contains(where: lower.contains) { return false }

            let sep = "\u{0}"
            let normalized = lower
                .replacingOccurrences(of: "&&", with: sep)
                .replacingOccurrences(of: "||", with: sep)
                .replacingOccurrences(of: "|&", with: sep)
            let segments = normalized.components(separatedBy: CharacterSet(charactersIn: ";|&\n\r`" + sep))
            var sawCommand = false
            for raw in segments {
                let segment = raw.trimmingCharacters(in: .whitespaces)
                if segment.isEmpty { continue }
                guard let firstToken = segment.split(separator: " ").first else { return false }
                let name = firstToken.split(separator: "/").last.map(String.init) ?? String(firstToken)
                guard safeLeadingCommands.contains(name) else { return false }
                sawCommand = true
            }
            return sawCommand
        }

        private static let pipedInterpreters: Set<String> = [
            "sh", "bash", "zsh", "ksh", "fish", "python", "python3",
            "node", "ruby", "perl", "php", "osascript", "tclsh",
        ]

        /// Returns the matched blocked token (for the REFUSED message) or nil.
        /// Two-layer: substrings anywhere, then leading-token (path-stripped) against the Set.
        static func isBlocked(_ command: String) -> String? {
            let lower = command.lowercased()
            for pattern in blockedSubstrings where lower.contains(pattern) {
                return pattern
            }

            let sep = "\u{0}"
            let normalized = lower
                .replacingOccurrences(of: "&&", with: sep)
                .replacingOccurrences(of: "||", with: sep)
                .replacingOccurrences(of: "|&", with: sep)
            let segments = normalized.components(separatedBy: CharacterSet(charactersIn: ";|&\n\r`" + sep))
            for raw in segments {
                let segment = raw.trimmingCharacters(in: .whitespaces)
                guard let firstToken = segment.split(separator: " ").first else { continue }
                let name = firstToken.split(separator: "/").last.map(String.init) ?? String(firstToken)
                if blockedLeadingCommands.contains(name) { return name }
            }
            return nil
        }

        static func looksRisky(_ command: String) -> Bool {
            let l = command.lowercased()
            if riskyMarkers.contains(where: { l.contains($0) }) { return true }
            return pipesIntoInterpreter(l)
        }

        private static func pipesIntoInterpreter(_ lower: String) -> Bool {
            let sentinel = "\u{0}"
            let segments = lower
                .replacingOccurrences(of: "||", with: sentinel)
                .components(separatedBy: "|")
            for seg in segments.dropFirst() {
                let trimmed = seg.trimmingCharacters(in: .whitespaces)
                guard let first = trimmed.split(separator: " ").first else { continue }
                let name = first.split(separator: "/").last.map(String.init) ?? String(first)
                if pipedInterpreters.contains(name) { return true }
            }
            return false
        }
    }
}
