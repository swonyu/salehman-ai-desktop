import SwiftUI
import Combine

// MARK: - Markets placeholder store

struct MarketSession {
    var isOpen: Bool
    var shortLabel: String
}

@MainActor
final class MarketStore: ObservableObject {
    static let shared = MarketStore()

    @Published var session = MarketSession(isOpen: false, shortLabel: "Closed")

    private init() {}
}
