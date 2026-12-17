import Foundation

// MARK: - Numeric input validation

enum StockSageInput {

    private nonisolated static func matches(_ str: String, _ pat: String) -> Bool {
        str.range(of: pat, options: .regularExpression) != nil
    }

    private nonisolated static func isPlainDecimal(_ s: String) -> Bool {
        matches(s, #"^[+-]?\d*\.?\d+$"#)
    }

    private nonisolated static func clean(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.contains(",") else {
            return isPlainDecimal(t) ? t : nil
        }
        let parts = t.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count <= 2 else { return nil }
        let intPart = parts[0]
        let fracPart = parts.count == 2 ? parts[1] : nil
        if let f = fracPart, f.contains(",") { return nil }
        if matches(intPart, #"^\d{1,3}(,\d{3})+$"#) {
            let stripped = intPart.replacingOccurrences(of: ",", with: "")
            let result = fracPart != nil ? stripped + "." + fracPart! : stripped
            return isPlainDecimal(result) ? result : nil
        }
        if fracPart == nil, matches(intPart, #"^\d+,\d{1,2}$"#) {
            let result = intPart.replacingOccurrences(of: ",", with: ".")
            return isPlainDecimal(result) ? result : nil
        }
        return nil
    }

    /// A finite amount > 0 (money / budget / price). nil otherwise.
    nonisolated static func positiveAmount(_ s: String) -> Double? {
        guard let c = clean(s), let v = Double(c), v.isFinite, v > 0 else { return nil }
        return v
    }

    nonisolated static func nonNegativeAmount(_ s: String) -> Double? {
        guard let c = clean(s), let v = Double(c), v.isFinite, v >= 0 else { return nil }
        return v
    }

    nonisolated static func percent(_ s: String, max: Double = 100) -> Double? {
        guard let c = clean(s), let v = Double(c), v.isFinite, v > 0, v <= max else { return nil }
        return v
    }

    /// A whole count > 0 (GE budget gp, share count). Rejects decimals + non-numbers.
    nonisolated static func positiveInt(_ s: String) -> Int? {
        guard let c = clean(s), let v = Int(c), v > 0 else { return nil }
        return v
    }
}
