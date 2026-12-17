import Testing
import Foundation
@testable import Salehman_AI

// MARK: - KnowledgeStore RAG helpers (chunk / keyword / cosine / search)

@Suite(.serialized)
struct KnowledgeRAGTests {

    private func withTempVault(_ body: () throws -> Void) rethrows {
        let prev = KnowledgeStore.testBaseDirOverride
        let dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("KnowledgeTest_\(UUID().uuidString.prefix(8))", isDirectory: true)
        KnowledgeStore.testBaseDirOverride = dir
        KnowledgeStore.shared.reloadForTesting()
        defer {
            KnowledgeStore.shared.clear()
            KnowledgeStore.testBaseDirOverride = prev
            try? FileManager.default.removeItem(at: dir)
        }
        try body()
    }

    // MARK: chunk

    @Test
    func chunkEmptyOrShortReturnsAsExpected() {

        #expect(KnowledgeStore.chunk("").isEmpty)
        #expect(KnowledgeStore.chunk("   \t\n").isEmpty)
        let short = KnowledgeStore.chunk("hello")
        #expect(short.count == 1 && short[0] == "hello")

        let token = String(repeating: "X", count: 1200)
        let chunks = KnowledgeStore.chunk(token, size: 200)
        #expect(chunks.count >= 1 && chunks.count < 20)
    }

    @Test
    func chunkLongTextYieldsOverlappingChunks() {
        let text = String(repeating: "word ", count: 300)
        let chunks = KnowledgeStore.chunk(text, size: 800, overlap: 150)
        #expect(chunks.count >= 2)

        let union = chunks.joined(separator: " ")
        #expect(union.replacingOccurrences(of: " ", with: "").count > 0)
    }

    @Test
    func chunkSingleTokenLargerThanSizeStillTerminates() {
        let big = String(repeating: "x", count: 900)
        let chunks = KnowledgeStore.chunk(big, size: 800)
        #expect(chunks.count == 1 || chunks.count == 2)
    }

    // MARK: keywordScore

    @Test
    func keywordScoreShortTermsIgnoredAndScoringWorks() {
        #expect(KnowledgeStore.keywordScore(query: "ab c de", text: "abcde") == 0)
        let score = KnowledgeStore.keywordScore(query: "apple banana cherry", text: "I like apple and BANANA pie")
        #expect(score > 0.6 && score <= 1.0)
    }

    @Test
    func keywordScoreEmptyQueryIsZero() {
        #expect(KnowledgeStore.keywordScore(query: "", text: "anything") == 0)
    }

    // MARK: cosine

    @Test
    func cosineIdenticalOrthogonalAndEdgeCases() {

        let v: [Float] = [1.0, 0.0, 0.0]
        #expect(KnowledgeStore.cosine(v, v) == 1.0)
        #expect(KnowledgeStore.cosine(v, [0.0, 1.0, 0.0]) == 0.0)
        #expect(KnowledgeStore.cosine([], [1.0]) == 0)
        #expect(KnowledgeStore.cosine([0.0, 0.0], [0.0, 0.0]) == 0)

        #expect(KnowledgeStore.cosine([1.0, 2.0], [1.0]) == 0)
    }

    // MARK: search (requires store mutation; serialized + cleanup)

    @Test
    func searchReturnsAtMostKPositiveScoredOrdered() {
        withTempVault {

            KnowledgeStore.shared.addDocument(name: "a.txt", kind: "txt", icon: "doc",
                fullText: "apple banana cherry — first document about fruit")
            KnowledgeStore.shared.addDocument(name: "b.txt", kind: "txt", icon: "doc",
                fullText: "apple banana cherry — second document, also fruit salad")
            #expect(KnowledgeStore.shared.allDocuments().count == 2)
            let hits = KnowledgeStore.shared.search(query: "apple banana cherry", k: 2)
            #expect(hits.count == 2)
            #expect(hits[0].score >= hits[1].score)
            #expect(hits.allSatisfy { $0.score > 0 })
        }
    }

    @Test
    func searchInDocumentScopesCorrectly() throws {
        try withTempVault {
            KnowledgeStore.shared.addDocument(name: "a.txt", kind: "txt", icon: "doc", fullText: "alpha beta only in a")
            KnowledgeStore.shared.addDocument(name: "b.txt", kind: "txt", icon: "doc", fullText: "beta gamma only in b")

            #expect(KnowledgeStore.shared.allDocuments().count == 2)
            let a = try #require(KnowledgeStore.shared.allDocuments().first { $0.name == "a.txt" })
            let scoped = KnowledgeStore.shared.search(query: "alpha", k: 5, inDocument: a.id)
            #expect(!scoped.isEmpty)
            #expect(scoped.allSatisfy { $0.docName == "a.txt" })
            #expect(scoped.contains { $0.text.contains("alpha") })
        }
    }

    @Test
    func searchOnEmptyStoreReturnsEmpty() {
        withTempVault {
            #expect(KnowledgeStore.shared.search(query: "anything") == [])
        }
    }

    // MARK: chunkSimilarity + mmr (pure — no store mutation)

    private func makeChunk(_ text: String, vector: [Float]? = nil) -> KnowledgeChunk {
        KnowledgeChunk(docID: UUID(), docName: "d", ordinal: 0, text: text, vector: vector)
    }

    // MARK: chunkSimilarity

    @Test func chunkSimilarityIdenticalTextNoVectorIsOne() {
        let a = makeChunk("the quick brown fox")
        let b = makeChunk("the quick brown fox")
        #expect(KnowledgeStore.chunkSimilarity(a, b) == 1.0,
                "identical text with no vectors must return Jaccard=1.0")
    }

    @Test func chunkSimilarityDisjointTextIsZero() {
        let a = makeChunk("alpha beta gamma delta")
        let b = makeChunk("epsilon zeta theta iota")
        #expect(KnowledgeStore.chunkSimilarity(a, b) == 0.0,
                "fully disjoint word sets must return Jaccard=0.0")
    }

    @Test func chunkSimilarityVectorPathUsesCosineClamped() {

        let a = makeChunk("x", vector: [1.0, 0.0])
        let b = makeChunk("x", vector: [1.0, 0.0])
        #expect(KnowledgeStore.chunkSimilarity(a, b) == 1.0,
                "identical vectors must return 1.0 via cosine path")
    }

    @Test func chunkSimilarityOrthogonalVectorsIsZero() {

        let a = makeChunk("x", vector: [1.0, 0.0])
        let b = makeChunk("x", vector: [0.0, 1.0])
        #expect(KnowledgeStore.chunkSimilarity(a, b) == 0.0,
                "orthogonal vectors must return 0.0 (cosine clamped at zero)")
    }

    @Test func chunkSimilarityMixedVectorNilFallsToJaccard() {

        let a = makeChunk("same text for both chunks", vector: nil)
        let b = makeChunk("same text for both chunks", vector: [1.0, 0.0])
        #expect(KnowledgeStore.chunkSimilarity(a, b) == 1.0,
                "when only one chunk has a vector, must fall back to Jaccard (not use partial cosine)")
    }

    // MARK: mmr

    @Test func mmrEmptyPoolReturnsEmpty() {
        #expect(KnowledgeStore.mmr([], k: 5).isEmpty,
                "mmr over empty pool must return []")
    }

    @Test func mmrKZeroReturnsEmpty() {
        let c = makeChunk("some content here")
        #expect(KnowledgeStore.mmr([(c, 0.9)], k: 0).isEmpty,
                "mmr with k=0 must return []")
    }

    @Test func mmrKGreaterThanPoolReturnsAll() {

        let chunks = (1...3).map { makeChunk("chunk item number \($0)") }
        let scored = chunks.map { ($0, 0.5) }
        let result = KnowledgeStore.mmr(scored, k: 10)
        #expect(result.count == 3,
                "when k exceeds pool size, mmr must return all items; got \(result.count)")
    }

    @Test func mmrLambda1PicksInPureScoreOrder() {

        let low  = makeChunk("low relevance content word")
        let mid  = makeChunk("mid relevance content word")
        let high = makeChunk("high relevance content word")
        let scored: [(KnowledgeChunk, Double)] = [(low, 0.3), (high, 0.9), (mid, 0.6)]
        let result = KnowledgeStore.mmr(scored, k: 3, lambda: 1.0)
        #expect(result.count == 3)
        #expect(result[0].1 == 0.9, "lambda=1.0: first pick must be highest score (0.9)")
        #expect(result[1].1 == 0.6, "lambda=1.0: second pick must be middle score (0.6)")
        #expect(result[2].1 == 0.3, "lambda=1.0: third pick must be lowest score (0.3)")
    }

    @Test func mmrDiversityPenaltySurpassesNearDuplicate() {

        let nearDupA = makeChunk("machine learning neural network deep learning transformer")
        let nearDupB = makeChunk("machine learning neural network deep learning transformer")
        let distinct = makeChunk("apple pie recipe butter sugar bake flour pastry")
        let scored: [(KnowledgeChunk, Double)] = [
            (nearDupA, 0.9),
            (nearDupB, 0.8),
            (distinct, 0.5)
        ]
        let result = KnowledgeStore.mmr(scored, k: 2)
        #expect(result.count == 2)
        #expect(result[0].1 == 0.9,
                "first pick must be the highest-scoring item (nearDupA, score=0.9)")
        #expect(result[1].1 == 0.5,
                "second pick must be 'distinct' (score=0.5), not near-dup (score=0.8) — diversity penalty wins")
    }
}
