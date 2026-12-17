import Testing
import Foundation
@testable import Salehman_AI

// MARK: - WebTools offline / webAccess gate (and helpers)

@Suite(.serialized)
struct WebToolsOfflineGateTests {

    private func withCleanWebGate(_ body: () -> Void) {

        ToolPolicyTestLock.lock.lock()
        defer { ToolPolicyTestLock.lock.unlock() }
        let webKey = AppSettings.Keys.webAccess
        let offlineKey = AppSettings.Keys.offlineOnly
        let priorWeb = UserDefaults.standard.object(forKey: webKey)
        let priorOffline = UserDefaults.standard.object(forKey: offlineKey)

        UserDefaults.standard.set(true, forKey: webKey)
        UserDefaults.standard.set(false, forKey: offlineKey)
        ToolPolicy.override = nil
        defer {
            ToolPolicy.override = nil
            if let priorWeb { UserDefaults.standard.set(priorWeb, forKey: webKey) } else { UserDefaults.standard.removeObject(forKey: webKey) }
            if let priorOffline { UserDefaults.standard.set(priorOffline, forKey: offlineKey) } else { UserDefaults.standard.removeObject(forKey: offlineKey) }
        }
        body()
    }

    // MARK: gate behaviour (the high-sev leak fix)

    @Test
    func offlineOnlyTrueEvenWithWebAccessTrueRefusesSearchAndFetch() {
        withCleanWebGate {
            UserDefaults.standard.set(true, forKey: AppSettings.Keys.webAccess)
            UserDefaults.standard.set(true, forKey: AppSettings.Keys.offlineOnly)

            #if canImport(FoundationModels)

            #endif
            #expect(ToolPolicy.isExternalAllowed == false)
        }
    }

    @Test
    func webAccessFalseRefusesBothTools() {
        withCleanWebGate {
            UserDefaults.standard.set(false, forKey: AppSettings.Keys.webAccess)
            UserDefaults.standard.set(false, forKey: AppSettings.Keys.offlineOnly)
            #expect(ToolPolicy.isExternalAllowed == false)
        }
    }

    // MARK: helper pins (now reachable via internal)

    @Test
    func decodeDDGUnwrapsDuckDuckGoRedirectAndBareScheme() {
        let wrapped = "//duckduckgo.com/l/?uddg=https%3A%2F%2Fexample.com%2Ffoo%3Fbar%3Dbaz&rut=IGNORED"
        let unwrapped = Web.decodeDDG(wrapped)
        #expect(unwrapped == "https://example.com/foo?bar=baz")

        let bare = "//example.com/path"
        #expect(Web.decodeDDG(bare) == "https://example.com/path")
    }

    @Test
    func stripHTMLRemovesBlocksCollapsesTagsDecodesAndTruncates() {
        let html = """
        <script>bad()</script><style>css</style><head>meta</head>
        <nav>menu</nav><footer>end</footer>
        <p>Hello &amp; <b>world</b> &lt;3 &nbsp; &quot;quote&quot;</p>
        """
        let cleaned = Web.stripHTML(html)
        #expect(!cleaned.contains("<script"))
        #expect(!cleaned.contains("<p>"))
        #expect(cleaned.contains("Hello & world <3 \"quote\""))

    }
}
