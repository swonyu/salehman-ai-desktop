import SwiftUI

// MARK: - SparkSeries (pure, testable)

enum SparkSeries {

    /// Downsample to at most `maxPoints` evenly-spaced samples (keeps first+last).
    /// Series already short enough are returned unchanged. `nonisolated` so the
    /// nonisolated `Sparkline.path(in:)` (a Shape requirement) can call it.
    nonisolated static func downsample(_ values: [Double], maxPoints: Int = 32) -> [Double] {
        guard maxPoints >= 2, values.count > maxPoints else { return values }
        let step = Double(values.count - 1) / Double(maxPoints - 1)
        var out: [Double] = []
        out.reserveCapacity(maxPoints)
        for i in 0..<maxPoints {
            let idx = Int((Double(i) * step).rounded())
            out.append(values[min(idx, values.count - 1)])
        }
        return out
    }

    /// Map values to 0…1 (min→0, max→1). A flat series renders as a mid-line (0.5).
    nonisolated static func normalize(_ values: [Double]) -> [Double] {
        guard let lo = values.min(), let hi = values.max() else { return [] }
        guard hi > lo else { return values.map { _ in 0.5 } }
        return values.map { ($0 - lo) / (hi - lo) }
    }

    nonisolated static func normalize(_ values: [Double], in domain: (lo: Double, hi: Double)) -> [Double] {
        guard domain.hi > domain.lo else { return values.map { _ in 0.5 } }
        return values.map { fraction($0, in: domain) }
    }

    nonisolated static func domain(_ values: [Double], extending extra: [Double] = []) -> (lo: Double, hi: Double)? {
        var lo = values.min()
        var hi = values.max()
        for e in extra {
            lo = min(lo ?? e, e)
            hi = max(hi ?? e, e)
        }
        guard let lo, let hi, hi > lo else { return nil }
        return (lo, hi)
    }

    nonisolated static func fraction(_ price: Double, in domain: (lo: Double, hi: Double)) -> Double {
        (price - domain.lo) / (domain.hi - domain.lo)
    }

    nonisolated static func extreme(_ values: [Double]) -> Extreme {
        guard values.count >= 2, let last = values.last,
              let lo = values.min(), let hi = values.max(), hi > lo else { return .neither }
        if last == hi { return .atHigh }
        if last == lo { return .atLow }
        return .neither
    }

    enum Extreme { case atHigh, atLow, neither }

    // MARK: Trade-plan label placement (OSS-borrow B2/B2-fix)

    /// Clamps a label's y-position so its chip (height `labelHeight`, centered on `y`) renders
    /// fully inside `[0, height]`. Degenerate frame (`height <= labelHeight`): centers it.
    nonisolated static func clampedLabelY(_ y: CGFloat, height: CGFloat, labelHeight: CGFloat) -> CGFloat {
        let half = labelHeight / 2
        guard height > labelHeight else { return height / 2 }
        return min(max(y, half), height - half)
    }

    nonisolated static func deconflictedLabelYs(_ a: CGFloat, _ b: CGFloat, labelHeight: CGFloat, height: CGFloat) -> (CGFloat, CGFloat) {
        guard abs(a - b) < labelHeight else { return (a, b) }
        let half = labelHeight / 2
        let aIsFirst = a <= b
        let first = aIsFirst ? a : b
        let second = aIsFirst ? b : a
        let pushed: (CGFloat, CGFloat)
        if second + labelHeight <= height - half {
            pushed = (first, min(first + labelHeight, height - half))
        } else {
            pushed = (max(first - labelHeight, half), first)
        }
        return aIsFirst ? pushed : (pushed.1, pushed.0)
    }
}

// MARK: - Sparkline (pure SwiftUI Shape)

/// A tiny inline line chart over a raw value series (normalized internally).
/// Snapshot-safe: no animation, no onAppear — it just draws.
struct Sparkline: Shape {
    let values: [Double]

    var domain: (lo: Double, hi: Double)? = nil

    nonisolated func path(in rect: CGRect) -> Path {
        var path = Path()
        let norm = domain.map { SparkSeries.normalize(values, in: $0) } ?? SparkSeries.normalize(values)
        guard norm.count >= 2, rect.width > 0, rect.height > 0 else { return path }
        let stepX = rect.width / CGFloat(norm.count - 1)
        for (i, v) in norm.enumerated() {
            let x = rect.minX + CGFloat(i) * stepX
            let y = rect.maxY - CGFloat(v) * rect.height
            if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
            else { path.addLine(to: CGPoint(x: x, y: y)) }
        }
        return path
    }
}
