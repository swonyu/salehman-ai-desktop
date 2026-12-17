import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Persistence round-trips (MemoryStore, ScratchpadStore, StockSagePortfolio, ...)

struct PersistenceRoundTripTests {

    @Test func memoryStoreRememberDedupesCaseInsensitiveAndNoOpsOnBlank() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = MemoryStore(baseDirectory: dir)
        store.remember("Alex loves Swift")
        store.remember("ALEX LOVES SWIFT")
        store.remember("")
        store.remember("   ")

        #expect(store.allFacts().count == 1)
        #expect(store.allFacts().first == "Alex loves Swift")
    }

    @Test func memoryStoreRecallFallsBackToKeywordAndCapsAtKOnEmptyEmbeddings() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = MemoryStore(baseDirectory: dir)
        store.remember("User loves coffee")
        store.remember("User hates rain")
        store.remember("User builds iOS apps")
        store.remember("User is a developer")

        let results = store.recall("coffee drinks", k: 2)

        #expect(results.contains("User loves coffee"))
        #expect(results.count <= 2)
    }

    @Test @MainActor func scratchpadCompleteTaskMatchesFirstOpenBySubstringAndIdempotent() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = ScratchpadStore(testingBaseDirectory: dir)
        store.addTask("Buy groceries")
        store.addTask("Buy milk")

        #expect(store.completeTask(matching: "milk") == true)
        #expect(store.tasks.first(where: { $0.title == "Buy milk" })?.done == true)
        #expect(store.tasks.first(where: { $0.title == "Buy groceries" })?.done == false)
        #expect(store.completeTask(matching: "milk") == false)
    }

    @Test @MainActor func scratchpadSnapshotRoundTripsOrderAndIDs() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = ScratchpadStore(testingBaseDirectory: dir)
        store.addNote("Note A")
        store.addNote("Note B")
        store.addTask("Task X")

        let store2 = ScratchpadStore(testingBaseDirectory: dir)
        #expect(store2.notes.count == 2)
        #expect(store2.tasks.count == 1)
        #expect(store2.notes.map { $0.text } == store.notes.map { $0.text })
        #expect(store2.tasks.first?.title == "Task X")
    }

    @Test @MainActor func stockSagePortfolioAddValidatesAndNormalizesAndRoundTrips() {
        let suiteName = UUID().uuidString
        let ud = UserDefaults(suiteName: suiteName)!
        defer { ud.removePersistentDomain(forName: suiteName) }

        let store = StockSagePortfolio(userDefaults: ud)

        store.add(symbol: "  ", shares: 1, costBasis: 10)
        #expect(store.positions.isEmpty)

        store.add(symbol: "aapl", shares: -5, costBasis: 10)
        #expect(store.positions.isEmpty)

        store.add(symbol: "aapl", shares: 10, costBasis: 150.0)
        #expect(store.positions.count == 1)
        #expect(store.positions[0].symbol == "AAPL")
        #expect(store.positions[0].shares == 10)
        #expect(store.positions[0].costBasis == 150.0)

        let store2 = StockSagePortfolio(userDefaults: ud)
        #expect(store2.positions.count == 1)
        #expect(store2.positions[0].symbol == "AAPL")
        #expect(store2.positions[0].shares == 10)
    }
}
