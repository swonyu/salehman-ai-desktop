import Testing
import Foundation
@testable import Salehman_AI

// MARK: - offMessage sentinel contract

struct OffMessageSentinelTests {

    @Test func sentinelIsStableAcrossReads() {
        let a = LocalLLM.offMessage
        let b = LocalLLM.offMessage
        let c = LocalLLM.offMessage
        #expect(a == b)
        #expect(b == c)
    }

    @Test func sentinelIsInvariantAcrossPreferenceChanges() {

        BrainPreferenceTestLock.lock.lock()
        defer { BrainPreferenceTestLock.lock.unlock() }

        let key = AppSettings.Keys.brainPreference
        let prior = UserDefaults.standard.string(forKey: key)
        defer {
            if let prior { UserDefaults.standard.set(prior, forKey: key) }
            else         { UserDefaults.standard.removeObject(forKey: key) }
        }

        let baseline = LocalLLM.offMessage

        for pref in BrainPreference.allCases {
            UserDefaults.standard.set(pref.rawValue, forKey: key)
            let now = LocalLLM.offMessage
            #expect(now == baseline,
                    "offMessage shifted to \"\(now.prefix(40))…\" when preference flipped to \(pref.rawValue)")
        }
    }

    @Test func unavailableMessageIsAllowedToDifferFromSentinel() {

        BrainPreferenceTestLock.lock.lock()
        defer { BrainPreferenceTestLock.lock.unlock() }

        let key = AppSettings.Keys.brainPreference
        let prior = UserDefaults.standard.string(forKey: key)
        defer {
            if let prior { UserDefaults.standard.set(prior, forKey: key) }
            else         { UserDefaults.standard.removeObject(forKey: key) }
        }

        UserDefaults.standard.set(BrainPreference.salehman.rawValue, forKey: key)
        #expect(LocalLLM.unavailableMessage != LocalLLM.offMessage,
                "context-aware message collapsed back into sentinel — split is meaningless")
    }

    /// Both surfaces should produce non-empty strings (defends against
    /// someone setting one to "" while refactoring).
    @Test func bothSurfacesAreNonEmpty() {
        #expect(!LocalLLM.offMessage.isEmpty)
        #expect(!LocalLLM.unavailableMessage.isEmpty)
    }
}
