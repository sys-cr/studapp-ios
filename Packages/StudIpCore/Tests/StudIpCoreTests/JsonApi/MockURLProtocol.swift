//
//  MockURLProtocol.swift
//  StudIpCoreTests / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  URLSession mocking for JsonApiClient tests.
//
//  Registers a `URLProtocol` subclass in a `URLSessionConfiguration`
//  that answers every request deterministically. The tests therefore
//  run offline, with no network dependency and no race conditions.
//
//  Usage:
//  ```swift
//  let config = URLSessionConfiguration.ephemeral
//  config.protocolClasses = [MockURLProtocol.self]
//  let session = URLSession(configuration: config)
//
//  MockURLProtocol.handler = { request in
//      let response = HTTPURLResponse(url: request.url!, statusCode: 200,
//                                     httpVersion: "HTTP/1.1", headerFields: nil)!
//      return (response, Data("{...}".utf8))
//  }
//  ```
//

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Test-only URL protocol that delegates every request to a statically set
/// handler. Lives in the test target – never in production code.
final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    /// Handler that returns a `(HTTPURLResponse, Data)` response for each
    /// request or throws an error. Set before each test and reset to `nil`
    /// afterwards.
    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))? {
        get { self.withState { $0.handler } }
        set { self.withState { $0.handler = newValue } }
    }

    /// Optional recorder that logs every incoming request so tests can
    /// assert the exact URL/headers/body.
    static var recordedRequests: [URLRequest] {
        get { self.withState { $0.recordedRequests } }
        set { self.withState { $0.recordedRequests = newValue } }
    }

    /// Error delivered *after* the handler's response head and body, so a
    /// connection that drops mid-body can be modelled: the client has already
    /// seen a status line and some bytes when the transfer fails. `nil`
    /// finishes the load normally.
    static var failureAfterBody: ((URLRequest) -> Error?)? {
        get { self.withState { $0.failureAfterBody } }
        set { self.withState { $0.failureAfterBody = newValue } }
    }

    /// Requests run on URL-loading threads concurrently with the test, so the
    /// shared state sits behind a lock.
    private struct State {
        var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
        var failureAfterBody: ((URLRequest) -> Error?)?
        var recordedRequests: [URLRequest] = []
    }

    private static let stateLock = NSLock()
    private static var state = State()

    private static func withState<T>(_ body: (inout State) -> T) -> T {
        self.stateLock.lock()
        defer { self.stateLock.unlock() }
        return body(&self.state)
    }

    /// Resets handler and recorder – call from each test case's
    /// `setUp`/`tearDown`.
    static func reset() {
        self.handler = nil
        self.failureAfterBody = nil
        self.recordedRequests = []
    }

    // MARK: - URLProtocol

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        Self.withState { $0.recordedRequests.append(self.request) }

        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            if let failure = Self.failureAfterBody?(request) {
                client?.urlProtocol(self, didFailWithError: failure)
            } else {
                client?.urlProtocolDidFinishLoading(self)
            }
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {
        // Nothing to do – the stub implementation is synchronous.
    }
}

// MARK: - Convenience

extension MockURLProtocol {
    /// Builds a `URLSession` that routes all requests to `MockURLProtocol`.
    static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.urlCache = nil
        return URLSession(configuration: config)
    }

    /// Creates an `HTTPURLResponse` with `Content-Type: application/vnd.api+json`.
    static func jsonApiResponse(
        url: URL,
        status: Int = 200,
        headers: [String: String] = [:]
    ) -> HTTPURLResponse {
        var allHeaders = ["Content-Type": "application/vnd.api+json"]
        allHeaders.merge(headers) { _, new in new }
        return HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: allHeaders
        )!
    }
}

// MARK: - Fault injection

/// One way the transport or the server can let a request down. Beyond the
/// happy path and a well-formed `JsonApiError`, the fakes model these, so
/// code that mishandles an HTML error page, an empty body or a dropped
/// connection fails a test. Every service test runs its operation under
/// all of these – see `FaultMatrix` in `SyncTestSupport.swift`.
enum TransportFault: String, CaseIterable {
    /// No network at all (`URLError.notConnectedToInternet`).
    case offline
    /// The request timed out (`URLError.timedOut`).
    case timeout
    /// Head and half a body arrived, then the connection dropped.
    case connectionLost
    /// TLS handshake failed (captive portal, broken certificate chain).
    case tlsFailure
    /// PHP fatal error: status 500 with an HTML page instead of JSON:API.
    case html500
    /// Reverse proxy in front of a dead backend: 502 with HTML.
    case html502
    /// Maintenance mode: 503 with an HTML page.
    case maintenance503
    /// 200 with no body at all.
    case emptyBody200
    /// 200 whose JSON stops mid-document.
    case truncatedJson
    /// Rate limit with a `Retry-After` far beyond anything sensible.
    case hugeRetryAfter429
    /// The access token was rejected.
    case unauthorized401

    /// Installs the fault for every request `applies` accepts; the rest go to
    /// `passthrough` (the mock server of the test).
    static func install(
        _ fault: TransportFault,
        where applies: @escaping @Sendable (URLRequest) -> Bool = { _ in true },
        passthrough: ((URLRequest) throws -> (HTTPURLResponse, Data))? = nil
    ) {
        MockURLProtocol.handler = { request in
            guard applies(request) else {
                guard let passthrough else { throw URLError(.badServerResponse) }
                return try passthrough(request)
            }
            return try fault.reply(to: request)
        }
        MockURLProtocol.failureAfterBody = { request in
            fault == .connectionLost && applies(request) ? URLError(.networkConnectionLost) : nil
        }
    }

    /// The response – or the transport error – this fault produces.
    func reply(to request: URLRequest) throws -> (HTTPURLResponse, Data) {
        // swiftlint:disable:next force_unwrapping
        let url = request.url!
        switch self {
        case .offline: throw URLError(.notConnectedToInternet)
        case .timeout: throw URLError(.timedOut)
        case .tlsFailure: throw URLError(.secureConnectionFailed)
        case .connectionLost:
            return (MockURLProtocol.jsonApiResponse(url: url), Data(#"{"data":[{"type":"#.utf8))
        case .html500:
            return (Self.html(url, 500), Data(Self.page("Fatal error: Uncaught PDOException").utf8))
        case .html502:
            return (Self.html(url, 502), Data(Self.page("502 Bad Gateway").utf8))
        case .maintenance503:
            return (
                Self.html(url, 503, headers: ["Retry-After": "600"]),
                Data(Self.page("Stud.IP wird gewartet").utf8)
            )
        case .emptyBody200:
            return (MockURLProtocol.jsonApiResponse(url: url), Data())
        case .truncatedJson:
            return (
                MockURLProtocol.jsonApiResponse(url: url),
                Data(#"{"data":[{"type":"messages","id":"m-1","attributes":{"subject":"Hal"#.utf8)
            )
        case .hugeRetryAfter429:
            // Parses as an integer, so it reaches the clamp instead of
            // falling back to the default backoff.
            return (
                MockURLProtocol.jsonApiResponse(url: url, status: 429, headers: ["Retry-After": "9223372036854775807"]),
                Data(#"{"errors":[{"status":"429","title":"Too Many Requests"}]}"#.utf8)
            )
        case .unauthorized401:
            return (
                MockURLProtocol.jsonApiResponse(url: url, status: 401),
                Data(#"{"errors":[{"status":"401","title":"Unauthorized"}]}"#.utf8)
            )
        }
    }

    private static func html(_ url: URL, _ status: Int, headers: [String: String] = [:]) -> HTTPURLResponse {
        var all = ["Content-Type": "text/html; charset=UTF-8"]
        all.merge(headers) { _, new in new }
        // swiftlint:disable:next force_unwrapping
        return HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: all)!
    }

    private static func page(_ text: String) -> String {
        "<!DOCTYPE html><html><head><title>\(text)</title></head><body><h1>\(text)</h1></body></html>"
    }
}
