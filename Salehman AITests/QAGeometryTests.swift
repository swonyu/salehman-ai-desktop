import Testing
import Foundation
import CoreGraphics
@testable import Salehman_AI

// MARK: - QAGeometry.chatAssertions — the layout-invariant verdicts

@MainActor
@Suite(.serialized)
struct QAGeometryTests {

    private func withCleanCollector(_ body: () -> Void) {
        QAGeometry.enabled = true
        QAGeometry.reset()
        defer { QAGeometry.enabled = false; QAGeometry.reset() }
        body()
    }

    @Test func wideLayoutPassesWithCappedCenteredColumn() {
        withCleanCollector {

            QAGeometry.record("chat.column", CGRect(x: 110, y: 0, width: 780, height: 600))
            QAGeometry.record("chat.input",  CGRect(x: 110, y: 610, width: 780, height: 80))
            let results = QAGeometry.chatAssertions(rootWidth: 1000)
            #expect(results.allSatisfy { $0.pass }, "\(results)")
        }
    }

    @Test func narrowLayoutPassesAtFullWidth() {
        withCleanCollector {

            QAGeometry.record("chat.column", CGRect(x: 0, y: 0, width: 560, height: 600))
            QAGeometry.record("chat.input",  CGRect(x: 0, y: 610, width: 560, height: 80))
            let results = QAGeometry.chatAssertions(rootWidth: 560)
            #expect(results.allSatisfy { $0.pass }, "\(results)")
        }
    }

    @Test func offCenterColumnFails() {
        withCleanCollector {

            QAGeometry.record("chat.column", CGRect(x: 130, y: 0, width: 780, height: 600))
            QAGeometry.record("chat.input",  CGRect(x: 110, y: 610, width: 780, height: 80))
            let results = QAGeometry.chatAssertions(rootWidth: 1000)
            #expect(results.contains { $0.name == "geo:column centered" && !$0.pass })
        }
    }

    @Test func wrongWidthFails() {
        withCleanCollector {

            QAGeometry.record("chat.column", CGRect(x: 150, y: 0, width: 700, height: 600))
            QAGeometry.record("chat.input",  CGRect(x: 110, y: 610, width: 780, height: 80))
            let results = QAGeometry.chatAssertions(rootWidth: 1000)
            #expect(results.contains { $0.name == "geo:column width" && !$0.pass })
        }
    }

    @Test func missingColumnSkipsGracefullyButMissingInputFails() {
        withCleanCollector {

            let results = QAGeometry.chatAssertions(rootWidth: 1000)
            #expect(results.first { $0.name == "geo:column centered" }?.pass == true)
            #expect(results.first { $0.name == "geo:input in column" }?.pass == false)
        }
    }

    @Test func recordIsANoOpWhenDisabled() {
        QAGeometry.enabled = false
        QAGeometry.reset()
        QAGeometry.record("chat.column", CGRect(x: 0, y: 0, width: 780, height: 600))
        #expect(QAGeometry.frames.isEmpty, "record must be free when no capture is running")
    }
}
