import Testing
import Foundation
@testable import Salehman_AI

// MARK: - RepoPacker (Repomix/Gitingest-style code→context packer)

@Suite(.serialized)
struct RepoPackerTests {

    /// Build a temp dir with the given relative-path → content files. Caller deletes.
    private func makeTree(_ files: [String: String]) throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("repopacker-\(UUID().uuidString)", isDirectory: true)
        for (rel, content) in files {
            let url = root.appendingPathComponent(rel)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try Data(content.utf8).write(to: url)
        }
        return root
    }

    @Test func isPackableByExtensionNameAndDotfile() {
        #expect(RepoPacker.isPackable(URL(fileURLWithPath: "/x/a.swift")))
        #expect(RepoPacker.isPackable(URL(fileURLWithPath: "/x/a.py")))
        #expect(RepoPacker.isPackable(URL(fileURLWithPath: "/x/README")))
        #expect(RepoPacker.isPackable(URL(fileURLWithPath: "/x/.gitignore")))
        #expect(!RepoPacker.isPackable(URL(fileURLWithPath: "/x/photo.png")))
        #expect(!RepoPacker.isPackable(URL(fileURLWithPath: "/x/blob.bin")))
    }

    @Test func fenceLanguageMapsCommonExtensions() {
        #expect(RepoPacker.fenceLanguage(for: URL(fileURLWithPath: "a.swift")) == "swift")
        #expect(RepoPacker.fenceLanguage(for: URL(fileURLWithPath: "a.py")) == "python")
        #expect(RepoPacker.fenceLanguage(for: URL(fileURLWithPath: "a.ts")) == "typescript")
        #expect(RepoPacker.fenceLanguage(for: URL(fileURLWithPath: "a.weirdext")) == "")
    }

    @Test func packIncludesCodeButSkipsBinaryAndDepDirs() throws {
        let root = try makeTree([
            "a.swift": "let x = 1\nlet y = 2\n",
            "sub/b.py": "print('hi')\n",
            "README": "# Title\n",
            "photo.png": "not really an image",
            "node_modules/dep.js": "module.exports = {}\n",
        ])
        defer { try? FileManager.default.removeItem(at: root) }

        let r = RepoPacker.pack(rootPath: root.path)
        #expect(r.fileCount == 3)
        #expect(r.digest.contains("===== FILE: a.swift"))
        #expect(r.digest.contains("===== FILE: sub/b.py"))
        #expect(r.digest.contains("===== FILE: README"))
        #expect(!r.digest.contains("photo.png"))
        #expect(!r.digest.contains("node_modules"))
        #expect(r.digest.contains("```swift"))
    }

    @Test func packTruncatesAtTotalByteCap() throws {
        let big = String(repeating: "abcdefghij\n", count: 5_000)
        let root = try makeTree(["a.txt": big, "b.txt": big, "c.txt": big])
        defer { try? FileManager.default.removeItem(at: root) }

        let r = RepoPacker.pack(rootPath: root.path, maxTotalBytes: 60_000)
        #expect(r.truncated)
        #expect(r.fileCount < 3)
    }

    @Test func oversizeSingleFileIsSkipped() throws {
        let root = try makeTree(["huge.txt": String(repeating: "x", count: 10_000)])
        defer { try? FileManager.default.removeItem(at: root) }
        let r = RepoPacker.pack(rootPath: root.path, maxFileBytes: 1_000)
        #expect(r.fileCount == 0)
        #expect(r.skippedCount >= 1)
    }
}

// MARK: - RepoPacker.byteString

struct RepoPackerByteStringTests {

    @Test func bytesPath() {
        #expect(RepoPacker.byteString(0)    == "0 B",    "zero bytes must format as '0 B'")
        #expect(RepoPacker.byteString(512)  == "512 B",  "sub-kilobyte must stay in bytes")
        #expect(RepoPacker.byteString(1023) == "1023 B", "1023 is the last value in the bytes range")
    }

    @Test func kilobytesBoundaryAndRange() {

        #expect(RepoPacker.byteString(1023) == "1023 B",
                "1023 must use bytes path (strict less-than 1024)")
        #expect(RepoPacker.byteString(1024) == "1 KB",
                "1024 is the first value formatted as KB")

        #expect(RepoPacker.byteString(524_288) == "512 KB",
                "512 × 1024 must format as '512 KB'")
    }

    @Test func megabytesBoundaryAndRange() {

        #expect(RepoPacker.byteString(1_048_576) == "1.0 MB",
                "exactly 1 MiB (2^20) must show as '1.0 MB'")

        #expect(RepoPacker.byteString(2_621_440) == "2.5 MB",
                "2.5 × 1 MiB must format as '2.5 MB'")
    }
}
