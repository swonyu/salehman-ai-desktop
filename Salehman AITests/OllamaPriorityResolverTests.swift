import Testing
import Foundation
@testable import Salehman_AI

// MARK: - OllamaClient.preferredCodeModels priority ordering

struct OllamaPreferredModelsTests {

    @Test func sweetSpotIsFirst() {

        #expect(OllamaClient.preferredCodeModels.first == OllamaClient.codeModel,
                "preferredCodeModels[0] must be `codeModel` so the sweet-spot wins when both are pulled")
    }

    @Test func heavyIsLast() {

        #expect(OllamaClient.preferredCodeModels.last == OllamaClient.heavyCodeModel,
                "heavyCodeModel must be the LAST resort — anywhere else and we re-introduce the 19 GB RAM blow-up")
    }

    @Test func containsExpectedThreeVariants() {

        let models = OllamaClient.preferredCodeModels
        #expect(models.count == 3,
                "preferredCodeModels has \(models.count) entries; expected 3 (7B, 14B, 32B)")
        #expect(models.contains("qwen2.5-coder:7b"))
        #expect(models.contains("qwen2.5-coder:14b"))
        #expect(models.contains("qwen2.5-coder:32b"))
    }

    @Test func entriesAreSortedAscendingBySize() {

        #expect(OllamaClient.preferredCodeModels == [
            "qwen2.5-coder:7b",
            "qwen2.5-coder:14b",
            "qwen2.5-coder:32b",
        ])
    }

    @Test func everyEntryFollowsTheCanonicalNameShape() {

        for model in OllamaClient.preferredCodeModels {
            #expect(model.hasPrefix("qwen2.5-coder:"),
                    "Every preferred coder model must start with `qwen2.5-coder:`, got \(model)")
            #expect(model == model.lowercased(),
                    "Ollama model IDs must be lowercase, got \(model)")
            #expect(!model.contains(" "),
                    "Ollama model IDs must not contain spaces, got \(model)")
        }
    }

    // MARK: - Constant cross-reference

    @Test func codeModelMatchesFirstPreferred() {

        #expect(OllamaClient.codeModel == OllamaClient.preferredCodeModels[0])
    }

    @Test func heavyCodeModelMatchesLastPreferred() {

        #expect(OllamaClient.heavyCodeModel == OllamaClient.preferredCodeModels.last)
    }
}
