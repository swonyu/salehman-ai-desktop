import Testing
import Foundation
@testable import Salehman_AI

// MARK: - SalehmanLeader pure-logic guards

struct IsMostlyCodeTests {

    @Test func emptyStringIsNotMostlyCode() {
        #expect(!SalehmanLeader.isMostlyCode(""))
    }

    @Test func plainTextIsNotMostlyCode() {
        #expect(!SalehmanLeader.isMostlyCode("The quick brown fox."))
    }

    @Test func unclosedFenceIsNotMostlyCode() {

        let text = "Here is some code:\n```swift\nlet x = 1"
        #expect(!SalehmanLeader.isMostlyCode(text))
    }

    @Test func smallCodeBlockInLargeTextIsNotMostlyCode() {

        let prose = String(repeating: "This is a sentence. ", count: 20)
        let text = prose + "\n```\nlet x = 1\n```"
        #expect(!SalehmanLeader.isMostlyCode(text))
    }

    @Test func allCodeIsConsideredMostlyCode() {

        let text = "```swift\nfunc greet() { print(\"hello\") }\n```"
        #expect(SalehmanLeader.isMostlyCode(text))
    }

    @Test func halfCodeHalfTextBorderCase() {

        let code = "let x = 1"
        let prose = "Done"
        let text = "```\n\(code)\n```\n\(prose)"
        #expect(SalehmanLeader.isMostlyCode(text))
    }

    @Test func multipleSmallFencesCanCrossThreshold() {

        let fence = "```\nabc\n```"
        let text = "\(fence)\(fence)\(fence)"
        #expect(SalehmanLeader.isMostlyCode(text))
    }
}

// MARK: - isLeading settings gate

struct IsLeadingTests {

    private func withSettings(leader: Bool, pref: BrainPreference,
                               _ body: () -> Bool) -> Bool {
        let lk = AppSettings.Keys.salehmanLeader
        let pk = AppSettings.Keys.brainPreference
        let priorL = UserDefaults.standard.object(forKey: lk)
        let priorP = UserDefaults.standard.string(forKey: pk)
        defer {
            if let priorL { UserDefaults.standard.set(priorL, forKey: lk) }
            else           { UserDefaults.standard.removeObject(forKey: lk) }
            if let priorP  { UserDefaults.standard.set(priorP, forKey: pk) }
            else           { UserDefaults.standard.removeObject(forKey: pk) }
        }
        UserDefaults.standard.set(leader,       forKey: lk)
        UserDefaults.standard.set(pref.rawValue, forKey: pk)
        return body()
    }

    @Test func leaderOffMeansNeverLeading() {
        let result = withSettings(leader: false, pref: .unslothStudio) { SalehmanLeader.isLeading }
        #expect(!result)
    }

    @Test func salehmanBrainNeverLeads() {

        let result = withSettings(leader: true, pref: .salehman) { SalehmanLeader.isLeading }
        #expect(!result)
    }

    @Test func unslothStudioBrainLeadsWhenEnabled() {
        let result = withSettings(leader: true, pref: .unslothStudio) { SalehmanLeader.isLeading }
        #expect(result)
    }

    @Test func uncensoredBrainLeadsWhenEnabled() {
        let result = withSettings(leader: true, pref: .uncensored) { SalehmanLeader.isLeading }
        #expect(result)
    }
}

// MARK: - Error-reply bypass guard

struct FinalizeErrorBypassTests {

    @Test func emptyDraftReturnedUnchanged() async {
        let result = await SalehmanLeader.finalize(userPrompt: "q", draft: "")
        #expect(result == "")
    }

    @Test func offMessageReturnedUnchanged() async {
        let result = await SalehmanLeader.finalize(userPrompt: "q", draft: LocalLLM.offMessage)
        #expect(result == LocalLLM.offMessage)
    }

    @Test func bracketErrorReturnedUnchanged() async {

        let err = "[Groq error 429: rate limit exceeded]"
        let result = await SalehmanLeader.finalize(userPrompt: "q", draft: err)
        #expect(result == err)
    }

    @Test func requestFailedErrorReturnedUnchanged() async {
        let err = "[Mistral request failed (HTTP 503). Retry in a moment.]"
        let result = await SalehmanLeader.finalize(userPrompt: "q", draft: err)
        #expect(result == err)
    }

    @Test func onDeviceErrorReturnedUnchanged() async {
        let err = "[The on-device model couldn't complete the request]"
        let result = await SalehmanLeader.finalize(userPrompt: "q", draft: err)
        #expect(result == err)
    }
}
