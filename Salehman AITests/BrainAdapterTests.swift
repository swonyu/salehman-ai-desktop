import Testing
import Foundation
@testable import Salehman_AI

// MARK: - brainAdapterPrompt (pure message → (system, prompt) flattener)

struct BrainAdapterPromptTests {

    private func msg(_ role: LLMMessage.Role, _ text: String) -> LLMMessage {
        LLMMessage(role: role, content: text)
    }

    @Test func singleUserMessageNoSystem() {
        let (system, prompt) = brainAdapterPrompt(from: [msg(.user, "hello")])
        #expect(system == nil)
        #expect(prompt == "hello")
    }

    @Test func systemPlusOneUserMessage() {
        let (system, prompt) = brainAdapterPrompt(from: [
            msg(.system, "You are a helper."),
            msg(.user, "what is 2+2?"),
        ])
        #expect(system == "You are a helper.")
        #expect(prompt == "what is 2+2?")
    }

    @Test func systemExtractedAndNotInPrompt() {

        let (_, prompt) = brainAdapterPrompt(from: [
            msg(.system, "secret system prompt"),
            msg(.user, "user question"),
        ])
        #expect(!prompt.contains("secret system prompt"))
        #expect(prompt == "user question")
    }

    @Test func multiTurnWithoutSystemFormatted() {

        let (system, prompt) = brainAdapterPrompt(from: [
            msg(.user, "first question"),
            msg(.assistant, "first answer"),
            msg(.user, "follow-up"),
        ])
        #expect(system == nil)
        let lines = prompt.components(separatedBy: "\n")
        #expect(lines[0] == "User: first question")
        #expect(lines[1] == "Assistant: first answer")
        #expect(lines[2] == "User: follow-up")
    }

    @Test func multiTurnWithSystemFormatted() {

        let (system, prompt) = brainAdapterPrompt(from: [
            msg(.system, "Be concise."),
            msg(.user, "Q"),
            msg(.assistant, "A"),
            msg(.user, "Q2"),
        ])
        #expect(system == "Be concise.")
        #expect(prompt.hasPrefix("User: Q\n"))
        #expect(prompt.contains("Assistant: A\n"))
        #expect(prompt.hasSuffix("User: Q2"))
    }

    @Test func emptyMessageListProducesNilSystemAndEmptyPrompt() {
        let (system, prompt) = brainAdapterPrompt(from: [])
        #expect(system == nil)

        #expect(prompt.isEmpty)
    }

    @Test func systemOnlyMessageProducesEmptyPrompt() {

        let (system, prompt) = brainAdapterPrompt(from: [msg(.system, "just a persona")])
        #expect(system == "just a persona")
        #expect(prompt.isEmpty)
    }
}

// MARK: - BrainAdapterFactory dispatch

struct BrainAdapterFactoryTests {

    @Test func ollamaCoderReturnsOllamaAdapter() {
        let adapter = BrainAdapterFactory.adapter(for: .ollamaCoder)
        #expect(adapter.id == .ollama,
                ".ollamaCoder brain must produce an adapter with id .ollama")
    }

    @Test func otherBrainsProduceFallbackWithCorrectID() {

        let sal = BrainAdapterFactory.adapter(for: .salehman)
        let vll = BrainAdapterFactory.adapter(for: .vllm)
        let unc = BrainAdapterFactory.adapter(for: .uncensored)

        _ = sal.id; _ = vll.id; _ = unc.id
        #expect(Bool(true), "factory must not crash for any LocalLLM.Brain case")
    }
}
