import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Code tab git-status dots — porcelain parser

struct CodeGitStatusTests {

    private let root = URL(fileURLWithPath: "/tmp/proj")

    private func parse(_ porcelain: String) -> Set<URL> {
        CodeWorkspace.gitModifiedURLs(porcelain: porcelain, root: root)
    }

    @Test func modifiedAndUntrackedBecomeURLs() {
        let out = parse(" M Sources/App.swift\n?? Notes/todo.md\n")
        #expect(out == [
            root.appendingPathComponent("Sources/App.swift"),
            root.appendingPathComponent("Notes/todo.md"),
        ])
    }

    @Test func renameCountsAsNewPathOnly() {
        let out = parse("R  old/Name.swift -> new/Name.swift")
        #expect(out == [root.appendingPathComponent("new/Name.swift")])
    }

    @Test func quotedPathLosesQuotes() {
        let out = parse("?? \"weird name.txt\"")
        #expect(out == [root.appendingPathComponent("weird name.txt")])
    }

    @Test func allStatusColumnVariantsParse() {

        let out = parse("MM a.txt\nM  b.txt\n M c.txt")
        #expect(out == [
            root.appendingPathComponent("a.txt"),
            root.appendingPathComponent("b.txt"),
            root.appendingPathComponent("c.txt"),
        ])
    }

    @Test func blankAndShortLinesAreSkipped() {
        #expect(parse("").isEmpty)
        #expect(parse("\n\n??\n M \n").isEmpty)
    }
}
