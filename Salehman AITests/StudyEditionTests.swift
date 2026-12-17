import Foundation
import Testing
@testable import Salehman_AI

struct StudyEditionTests {
    @Test func endpointScope() {
        let sample = URL(string: "http://127.0.0.1:11434/api/tags")
        #expect(!PublicAccess.permits(sample, enabled: false))
        #expect(PublicAccess.permits(sample, enabled: true))
        #expect(PublicAccess.permits(URL(string: "http://localhost:8000/"), enabled: true))
        #expect(PublicAccess.permits(URL(string: "http://localhost:8000/v1/chat/completions"), enabled: true))
        for text in ["https://example.invalid:8000", "http://127.0.0.1", "file:///tmp",
                     "http://localhost:8000/v1?q=1/chat/completions",
                     "http://127.0.0.1:11434#tab/api/generate",
                     "http://localhost:80", "http://localhost.example.org:8000"] {
            #expect(!PublicAccess.permits(URL(string: text), enabled: true))
        }
    }

    @Test func disabledTransportRejectsLocalTraffic() async {
        let url = URL(string: "http://127.0.0.1:49001")!
        do {
            _ = try await PublicAccess.disabled.data(from: url)
            Issue.record("Disabled transport returned a response")
        } catch let error as URLError {
            #expect(error.code == .notConnectedToInternet)
        } catch { Issue.record("Unexpected error") }
    }

    @Test func refusesRemoteTranscriptionBeforePermission() async {
        let reply = await Transcriber.transcribe(URL(string: "https://example.invalid/recording.wav")!)
        #expect(reply == "Select a local file.")
    }

    @MainActor
    @Test func clearingTranscriptionIsIdempotent() {
        let session = LiveTranscriber()
        session.lines = [TranscriptLine(text: "A sample sentence")]
        session.partialThem = "another sample"
        #expect(!session.combinedText.isEmpty)
        session.dismissSession()
        session.dismissSession()
        #expect(!session.starting && !session.isRunning)
        #expect(session.combinedText.isEmpty)
    }

    @Test func disabledCommands() async {
        #expect(Shell.run("echo hello").exitCode == 126)
        #expect(await Shell.runApproved("echo hello").contains("disabled"))
    }

    @Test func localTools() {
        let allowed = Set(["search_documents", "capture_note", "add_task", "remember_fact"])
        for enabled in [false, true] {
            #expect(Set(LocalLLM.ollamaToolNames(externalAllowed: enabled)) == allowed)
        }
    }
}
