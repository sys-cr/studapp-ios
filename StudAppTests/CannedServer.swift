//
//  CannedServer.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  A JSON:API server for view-model tests: answers by path and can keep a
//  request waiting until the test lets it go.
//

import Foundation
import StudIpCore

final class CannedServer: URLProtocol, @unchecked Sendable {
    struct Reply {
        var status = 200
        var json = #"{"data":[]}"#

        static let offline = Reply(status: -1)
    }

    private struct State {
        var handler: @Sendable (URLRequest) -> Reply = { _ in Reply() }
        var held: Set<String> = []
        var waiting: [(key: String, run: @Sendable () -> Void)] = []
        var requests: [URLRequest] = []
    }

    private static let lock = NSLock()
    private nonisolated(unsafe) static var state = State()

    private static func with<T>(_ body: (inout State) -> T) -> T {
        self.lock.lock()
        defer { self.lock.unlock() }
        return body(&self.state)
    }

    static func reset() {
        self.with { $0 = State() }
    }

    static func respond(_ handler: @escaping @Sendable (URLRequest) -> Reply) {
        self.with { $0.handler = handler }
    }

    /// Requests whose URL contains `part` wait for ``release(_:)``.
    static func hold(_ part: String) {
        self.with { _ = $0.held.insert(part) }
    }

    static func release(_ part: String) {
        let ready = self.with { state in
            state.held.remove(part)
            let ready = state.waiting.filter { $0.key == part }
            state.waiting.removeAll { $0.key == part }
            return ready
        }
        ready.forEach { $0.run() }
    }

    static func requestCount(containing part: String) -> Int {
        self.with { $0.requests.count { Self.text($0).contains(part) } }
    }

    /// Method and decoded URL, e.g. `GET https://…/courses?filter[semester]=s1`.
    static func text(_ request: URLRequest) -> String {
        let url = request.url?.absoluteString ?? ""
        return "\(request.httpMethod ?? "") \(url.removingPercentEncoding ?? url)"
    }

    /// Waits until a request containing `part` arrived; gives up after 5 s.
    static func waitForRequest(containing part: String) async {
        for _ in 0 ..< 500 where self.requestCount(containing: part) == 0 {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    static func client() -> JsonApiClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [CannedServer.self]
        return JsonApiClient(
            baseURL: URL(string: "https://hs.example/jsonapi.php/v1/") ?? URL(fileURLWithPath: "/"),
            tokenProvider: { "tok" },
            session: URLSession(configuration: configuration)
        )
    }

    // MARK: URLProtocol

    override class func canInit(with _: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func stopLoading() {}

    override func startLoading() {
        let request = self.request
        let text = Self.text(request)
        let waits = Self.with { state in
            state.requests.append(request)
            guard let key = state.held.first(where: { text.contains($0) }) else { return false }
            state.waiting.append((key, { self.answer() }))
            return true
        }
        if waits == false { self.answer() }
    }

    private func answer() {
        let handler = Self.with(\.handler)
        let reply = handler(self.request)
        guard
            reply.status > 0,
            let url = self.request.url,
            let response = HTTPURLResponse(
                url: url, statusCode: reply.status, httpVersion: nil,
                headerFields: ["Content-Type": "application/vnd.api+json"]
            )
        else {
            self.client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        self.client?.urlProtocol(self, didLoad: Data(reply.json.utf8))
        self.client?.urlProtocolDidFinishLoading(self)
    }
}
