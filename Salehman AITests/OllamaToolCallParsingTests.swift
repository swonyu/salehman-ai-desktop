import Testing
import Foundation
@testable import Salehman_AI

struct OllamaToolCallParsingTests {

    @Test func returnsNilWhenNoMessage() {
        let json: [String: Any] = ["error": "model not loaded"]
        #expect(OllamaClient.parseChatResponse(json) == nil)
    }

    @Test func textOnlyResponseHasNoToolCalls() {
        let json: [String: Any] = ["message": ["content": "  hello world  "]]
        let parsed = OllamaClient.parseChatResponse(json)
        #expect(parsed?.text == "hello world")
        #expect(parsed?.toolCalls.isEmpty == true)
    }

    /// Recent Ollama: `arguments` is a JSON object.
    @Test func parsesObjectArguments() {
        let json: [String: Any] = [
            "message": [
                "content": "",
                "tool_calls": [
                    ["function": [
                        "name": "run_terminal_command",
                        "arguments": ["command": "ls -la ~/Downloads"],
                    ]]
                ],
            ]
        ]
        let parsed = OllamaClient.parseChatResponse(json)
        #expect(parsed?.toolCalls.count == 1)
        #expect(parsed?.toolCalls.first?.name == "run_terminal_command")
        #expect(parsed?.toolCalls.first?.arguments["command"] == "ls -la ~/Downloads")
    }

    @Test func parsesStringArgumentsFromOlderOllama() {
        let json: [String: Any] = [
            "message": [
                "content": "",
                "tool_calls": [
                    ["function": [
                        "name": "web_search",
                        "arguments": "{\"query\":\"swift 6 isolation\"}",
                    ]]
                ],
            ]
        ]
        let parsed = OllamaClient.parseChatResponse(json)
        #expect(parsed?.toolCalls.count == 1)
        #expect(parsed?.toolCalls.first?.name == "web_search")
        #expect(parsed?.toolCalls.first?.arguments["query"] == "swift 6 isolation")
    }

    /// A malformed call (missing `name`) is skipped — the rest of the batch
    /// still executes. Defends against a single bad entry killing the round.
    @Test func malformedToolCallIsSkippedRestStillRuns() {
        let json: [String: Any] = [
            "message": [
                "content": "",
                "tool_calls": [
                    ["function": ["arguments": ["x": 1]]],
                    ["function": ["name": "fetch_url",
                                  "arguments": ["url": "https://example.com"]]],
                ],
            ]
        ]
        let parsed = OllamaClient.parseChatResponse(json)
        #expect(parsed?.toolCalls.count == 1)
        #expect(parsed?.toolCalls.first?.name == "fetch_url")
        #expect(parsed?.toolCalls.first?.arguments["url"] == "https://example.com")
    }

    // MARK: - parseTextAsToolCall

    /// Flat JSON with no fence — the exact shape from the confirmed chat_history.json leak.
    @Test func recoversFlatToolCallJSON() {
        let text = #"{"name": "run_terminal_command", "arguments": {"command": "ls -la"}}"#
        let r = LocalLLM.parseTextAsToolCall(text)
        #expect(r?.name == "run_terminal_command")
        #expect(r?.arguments["command"] == "ls -la")
    }

    /// Same content wrapped in a triple-backtick JSON fence — models sometimes add this.
    @Test func recoversFencedToolCallJSON() {
        let text = "```json\n{\"name\": \"web_search\", \"arguments\": {\"query\": \"swift 6\"}}\n```"
        let r = LocalLLM.parseTextAsToolCall(text)
        #expect(r?.name == "web_search")
        #expect(r?.arguments["query"] == "swift 6")
    }

    /// Normal prose that happens to contain braces must not be recovered.
    @Test func returnsNilForProseWithBraces() {
        let prose = "Use a dict like {\"key\": \"value\"} in Swift."
        #expect(LocalLLM.parseTextAsToolCall(prose) == nil)
    }

    /// Valid JSON structure but unknown tool name — not a call this app handles.
    @Test func returnsNilForUnknownToolName() {
        let text = #"{"name": "send_email", "arguments": {"to": "reader@example.invalid"}}"#
        #expect(LocalLLM.parseTextAsToolCall(text) == nil)
    }
}
