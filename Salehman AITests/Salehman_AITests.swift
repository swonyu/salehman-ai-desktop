import Testing
import Foundation
@testable import Salehman_AI

// MARK: - ShellTool blocklist

struct ShellToolTests {
    @Test func blocksDestructiveRm() throws {
        #expect(Shell.isBlocked("rm -rf /") != nil)
        #expect(Shell.isBlocked("rm -rf ~") != nil)
        #expect(Shell.isBlocked("rm -rf ~/") != nil)
        #expect(Shell.isBlocked("rm -fr /") != nil)
    }

    @Test func blocksForkBomb() throws {
        #expect(Shell.isBlocked(":(){:|:&};:") != nil)
    }

    @Test func blocksDiskOps() throws {
        #expect(Shell.isBlocked("dd if=/dev/zero of=/dev/disk2") != nil)
        #expect(Shell.isBlocked("diskutil eraseDisk JHFS+ x disk2") != nil)
        #expect(Shell.isBlocked("mkfs.ext4 /dev/sda1") != nil)
    }

    @Test func blocksSystemControl() throws {
        #expect(Shell.isBlocked("shutdown -h now") != nil)
        #expect(Shell.isBlocked("reboot") != nil)
        #expect(Shell.isBlocked("sudo rm something") != nil)
        #expect(Shell.isBlocked("csrutil disable") != nil)
    }

    @Test func allowsBenignCommands() throws {
        #expect(Shell.isBlocked("ls -la") == nil)
        #expect(Shell.isBlocked("sw_vers") == nil)
        #expect(Shell.isBlocked("echo hello") == nil)
        #expect(Shell.isBlocked("df -h") == nil)
    }

    @Test func disabledShellReturnsFailure() throws {
        let result = Shell.run("echo example", timeout: 5)
        #expect(result.exitCode == 126)
        #expect(result.output.contains("disabled"))
        #expect(result.timedOut == false)
    }

    @Test func disabledShellReturnsWithoutWaiting() throws {
        let result = Shell.run("sleep 5", timeout: 1)
        #expect(result.exitCode == 126)
        #expect(result.timedOut == false)
    }

    @Test func blockListIsCaseInsensitive() throws {
        #expect(Shell.isBlocked("RM -RF /") != nil)
        #expect(Shell.isBlocked("Sudo rm file") != nil)
        #expect(Shell.isBlocked("ReBoot") != nil)
        #expect(Shell.isBlocked("Chmod -R 000 /") != nil)
    }

    @Test func blocksChainedAndIndirectDangerousCommands() throws {

        #expect(Shell.isBlocked("echo hi && sudo rm -rf /tmp/x") != nil)
        #expect(Shell.isBlocked("ls; reboot") != nil)
        #expect(Shell.isBlocked("true | killall Finder") != nil)

        #expect(Shell.isBlocked("export CMD=foo; eval $CMD") != nil)
    }

    @Test func blocksPathPrefixedDangerousCommands() throws {
        #expect(Shell.isBlocked("/sbin/reboot") != nil)
        #expect(Shell.isBlocked("/usr/bin/sudo whoami") != nil)
    }

    @Test func blocksExpandedDestructivePatterns() throws {
        #expect(Shell.isBlocked("chmod -R 777 /") != nil)
        #expect(Shell.isBlocked("chown -R root /etc") != nil)
        #expect(Shell.isBlocked("launchctl unload -w /System/x.plist") != nil)
        #expect(Shell.isBlocked("diskutil reformat disk2") != nil)
    }

    @Test func allowsBenignCommandsThatLookScary() throws {

        #expect(Shell.isBlocked("chmod +x build.sh") == nil)
        #expect(Shell.isBlocked("git commit -m 'halt the bug'") == nil)
        #expect(Shell.isBlocked("ps aux | grep node") == nil)
        #expect(Shell.isBlocked("ls /dev") == nil)
    }
}

// MARK: - MarkdownText caching + parsing

struct MarkdownTextTests {
    @Test func splitsCodeAndText() throws {
        let body = """
        Here is some text.

        ```swift
        let x = 1
        ```

        And more text.
        """
        let segments = MarkdownText.segments(for: body)
        #expect(segments.count == 3)
        if case .text(let t) = segments[0] {
            #expect(t.contains("some text"))
        } else { Issue.record("Expected text first") }
        if case .code(let lang, let code) = segments[1] {
            #expect(lang == "swift")
            #expect(code.contains("let x = 1"))
        } else { Issue.record("Expected code second") }
        if case .text(let t) = segments[2] {
            #expect(t.contains("more text"))
        } else { Issue.record("Expected text third") }
    }

    @Test func returnsIdenticalCachedSegments() throws {
        let body = "Plain text body for cache key check."
        let a = MarkdownText.segments(for: body)
        let b = MarkdownText.segments(for: body)
        #expect(a.count == b.count)
    }

    @Test func emptyStringYieldsNoSegments() throws {
        #expect(MarkdownText.segments(for: "").isEmpty)
        #expect(MarkdownText.segments(for: "   \n   ").isEmpty)
    }
}

// MARK: - ChatMessage codec round-trip (in-memory; doesn't touch user data)

struct ChatMessageCodecTests {
    @Test func encodesAndDecodesIdentically() throws {
        let original = [
            ChatMessage(id: UUID(), text: "hi", isUser: true, timestamp: Date()),
            ChatMessage(id: UUID(), text: "hello", isUser: false, timestamp: Date(),
                        imagePath: "/tmp/x.png")
        ]
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode([ChatMessage].self, from: data)
        #expect(decoded.count == original.count)
        #expect(decoded.last?.text == "hello")
        #expect(decoded.last?.imagePath == "/tmp/x.png")
    }

    /// `rating: Bool?` uses Optional Codable: absent key → nil.
    /// This test pins forward-compat: JSON written BEFORE marathon U (no
    /// "rating" key) must decode without error and give `nil`.
    @Test func oldJsonWithoutRatingDecodesWithNil() throws {
        let json = """
        {"id":"00000000-0000-0000-0000-000000000001","text":"hi","isUser":true,
         "timestamp":0,"imagePath":null}
        """
        let msg = try JSONDecoder().decode(ChatMessage.self, from: Data(json.utf8))
        #expect(msg.rating == nil)
    }

    @Test func ratingRoundTrips() throws {
        var m = ChatMessage(id: UUID(), text: "reply", isUser: false, timestamp: Date())
        m.rating = true
        let data = try JSONEncoder().encode(m)
        let back = try JSONDecoder().decode(ChatMessage.self, from: data)
        #expect(back.rating == true)
    }

    @Test func ratingNilRoundTrips() throws {
        var m = ChatMessage(id: UUID(), text: "reply", isUser: false, timestamp: Date())
        m.rating = nil
        let data = try JSONEncoder().encode(m)
        let back = try JSONDecoder().decode(ChatMessage.self, from: data)
        #expect(back.rating == nil)
    }
}

// MARK: - MarkdownText.blocks — table detection and block splitting

struct MarkdownTextBlockTests {

    @Test func plainLinesReturnSingleLinesBlock() {
        let body = "line one\nline two\nline three"
        let blocks = MarkdownText.blocks(for: body)
        #expect(blocks.count == 1)
        if case .lines(let text) = blocks[0] {
            #expect(text.contains("line one"))
        } else { Issue.record("Expected .lines") }
    }

    @Test func tableDetectedWhenSeparatorFollowsHeader() {
        let body = "| A | B |\n|---|---|\n| 1 | 2 |\n| 3 | 4 |"
        let blocks = MarkdownText.blocks(for: body)
        #expect(blocks.count == 1)
        if case .table(let header, let rows) = blocks[0] {
            #expect(header == ["A", "B"])
            #expect(rows.count == 2)
            #expect(rows[0] == ["1", "2"])
        } else { Issue.record("Expected .table") }
    }

    @Test func pipeRowWithoutSeparatorBecomesLines() {

        let body = "| A | B |\n| 1 | 2 |"
        let blocks = MarkdownText.blocks(for: body)

        if case .table = blocks.first {
            Issue.record("Should NOT be a table")
        }
    }

    @Test func tableFollowedByProseYieldsTwoBlocks() {
        let body = "| X |\n|---|\n| v |\n\nSome prose after."
        let blocks = MarkdownText.blocks(for: body)

        #expect(blocks.count == 2)
        if case .table = blocks[0] {   } else { Issue.record("First block should be table") }
        if case .lines = blocks[1] {   } else { Issue.record("Second block should be lines") }
    }

    @Test func separatorWithAlignmentColonsIsRecognised() {
        let body = "| Name | Score |\n|:------|------:|\n| Alice | 99 |"
        let blocks = MarkdownText.blocks(for: body)
        #expect(blocks.count == 1)
        if case .table(let header, _) = blocks[0] {
            #expect(header.contains("Name"))
        } else { Issue.record("Expected .table") }
    }

    @Test func emptyBodyYieldsNoTables() {

        let empty = MarkdownText.blocks(for: "")
        for b in empty { if case .table = b { Issue.record("Empty body must not yield a table") } }
        let blank = MarkdownText.blocks(for: "   ")
        for b in blank { if case .table = b { Issue.record("Blank body must not yield a table") } }
    }
}
