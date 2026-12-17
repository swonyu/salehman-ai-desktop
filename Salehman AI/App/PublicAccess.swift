import Foundation

/// A source checkout starts offline. The launch environment can enable one local
/// model server. Explicitly selected web links still open in the user's browser.
nonisolated struct PublicAccess: Sendable {
    private let permitsModel: Bool
    static let local = PublicAccess(permitsModel: true)
    static let disabled = PublicAccess(permitsModel: false)

    static var localModelsEnabled: Bool {
        ProcessInfo.processInfo.environment["STUDY_LOCAL_MODELS"] == "1"
    }

    static func permits(_ url: URL?, enabled: Bool) -> Bool {
        guard enabled, let url, let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == "http", parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil,
              parts.host == "127.0.0.1" || parts.host == "localhost",
              let port = parts.port, (1024...65535).contains(port) else { return false }
        return true
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.connectionProxyDictionary = [:]
        return URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }()

    private func check(_ request: URLRequest) throws -> URLRequest {
        guard Self.permits(request.url, enabled: permitsModel && Self.localModelsEnabled) else {
            throw URLError(.notConnectedToInternet)
        }
        var result = request
        if let url = request.url, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            parts.host = "127.0.0.1"
            guard let address = parts.url else { throw URLError(.badURL) }
            result.url = address
        }
        return result
    }

    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        let checked = try check(request)
        return try await Self.session.data(for: checked)
    }

    func data(from url: URL) async throws -> (Data, URLResponse) {
        try await data(for: URLRequest(url: url))
    }

    func bytes(for request: URLRequest) async throws -> (URLSession.AsyncBytes, URLResponse) {
        let checked = try check(request)
        return try await Self.session.bytes(for: checked)
    }
}
