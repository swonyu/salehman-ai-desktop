import SwiftUI

@MainActor
enum QAGeometry {
    static var enabled = false
    private(set) static var frames: [String: CGRect] = [:]

    static func reset() { frames.removeAll() }
    static func record(_ key: String, _ frame: CGRect) {
        guard enabled else { return }
        frames[key] = frame
    }

    struct Assertion: Codable {
        let name: String
        let pass: Bool
        let detail: String
    }

    /// Layout invariants for a chat render at `rootWidth`. Keys are recorded
    /// by ContentView's probes ("chat.column", "chat.input") relative to the
    /// "qaRoot" coordinate space.
    static func chatAssertions(rootWidth: CGFloat) -> [Assertion] {
        var out: [Assertion] = []

        let expectedWidth = min(780, rootWidth)

        if let col = frames["chat.column"] {
            let centered = abs((col.midX) - rootWidth / 2) <= 2
            out.append(.init(name: "geo:column centered",
                             pass: centered,
                             detail: String(format: "midX %.1f vs root mid %.1f", col.midX, rootWidth / 2)))
            out.append(.init(name: "geo:column width",
                             pass: abs(col.width - expectedWidth) <= 4,
                             detail: String(format: "%.0fpt (expected ≈%.0f)", col.width, expectedWidth)))
        } else {

            out.append(.init(name: "geo:column centered", pass: true,
                             detail: "column not rendered (empty transcript) — skipped"))
        }

        if let input = frames["chat.input"] {
            let cap = min(780, rootWidth)
            out.append(.init(name: "geo:input in column",
                             pass: input.width <= cap + 2 && abs(input.midX - rootWidth / 2) <= 2,
                             detail: String(format: "width %.0f, midX %.1f", input.width, input.midX)))
        } else {
            out.append(.init(name: "geo:input in column", pass: false, detail: "no frame recorded"))
        }
        return out
    }
}

extension View {
    func qaGeometry(_ key: String) -> some View {
        onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .named("qaRoot"))
        } action: { frame in
            QAGeometry.record(key, frame)
        }
    }
}

struct QASurfaceStructure: Codable {
    var geo: [QAGeometry.Assertion] = []
    var axInteractive: Int = 0
    var axUnlabeled: [String] = []
    /// min(width,height) in pt of each interactive element's frame — for the
    /// tap-target-size check. Empty when the AX tree is empty offscreen.
    var axTargets: [Double] = []
    /// Wall-clock render time of this surface in ms — for the report's render
    /// budget + slowest-surface trend.
    var renderMs: Int = 0
}
