import Testing
import Foundation
@testable import Salehman_AI

// MARK: - CodeWorkspace.lineDiff — LCS line-diff invariants

struct LineDiffTests {

    private func kinds(_ d: [DiffLine]) -> [DiffLine.Kind] { d.map(\.kind) }
    private func texts(_ d: [DiffLine]) -> [String] { d.map(\.text) }

    // MARK: - unchanged

    @Test func identicalSingleLineIsAllSame() {
        let d = CodeWorkspace.lineDiff(old: "hello", new: "hello")
        #expect(kinds(d) == [.same])
        #expect(texts(d) == ["hello"])
    }

    @Test func identicalMultilineIsAllSame() {
        let content = "line1\nline2\nline3"
        let d = CodeWorkspace.lineDiff(old: content, new: content)
        #expect(d.count == 3)
        #expect(kinds(d).allSatisfy { $0 == .same },
                "identical content must produce only .same diff lines")
    }

    // MARK: - add / remove / change

    @Test func addedLineAtEndBecomesDotAdd() {
        let d = CodeWorkspace.lineDiff(old: "a\nb", new: "a\nb\nc")
        #expect(kinds(d) == [.same, .same, .add])
        #expect(texts(d) == ["a", "b", "c"])
    }

    @Test func prependedLineBecomesDotAdd() {

        let d = CodeWorkspace.lineDiff(old: "b\nc", new: "a\nb\nc")
        #expect(kinds(d) == [.add, .same, .same])
        #expect(texts(d) == ["a", "b", "c"])
    }

    @Test func removedLineFromMiddleBecomesDotRemove() {
        let d = CodeWorkspace.lineDiff(old: "a\nb\nc", new: "a\nc")
        #expect(kinds(d) == [.same, .remove, .same])
        #expect(texts(d) == ["a", "b", "c"])
    }

    @Test func changedSingleLineIsRemoveThenAdd() {

        let d = CodeWorkspace.lineDiff(old: "old line", new: "new line")
        #expect(kinds(d) == [.remove, .add])
        #expect(texts(d) == ["old line", "new line"])
    }

    // MARK: - accounting invariant

    @Test func sameAddEqualsNewLineCount() {
        let old = "a\nb\nc"
        let new = "a\nb\nc\nd\ne"
        let d = CodeWorkspace.lineDiff(old: old, new: new)
        let sameCount   = d.filter { $0.kind == .same   }.count
        let addCount    = d.filter { $0.kind == .add    }.count
        let removeCount = d.filter { $0.kind == .remove }.count
        let newLineCount = new.components(separatedBy: "\n").count
        let oldLineCount = old.components(separatedBy: "\n").count
        #expect(sameCount + addCount    == newLineCount,
                "#same + #add must equal new-line count")
        #expect(sameCount + removeCount == oldLineCount,
                "#same + #remove must equal old-line count")
    }

    @Test func removeReduceAccountingSymmetrically() {

        let old = "a\nb\nc\nd\ne"
        let new = "a\nb\nc"
        let d = CodeWorkspace.lineDiff(old: old, new: new)
        let sameCount   = d.filter { $0.kind == .same   }.count
        let addCount    = d.filter { $0.kind == .add    }.count
        let removeCount = d.filter { $0.kind == .remove }.count
        let newLineCount = new.components(separatedBy: "\n").count
        let oldLineCount = old.components(separatedBy: "\n").count
        #expect(sameCount + addCount    == newLineCount)
        #expect(sameCount + removeCount == oldLineCount)
    }
}

// MARK: - CodeView.sanitizedHistory — old-narration cleaner

struct SanitizedHistoryTests {

    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func userMsg(_ text: String, id: UUID = UUID()) -> ChatMessage {
        ChatMessage(id: id, text: text, isUser: true, timestamp: now)
    }

    private func assistantMsg(_ text: String, id: UUID = UUID(),
                              imagePath: String? = nil,
                              duration: Double? = nil) -> ChatMessage {
        ChatMessage(id: id, text: text, isUser: false, timestamp: now,
                    imagePath: imagePath, duration: duration)
    }

    // MARK: - basic

    @Test func emptyHistoryReturnsEmpty() {
        #expect(CodeView.sanitizedHistory([]).isEmpty)
    }

    @Test func userMessagePassesThroughUnchanged() {

        let scaffoldText = "Analysis:\n\nResponse:\nsome answer"
        let msg = userMsg(scaffoldText)
        let result = CodeView.sanitizedHistory([msg])
        #expect(result.count == 1)
        #expect(result[0].text == scaffoldText,
                "user message text must be preserved verbatim")
        #expect(result[0].isUser == true)
    }

    @Test func cleanAssistantMessageReturnsSameIDAndText() {

        let id = UUID()
        let cleanText = "Sure, here's the answer."
        let result = CodeView.sanitizedHistory([assistantMsg(cleanText, id: id)])
        #expect(result.count == 1)
        #expect(result[0].text == cleanText,
                "clean assistant text must be unchanged after sanitization")
        #expect(result[0].id == id,
                "clean assistant message must preserve its UUID")
    }

    // MARK: - stripping

    @Test func assistantWithResponseMarkerIsCleaned() {

        let id = UUID()
        let dirty = "Thoughts on the query.\n\nResponse:\nActual answer here."
        let result = CodeView.sanitizedHistory([assistantMsg(dirty, id: id)])
        #expect(result.count == 1)
        #expect(result[0].text == "Actual answer here.",
                "text after 'Response:' must replace the full message text")
    }

    @Test func assistantWithThinkBlockIsCleaned() {

        let id = UUID()
        let dirty = "<think>internal reasoning here</think>\nThe final answer."
        let result = CodeView.sanitizedHistory([assistantMsg(dirty, id: id)])
        #expect(result.count == 1)
        #expect(!result[0].text.contains("<think>"),
                "<think> block must be stripped")
        #expect(result[0].text.contains("The final answer."),
                "the real answer after the think block must be preserved")
    }

    // MARK: - metadata preservation

    @Test func cleanedMessagePreservesMetadata() {

        let id = UUID()
        let dirty = "Preamble:\n\nResponse:\nShort answer."
        let msg = ChatMessage(id: id, text: dirty, isUser: false,
                              timestamp: now, imagePath: "/img.png",
                              duration: 1.23)
        let result = CodeView.sanitizedHistory([msg])
        guard let r = result.first else { Issue.record("Expected one result"); return }
        #expect(r.id        == id,          "id must be preserved when text is cleaned")
        #expect(r.timestamp == now,         "timestamp must be preserved")
        #expect(r.imagePath == "/img.png",  "imagePath must be preserved")
        #expect(r.duration  == 1.23,        "duration must be preserved")
        #expect(r.isUser    == false,       "isUser must remain false after cleaning")
    }

    // MARK: - mixed list

    @Test func mixedHistoryOnlyCleansDirtyAssistantMessages() {
        let userID  = UUID()
        let cleanID = UUID()
        let dirtyID = UUID()
        let messages: [ChatMessage] = [
            userMsg("Hello, Salehman!",                          id: userID),
            assistantMsg("Clean reply.",                         id: cleanID),
            assistantMsg("Preamble:\n\nResponse:\nActual reply.", id: dirtyID),
        ]
        let result = CodeView.sanitizedHistory(messages)
        #expect(result.count == 3)
        #expect(result[0].text == "Hello, Salehman!",
                "user message must not be modified")
        #expect(result[1].text == "Clean reply.",
                "already-clean assistant message must not be modified")
        #expect(result[2].text == "Actual reply.",
                "dirty assistant message must have scaffold stripped")
        #expect(result[0].id == userID)
        #expect(result[1].id == cleanID)
        #expect(result[2].id == dirtyID)
    }
}
