import Foundation

// MARK: - StockSageBriefingService

enum StockSageBriefingService {

    static func generateBriefing(for symbols: [StockSageSymbol]) async -> String {
        let facts = deterministicSummary(for: symbols)
        let prompt = """
        You are a concise market briefing assistant. Below are FACTS computed
        on-device from the user's tracked symbols. Write a short, plain briefing
        (3–6 sentences) using ONLY these facts — do not invent prices, news, or
        symbols not listed. If everything is consolidating, say so plainly.

        FACTS:
        \(facts)
        """
        if let written = await LocalLLM.generateOnDevice(prompt, maxTokens: 400) {
            return AgentPipeline.stripNarration(written)
        }
        return facts
    }

    /// Deterministic, hallucination-free summary built purely from the data +
    /// signal engine. Also the offline fallback. Pure (sync) so it's unit-testable.
    static func deterministicSummary(for symbols: [StockSageSymbol]) -> String {
        guard !symbols.isEmpty else {
            return "No symbols are being tracked yet."
        }

        let signals = symbols.compactMap { sym -> (String, StockSageSignal)? in
            guard let s = StockSageSignalEngine.generateSignal(for: sym) else { return nil }
            return (sym.symbol, s)
        }
        let gainers = signals.filter { $0.1.recommendation == .strongBuy || $0.1.recommendation == .buy }
        let losers  = signals.filter { $0.1.recommendation == .strongSell || $0.1.recommendation == .sell }

        var out = "📊 On-device market briefing (\(symbols.count) symbols)\n"
        if !gainers.isEmpty {
            out += "\nStrength: " + gainers.map { "\($0.0) (\($0.1.recommendation.rawValue))" }.joined(separator: ", ")
        }
        if !losers.isEmpty {
            out += "\nWeakness: " + losers.map { "\($0.0) (\($0.1.recommendation.rawValue))" }.joined(separator: ", ")
        }
        if gainers.isEmpty && losers.isEmpty {
            out += "\nAll tracked symbols are consolidating — no strong signals."
        }
        out += "\n\nTone: \(gainers.count > losers.count ? "Constructive" : losers.count > gainers.count ? "Defensive" : "Neutral")"
        return out
    }
}
