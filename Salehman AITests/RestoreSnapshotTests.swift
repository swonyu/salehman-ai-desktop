import Testing
import Foundation
@testable import Salehman_AI

struct RestoreSnapshotTests {
    private func tempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("restore-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Test func modifiedFileGetsSnapshotBack() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let f = dir.appendingPathComponent("a.swift")
        try "AFTER — the AI's edit".write(to: f, atomically: true, encoding: .utf8)
        try CodeWorkspace.revert(file: f, toSnapshot: "BEFORE — the pre-run state")
        #expect(try String(contentsOf: f, encoding: .utf8) == "BEFORE — the pre-run state")
    }

    @Test func createdFileIsDeleted() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let f = dir.appendingPathComponent("new.swift")
        try "the run created me".write(to: f, atomically: true, encoding: .utf8)
        try CodeWorkspace.revert(file: f, toSnapshot: nil)
        #expect(!FileManager.default.fileExists(atPath: f.path))
    }

    @Test func revertOfMissingFileThrowsInsteadOfSilentlyPassing() throws {
        let dir = try tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let ghost = dir.appendingPathComponent("never-existed.swift")
        #expect(throws: (any Error).self) {
            try CodeWorkspace.revert(file: ghost, toSnapshot: nil)
        }
    }
}
