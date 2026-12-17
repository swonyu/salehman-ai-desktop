import Foundation

/// Free web access — DuckDuckGo search + page fetching. No API key required.
enum Web {
    private static let ua = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

    /// Search the web via DuckDuckGo's HTML endpoint. Returns formatted results.
    /// `kp=-2` turns DuckDuckGo SafeSearch OFF so results are unfiltered (adult
    /// content included) — a standard search-engine setting, not a content bypass.
    static func search(_ query: String) async -> String {
        guard let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://html.duckduckgo.com/html/?q=\(q)&kp=-2&kl=wt-wt") else {
            return "Invalid search query."
        }
        var req = URLRequest(url: url)
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 20

        guard let (data, _) = try? await PublicAccess.disabled.data(for: req),
              let html = String(data: data, encoding: .utf8) else {
            return "Web search failed (no network or blocked)."
        }

        let titles = matches(in: html, pattern: "result__a[^>]*>(.*?)</a>")
        let snippets = matches(in: html, pattern: "result__snippet[^>]*>(.*?)</a>")
        let links = matches(in: html, pattern: "result__a[^>]+href=\"(.*?)\"")

        if titles.isEmpty { return "No results found for \"\(query)\"." }

        var out = "Web results for \"\(query)\":\n"
        for i in 0..<min(25, titles.count) {
            let title = clean(titles[i])
            let snippet = i < snippets.count ? clean(snippets[i]) : ""
            let link = i < links.count ? decodeDDG(links[i]) : ""
            out += "\n\(i + 1). \(title)\n   \(snippet)\n   \(link)\n"
        }
        return out
    }

    /// Fetch a URL and return its readable text (HTML stripped).
    static func fetch(_ urlString: String) async -> String {
        var s = urlString.trimmingCharacters(in: .whitespaces)
        let lower = s.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {

        } else if lower.range(of: "^[a-z][a-z0-9+.-]*://", options: .regularExpression) != nil {

            return "Refused: only http/https URLs can be fetched."
        } else {
            s = "https://" + s
        }
        guard let url = URL(string: s) else { return "Invalid URL." }

        if let reason = ssrfRejectionReason(url) { return reason }
        var req = URLRequest(url: url)
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 25

        let session = URLSession(configuration: .ephemeral, delegate: RedirectGuard(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await PublicAccess.disabled.data(for: req),
              let html = String(data: data, encoding: .utf8) else {
            return "Could not fetch \(s)."
        }
        if let finalURL = response.url, let reason = ssrfRejectionReason(finalURL) { return reason }
        let text = stripHTML(html)
        return text.isEmpty ? "(No readable text at \(s).)" : String(text.prefix(25000))
    }

    // MARK: - Helpers

    nonisolated static func ssrfRejectionReason(_ url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return "Refused: only http/https URLs can be fetched."
        }

        if url.user != nil || url.password != nil {
            return "Refused: URLs with embedded credentials (user:password@) are not allowed."
        }
        guard var host = url.host?.lowercased(), !host.isEmpty else {
            return "Refused: URL has no host."
        }
        host = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))

        if host == "localhost" || host.hasSuffix(".local") || host.hasSuffix(".internal") {
            return "Refused: \"\(host)\" is a local/internal host."
        }
        if host.contains(":") {
            if host == "::1" || host == "::" || host.hasPrefix("fc") || host.hasPrefix("fd") || host.hasPrefix("fe80") {
                return "Refused: \"\(host)\" is a private IPv6 address."
            }

            if let lastColon = host.lastIndex(of: ":") {
                let tail = String(host[host.index(after: lastColon)...])
                if tail.contains("."), isPrivateIPv4(tail) {
                    return "Refused: \"\(host)\" maps to a private or loopback address."
                }
            }
            return nil
        }

        if host.hasPrefix("0x") || host.allSatisfy(\.isNumber) {
            return "Refused: \"\(host)\" is a numeric/obfuscated address."
        }
        let octets = host.split(separator: ".")
        if octets.count == 4, octets.allSatisfy({ $0.allSatisfy(\.isNumber) }),
           octets.contains(where: { $0.count > 1 && $0.hasPrefix("0") }) {
            return "Refused: \"\(host)\" uses an ambiguous (octal) address form."
        }
        if isPrivateIPv4(host) {
            return "Refused: \"\(host)\" is a private or loopback address."
        }
        return nil
    }

    nonisolated static func isPrivateIPv4(_ host: String) -> Bool {
        let parts = host.split(separator: ".")
        guard parts.count == 4, let a = Int(parts[0]), let b = Int(parts[1]),
              Int(parts[2]) != nil, Int(parts[3]) != nil else { return false }
        return a == 0 || a == 127 || a == 10
            || (a == 192 && b == 168)
            || (a == 169 && b == 254)
            || (a == 172 && (16...31).contains(b))
    }

    private static func matches(in text: String, pattern: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators, .caseInsensitive]) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return re.matches(in: text, range: range).compactMap {
            guard $0.numberOfRanges > 1, let r = Range($0.range(at: 1), in: text) else { return nil }
            return String(text[r])
        }
    }

    nonisolated static func stripHTML(_ html: String) -> String {
        var s = html

        for tag in ["script", "style", "head", "nav", "footer"] {
            s = s.replacingOccurrences(of: "<\(tag)[^>]*>.*?</\(tag)>", with: " ",
                                       options: [.regularExpression, .caseInsensitive])
        }
        s = s.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        s = decodeEntities(s)
        s = s.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "(\\s*\\n\\s*){2,}", with: "\n\n", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func clean(_ s: String) -> String {
        decodeEntities(s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private nonisolated static func decodeEntities(_ s: String) -> String {
        var r = s
        let map = ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&#x27;": "'", "&nbsp;": " "]
        for (k, v) in map { r = r.replacingOccurrences(of: k, with: v) }
        return r
    }

    nonisolated static func decodeDDG(_ link: String) -> String {
        guard let range = link.range(of: "uddg=") else {
            return link.hasPrefix("//") ? "https:" + link : link
        }
        let encoded = String(link[range.upperBound...]).components(separatedBy: "&").first ?? ""
        return encoded.removingPercentEncoding ?? link
    }
}

private final class RedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        if let url = request.url, Web.ssrfRejectionReason(url) != nil {
            completionHandler(nil)
        } else {
            completionHandler(request)
        }
    }
}

