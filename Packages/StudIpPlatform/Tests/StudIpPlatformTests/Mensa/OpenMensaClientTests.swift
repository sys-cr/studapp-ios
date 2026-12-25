//
//  OpenMensaClientTests.swift
//  StudIpPlatformTests / Mensa
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Verifies the OpenMensa transport: the 429 rate-limit handling (an
//  institution with many canteens fans out enough requests to trip
//  OpenMensa's limit, so the client backs off and retries), the request
//  shape and the no-plan statuses.
//

@testable import StudIpCore
@testable import StudIpPlatform
import XCTest

final class OpenMensaClientTests: XCTestCase {
    private let base = URL(string: "https://openmensa.example/api/v2")!

    override func tearDown() {
        Queued429Protocol.reset()
        super.tearDown()
    }

    private func makeClient() -> OpenMensaClient {
        OpenMensaClient(baseURL: self.base, session: Queued429Protocol.makeSession())
    }

    func test_canteen_retriesAfter429_thenSucceeds() async throws {
        // First response 429, second the real canteen → the retry recovers it.
        Queued429Protocol.responses = [
            (429, Data()),
            (200, Data(#"{"id":6,"name":"Hauptmensa","city":"Musterstadt"}"#.utf8))
        ]
        let canteen = try await self.makeClient().canteen(canteenId: 6)
        XCTAssertEqual(canteen.id, 6)
        XCTAssertEqual(canteen.name, "Hauptmensa")
        XCTAssertEqual(Queued429Protocol.callCount, 2, "expected exactly one retry")
    }

    func test_canteen_givesUpAfterMaxRetries() async {
        // Persistent 429 → after the bounded retries the error surfaces.
        Queued429Protocol.responses = [(429, Data())] // last entry repeats
        do {
            _ = try await self.makeClient().canteen(canteenId: 6)
            XCTFail("expected a rate-limit error")
        } catch let error as MensaError {
            XCTAssertEqual(error, .http(status: 429))
        } catch {
            XCTFail("expected MensaError, got \(error)")
        }
        // 1 initial attempt + 2 retries.
        XCTAssertEqual(Queued429Protocol.callCount, 3)
    }

    func test_days_requestsStartAndLimit_withAcceptHeaderOnly() async throws {
        Queued429Protocol.responses = [(200, Data(#"[{"date":"2026-09-28","closed":false}]"#.utf8))]

        let days = try await self.makeClient().days(canteenId: 6, start: "2026-09-28", limit: 14)

        XCTAssertEqual(days, [OpenMensaDay(date: "2026-09-28", closed: false)])
        let request = try XCTUnwrap(Queued429Protocol.requests.first)
        let url = try XCTUnwrap(request.url)
        XCTAssertEqual(url.path, "/api/v2/canteens/6/days")
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(
            Set(query),
            [URLQueryItem(name: "start", value: "2026-09-28"), URLQueryItem(name: "limit", value: "14")]
        )
        XCTAssertEqual(request.allHTTPHeaderFields, ["Accept": "application/json"], "no identifying headers")
    }

    func test_days_404and204_areEmpty_notError() async throws {
        for status in [404, 204] {
            Queued429Protocol.reset()
            Queued429Protocol.responses = [(status, Data())]
            let days = try await self.makeClient().days(canteenId: 6, start: "2026-09-28", limit: 14)
            XCTAssertEqual(days, [], "\(status)")
        }
    }

    func test_meals_404and204_areNoPlan_notError() async throws {
        for status in [404, 204] {
            Queued429Protocol.reset()
            Queued429Protocol.responses = [(status, Data())]
            let meals = try await self.makeClient().meals(canteenId: 6, day: "2026-09-28")
            XCTAssertNil(meals, "\(status)")
        }
        XCTAssertEqual(Queued429Protocol.requests.first?.url?.path, "/api/v2/canteens/6/days/2026-09-28/meals")
    }

    func test_meals_unparseableBody_isMalformed() async {
        Queued429Protocol.responses = [(200, Data("<html>".utf8))]
        do {
            _ = try await self.makeClient().meals(canteenId: 6, day: "2026-09-28")
            XCTFail("expected malformedResponse")
        } catch {
            XCTAssertEqual(error as? MensaError, .malformedResponse)
        }
    }

    func test_canteen_404_isHttpError() async {
        Queued429Protocol.responses = [(404, Data())]
        do {
            _ = try await self.makeClient().canteen(canteenId: 6)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? MensaError, .http(status: 404))
        }
    }

    func test_serverError_isHttpError() async {
        Queued429Protocol.responses = [(503, Data())]
        do {
            _ = try await self.makeClient().days(canteenId: 6, start: "2026-09-28", limit: 14)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? MensaError, .http(status: 503))
        }
    }
}

// MARK: - URLProtocol stub with a queued response list

private final class Queued429Protocol: URLProtocol {
    /// Response queue as `(statusCode, body)`. The last entry repeats for any
    /// call beyond the queue length (lets a single `429` model a persistent limit).
    nonisolated(unsafe) static var responses: [(Int, Data)] = []
    nonisolated(unsafe) static var callCount = 0
    nonisolated(unsafe) static var requests: [URLRequest] = []

    static func reset() {
        self.responses = []
        self.callCount = 0
        self.requests = []
    }

    static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Queued429Protocol.self]
        return URLSession(configuration: config)
    }

    override class func canInit(with _: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let index = Self.callCount
        Self.callCount += 1
        Self.requests.append(self.request)
        let entry = index < Self.responses.count ? Self.responses[index] : (Self.responses.last ?? (500, Data()))
        let response = HTTPURLResponse(
            url: self.request.url!, statusCode: entry.0, httpVersion: nil, headerFields: nil
        )!
        self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        self.client?.urlProtocol(self, didLoad: entry.1)
        self.client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
