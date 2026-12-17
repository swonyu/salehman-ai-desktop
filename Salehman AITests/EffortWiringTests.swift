import Testing
import Foundation
@testable import Salehman_AI

// MARK: - Effort wiring — the Settings dial actually reaches the answer path

@Suite(.serialized)
struct EffortWiringTests {

    private func withSavedEffortKey(_ body: () -> Void) {
        let key = AppSettings.Keys.salehmanEffort
        let prior = UserDefaults.standard.object(forKey: key)
        defer {
            if let prior { UserDefaults.standard.set(prior, forKey: key) }
            else { UserDefaults.standard.removeObject(forKey: key) }
        }
        body()
    }

    @Test func defaultsToInstantWhenUnset() {
        withSavedEffortKey {
            UserDefaults.standard.removeObject(forKey: AppSettings.Keys.salehmanEffort)

            #expect(AppSettings.salehmanEffortCurrent == .instant)
        }
    }

    @Test func honorsEveryStoredEffortLevel() {
        withSavedEffortKey {
            for effort in Effort.allCases {
                UserDefaults.standard.set(effort.rawValue, forKey: AppSettings.Keys.salehmanEffort)
                #expect(AppSettings.salehmanEffortCurrent == effort)
            }
        }
    }

    @Test func garbageValueFallsBackToInstant() {
        withSavedEffortKey {
            UserDefaults.standard.set("warp-speed-11", forKey: AppSettings.Keys.salehmanEffort)
            #expect(AppSettings.salehmanEffortCurrent == .instant)
        }
    }
}
