//
//  JsonApiClientTests.swift
//  StudIpCoreTests / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests for the `JsonApiClient` body.
//
//  Mock strategy: `MockURLProtocol` (see neighboring file), no real
//  network. Fixtures under `Fixtures/` as deterministic Stud.IP 6.2
//  responses.
//
//  Coverage focus:
//    - URL build: baseURL + path + filter[<key>]=<value> + include + page[limit]
//    - Headers: Accept: application/vnd.api+json, Authorization: Bearer
//    - Fetch single + collection (decoder with attribute flatten + ISO-8601 dates)
//    - Pagination: AsyncThrowingStream walks links.next to nil
//    - Error mapping: 4xx/5xx → JsonApiError carrying the `errors[]` envelope
//    - 401 refresh hook: single retry after onUnauthorized()
//    - 429/5xx retry: maximum 3 attempts, exponential backoff (test with 0-delay)
//    - Network error → JsonApiError(status: -1)
//
//  Security and performance notes:
//    - TLS is enforced by URLSession + ATS – here only indirectly.
//    - No PII in logs – the implementation uses privacy: .private.
//    - Network efficiency – retry caps + backoff.
//

// JSON fixture strings + multi-decoder smoke tests are intentionally
// verbose; the test bodies stay flat sequences for readability.

@testable import StudIpCore
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
import XCTest

// MARK: - Test resource

/// Concrete `JsonApiResource` implementation used only by the client
/// tests. Intentionally minimal – no domain code that belongs in
/// `Sources/`.
private struct NewsTestResource: JsonApiResource, Equatable {
    static let type = "news"
    let id: String
    let topic: String
    let body: String
    let mkdate: Date
    let chdate: Date
    let expire: Date?
}

// MARK: - Tests

final class JsonApiClientTests: StudIpTestCase {
    private let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!

    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
    }

    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    // MARK: - URL building

    func test_fetch_buildsURL_withBaseAndPath() async throws {
        try await self.runFetchAndAssertURL(
            path: "news",
            filters: [:],
            includes: [],
            expectedPath: "/jsonapi.php/v1/news"
        )
    }

    func test_fetch_buildsURL_withFilters_asBracketParams() async throws {
        try await self.runFetchAndAssertQueryItems(
            path: "news",
            filters: ["seminar-id": "abc-123"],
            includes: [],
            mustContain: ["filter[seminar-id]": "abc-123"]
        )
    }

    func test_fetch_buildsURL_withMultipleFilters() async throws {
        try await self.runFetchAndAssertQueryItems(
            path: "news",
            filters: ["seminar-id": "abc-123", "updated_since": "2026-04-01T00:00:00Z"],
            includes: [],
            mustContain: [
                "filter[seminar-id]": "abc-123",
                "filter[updated_since]": "2026-04-01T00:00:00Z"
            ]
        )
    }

    func test_fetch_buildsURL_joinsIncludesWithComma() async throws {
        try await self.runFetchAndAssertQueryItems(
            path: "news",
            filters: [:],
            includes: ["author", "course"],
            mustContain: ["include": "author,course"]
        )
    }

    // MARK: - Headers

    func test_fetch_addsAcceptVndApiHeader() async throws {
        let request = try await runFetchAndCaptureRequest(
            path: "news",
            responseFixture: "news-collection"
        )
        XCTAssertEqual(
            request.value(forHTTPHeaderField: "Accept"),
            "application/vnd.api+json"
        )
    }

    func test_fetch_addsAuthorizationBearerHeader() async throws {
        let request = try await runFetchAndCaptureRequest(
            path: "news",
            responseFixture: "news-collection",
            token: "test-access-token-xyz"
        )
        XCTAssertEqual(
            request.value(forHTTPHeaderField: "Authorization"),
            "Bearer test-access-token-xyz"
        )
    }

    // MARK: - Decoder

    func test_fetch_decodesCollection_withTwoNews() async throws {
        let data = try fixture("news-collection")
        let client = self.makeClient(token: "tok")
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!), data)
        }

        let document = try await client.fetch(NewsTestResource.self, at: "news")

        guard case let .collection(items) = document.data else {
            return XCTFail("Expected collection payload")
        }
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0].id, "11111111-1111-1111-1111-111111111111")
        XCTAssertEqual(items[0].topic, "Klausurplan veröffentlicht")
        XCTAssertEqual(items[1].id, "22222222-2222-2222-2222-222222222222")
        // mkdate "2024-05-01T11:40:00+00:00" → epoch 1714563600
        XCTAssertEqual(items[0].mkdate.timeIntervalSince1970, 1_714_563_600, accuracy: 1)
        XCTAssertNil(items[0].expire)
        let expire = try XCTUnwrap(items[1].expire)
        // expire "2024-05-06T12:53:20+00:00" → epoch 1715000000
        XCTAssertEqual(expire.timeIntervalSince1970, 1_715_000_000, accuracy: 1)
    }

    func test_fetch_decodesSingleResource() async throws {
        let json = #"""
        {
          "data": {
            "type": "news",
            "id": "single-1",
            "attributes": {
              "topic": "Single",
              "body": "<p>x</p>",
              "mkdate": "2023-11-14T22:13:20+00:00",
              "chdate": "2023-11-14T22:13:20+00:00",
              "expire": null
            }
          }
        }
        """#
        let client = self.makeClient(token: "tok")
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!), Data(json.utf8))
        }

        let document = try await client.fetch(NewsTestResource.self, at: "news/single-1")

        guard case let .single(item) = document.data else {
            return XCTFail("Expected single payload")
        }
        XCTAssertEqual(item.id, "single-1")
        XCTAssertEqual(item.topic, "Single")
    }

    // MARK: - Relationships → flat keys

    /// Decodes a real `course-events` wire sample and flips its
    /// `is-cancelled` flag: the flag must reach the domain event, because
    /// cancelled sessions never count as the next session.
    func test_fetch_decodesCourseEvent_cancelledFlag() async throws {
        for cancelled in [false, true] {
            let raw = try String(decoding: fixture("course-event-wire-sample"), as: UTF8.self)
            let data = Data(raw.replacingOccurrences(
                of: "\"is-cancelled\": false",
                with: "\"is-cancelled\": \(cancelled)"
            ).utf8)
            let client = self.makeClient(token: "tok")
            MockURLProtocol.handler = { req in
                (MockURLProtocol.jsonApiResponse(url: req.url!), data)
            }

            let document = try await client.fetch(EventResource.self, at: "course-events/x")

            guard case let .single(resource) = document.data else {
                return XCTFail("Expected single payload")
            }
            XCTAssertEqual(resource.isCancelled, cancelled)
            XCTAssertEqual(Event.from(resource: resource, orgId: "nord").isCancelled, cancelled)
        }
    }

    /// Decodes a real wire response from `GET /courses/{id}` from the
    /// running Stud.IP container. Ensures the `start-semester`
    /// relationship surfaces as the `startSemesterId` property – this
    /// is the cold-start path for ``CourseDetailView`` (cross-tab jump
    /// from schedule → course detail without list sync).
    func test_fetch_decodesRealWireSample_singleCourse() async throws {
        let data = try fixture("course-wire-sample")
        let client = self.makeClient(token: "tok")
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!), data)
        }

        let document = try await client.fetch(CourseResource.self, at: "courses/x")

        guard case let .single(course) = document.data else {
            return XCTFail("Expected single payload")
        }
        XCTAssertEqual(course.id, "524d319443940922d7847b5957b573ee")
        XCTAssertEqual(course.title, "Beispielkunde II")
        XCTAssertEqual(course.courseNumber, "KURS26.510")
        XCTAssertEqual(course.courseType, 1)
        XCTAssertEqual(
            course.startSemesterId,
            "19df00acb680e66acd562ce28601f19e",
            "Decoder muss `start-semester.data.id` als `startSemesterId` ausliefern, " +
                "sonst zeigt CourseDetailView im Cold-Start kein Semester."
        )

        // Domain mapping pulls semesterId from the relationship when the
        // caller does not pass a path override.
        let domain = Course.from(resource: course, orgId: "nord")
        XCTAssertEqual(domain.semesterId, "19df00acb680e66acd562ce28601f19e")
    }

    // MARK: - Error mapping

    func test_fetch_throwsJsonApiError_on422_withErrorsEnvelope() async throws {
        let errorBody = try fixture("news-error-422")
        let client = self.makeClient(token: "tok")
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!, status: 422), errorBody)
        }

        do {
            _ = try await client.fetch(NewsTestResource.self, at: "news")
            XCTFail("Expected throw")
        } catch let error as JsonApiError {
            XCTAssertEqual(error.status, 422)
            XCTAssertEqual(error.code, "validation_failed")
            XCTAssertEqual(error.title, "Unprocessable Entity")
            XCTAssertNotNil(error.detail)
        }
    }

    func test_fetch_throwsJsonApiError_on404_withoutBody() async throws {
        let client = self.makeClient(token: "tok")
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!, status: 404), Data())
        }

        do {
            _ = try await client.fetch(NewsTestResource.self, at: "news/missing")
            XCTFail("Expected throw")
        } catch let error as JsonApiError {
            XCTAssertEqual(error.status, 404)
        }
    }

    /// An answer without a sane size is refused before it fills the memory.
    func test_fetch_refusesAnAnswerAboveTheLimit() async throws {
        let client = self.makeClient(token: "tok")
        MockURLProtocol.handler = { req in
            let length = String(JsonApiClient.maxResponseBytes + 1)
            return (HTTPURLResponse(
                url: req.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/vnd.api+json", "Content-Length": length]
            )!, Data(#"{"data":[]}"#.utf8))
        }

        do {
            _ = try await client.fetch(CourseResource.self, at: "courses/c-1")
            XCTFail("Expected `too_large`")
        } catch let error as JsonApiError {
            XCTAssertEqual(error.code, "too_large")
        }
    }

    func test_fetch_on429_carriesRetryAfterSeconds() async throws {
        let client = self.makeClient(token: "tok")
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!, status: 429, headers: ["Retry-After": "12"]), Data())
        }

        do {
            _ = try await client.fetch(NewsTestResource.self, at: "news")
            XCTFail("Expected throw")
        } catch let error as JsonApiError {
            XCTAssertEqual(error.status, 429)
            XCTAssertEqual(error.retryAfter, 12)
        }
    }

    func test_fetch_on429_withoutHeader_hasNoRetryAfter() async throws {
        let client = self.makeClient(token: "tok")
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!, status: 429), Data())
        }

        do {
            _ = try await client.fetch(NewsTestResource.self, at: "news")
            XCTFail("Expected throw")
        } catch let error as JsonApiError {
            XCTAssertEqual(error.status, 429)
            XCTAssertNil(error.retryAfter)
        }
    }

    func test_icalKeyAnswer_tellsTheKeyLimitFromOtherFailures() async {
        let client = self.makeClient(token: "tok")
        let key = "k3v9q0x7m2c8w1z5r6t4y8u0i2o3p9a1" // gitleaks:allow (made-up test key)
        let body = Data(#"{"data":{"key":"\#(key)","subscribeUrl":null}}"#.utf8)
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!, status: 200), body)
        }
        let found = await client.icalKeyAnswer()
        XCTAssertEqual(found, .key(IcalSubscription(key: key, subscribeUrl: nil)))

        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!, status: 429, headers: ["Retry-After": "3464"]), Data())
        }
        let limited = await client.icalKeyAnswer()
        XCTAssertEqual(limited, .tooManyNewKeys)

        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!, status: 404), Data())
        }
        let missing = await client.icalKeyAnswer()
        XCTAssertEqual(missing, .switchedOff, "a route that is gone sends the sheet to the manual way")

        let switchedOff = Data(#"{"errors":[{"status":"404","code":"app-connect-ical-key-disabled"}]}"#.utf8)
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!, status: 404), switchedOff)
        }
        let off = await client.icalKeyAnswer()
        XCTAssertEqual(off, .switchedOff)

        let wrongClient = Data(#"{"errors":[{"status":"403","code":"app-connect-wrong-client"}]}"#.utf8)
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!, status: 403), wrongClient)
        }
        let refused = await client.icalKeyAnswer()
        XCTAssertEqual(refused, .unavailable, "a refusal is an error, not a reason to switch ways")

        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!, status: 500), Data())
        }
        let broken = await client.icalKeyAnswer()
        XCTAssertEqual(broken, .unavailable)
    }

    func test_fetch_throwsTransportError_onNetworkFailure() async throws {
        let client = self.makeClient(token: "tok")
        MockURLProtocol.handler = { _ in
            throw URLError(.timedOut)
        }

        do {
            _ = try await client.fetch(NewsTestResource.self, at: "news")
            XCTFail("Expected throw")
        } catch let error as JsonApiError {
            XCTAssertEqual(error.status, -1)
            XCTAssertEqual(error.code, "transport")
        }
    }

    // MARK: - 401 refresh hook

    func test_fetch_callsOnUnauthorized_andRetries() async throws {
        let body = try fixture("news-collection")
        let callCount = LockedValue(0)
        let refreshCalled = LockedValue(false)

        MockURLProtocol.handler = { req in
            callCount.mutate { $0 += 1 }
            if callCount.value == 1 {
                return (MockURLProtocol.jsonApiResponse(url: req.url!, status: 401), Data())
            } else {
                return (MockURLProtocol.jsonApiResponse(url: req.url!), body)
            }
        }

        let client = JsonApiClient(
            baseURL: baseURL,
            tokenProvider: { "tok" },
            onUnauthorized: { refreshCalled.mutate { $0 = true } },
            session: MockURLProtocol.makeSession()
        )

        let document = try await client.fetch(NewsTestResource.self, at: "news")
        guard case let .collection(items) = document.data else {
            return XCTFail("Expected collection")
        }
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(callCount.value, 2, "Erster Call 401, zweiter Call 200")
        XCTAssertTrue(refreshCalled.value, "onUnauthorized muss einmal aufgerufen worden sein")
    }

    // MARK: - 403 access-refused hook

    func test_fetch_callsOnAccessRefused_onBlocked() async throws {
        let refusal = LockedValue<AccessRefusal?>(nil)
        MockURLProtocol.handler = { req in
            (
                MockURLProtocol.jsonApiResponse(url: req.url!, status: 403),
                Data(#"{"errors":[{"status":"403","code":"app-connect-access-blocked","title":"blocked"}]}"#.utf8)
            )
        }
        let client = JsonApiClient(
            baseURL: baseURL,
            tokenProvider: { "tok" },
            onAccessRefused: { reason, _ in refusal.mutate { $0 = reason } },
            session: MockURLProtocol.makeSession()
        )

        do {
            _ = try await client.fetch(NewsTestResource.self, at: "news")
            XCTFail("Expected throw")
        } catch let error as JsonApiError {
            XCTAssertEqual(error.status, 403, "the request still fails as before")
        }
        XCTAssertEqual(refusal.value, .blocked, "the block reason reaches the hook")
    }

    func test_fetch_callsOnAccessRefused_onPrivileged() async {
        let refusal = LockedValue<AccessRefusal?>(nil)
        MockURLProtocol.handler = { req in
            (
                MockURLProtocol.jsonApiResponse(url: req.url!, status: 403),
                Data(#"{"errors":[{"status":"403","code":"app-connect-access-privileged","title":"nope"}]}"#.utf8)
            )
        }
        let client = JsonApiClient(
            baseURL: baseURL,
            tokenProvider: { "tok" },
            onAccessRefused: { reason, _ in refusal.mutate { $0 = reason } },
            session: MockURLProtocol.makeSession()
        )

        _ = try? await client.fetch(NewsTestResource.self, at: "news")
        XCTAssertEqual(refusal.value, .privileged)
    }

    func test_fetch_doesNotCallOnAccessRefused_onOther403() async {
        let called = LockedValue(false)
        MockURLProtocol.handler = { req in
            (
                MockURLProtocol.jsonApiResponse(url: req.url!, status: 403),
                Data(#"{"errors":[{"status":"403","code":"app-connect-wrong-client","title":"x"}]}"#.utf8)
            )
        }
        let client = JsonApiClient(
            baseURL: baseURL,
            tokenProvider: { "tok" },
            onAccessRefused: { _, _ in called.mutate { $0 = true } },
            session: MockURLProtocol.makeSession()
        )

        _ = try? await client.fetch(NewsTestResource.self, at: "news")
        XCTAssertFalse(called.value, "only the block and privileged codes trigger the hook")
    }

    // MARK: - Ended session

    func test_answerOfAnEndedSession_reachesNoHook() async {
        let epoch = SessionEpoch()
        let calls = LockedValue(0)
        let client = JsonApiClient(
            baseURL: baseURL,
            tokenProvider: { "tok" },
            onAccessRefused: { _, _ in calls.mutate { $0 += 1 } },
            onProblem: { _, _ in calls.mutate { $0 += 1 } },
            sessionEpoch: epoch,
            session: MockURLProtocol.makeSession()
        )
        for (status, code) in [(403, "app-connect-access-blocked"), (500, "app-connect-x")] {
            MockURLProtocol.handler = { request in
                epoch.advance()
                let body = #"{"errors":[{"status":"\#(status)","code":"\#(code)"}]}"#
                return (MockURLProtocol.jsonApiResponse(url: request.url!, status: status), Data(body.utf8))
            }
            _ = try? await client.fetch(NewsTestResource.self, at: "news")
        }
        XCTAssertEqual(calls.value, 0)
    }

    // MARK: - Next page link

    func test_nextLink_staysBelowTheBasePath() async throws {
        let client = try JsonApiClient(
            baseURL: XCTUnwrap(URL(string: "https://hs.example/studip/jsonapi.php/v1/")),
            tokenProvider: { "tok" },
            session: MockURLProtocol.makeSession()
        )
        for next in [
            "/studip/jsonapi.php/v1/news?page[offset]=30", "https://hs.example/studip/jsonapi.php/v1/news",
            "news?page%5Boffset%5D=30"
        ] {
            let url = await client.resolvePaginationLink(next)
            XCTAssertEqual(url?.path, "/studip/jsonapi.php/v1/news", next)
        }
        for next in [
            "/jsonapi.php/v1/news", "/other/jsonapi.php/v1/news", "https://hs.example/other/jsonapi.php/v1/news",
            "https://evil.example/studip/jsonapi.php/v1/news", "//evil.example/studip/jsonapi.php/v1/news",
            "/studip/..%2Fother/news", "https://user@hs.example/studip/jsonapi.php/v1/news"
        ] {
            let url = await client.resolvePaginationLink(next)
            XCTAssertNil(url, next)
        }
    }

    // MARK: - App version header

    func test_fetch_sendsAppVersionHeader_whenInjected() async throws {
        let body = try fixture("news-collection")
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!), body)
        }
        let client = JsonApiClient(
            baseURL: baseURL,
            tokenProvider: { "tok" },
            appVersion: "1.4.0",
            session: MockURLProtocol.makeSession()
        )

        _ = try await client.fetch(NewsTestResource.self, at: "news")

        let request = try XCTUnwrap(MockURLProtocol.recordedRequests.first)
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-App-Version"), "1.4.0")
    }

    func test_fetch_omitsAppVersionHeader_whenNotInjected() async throws {
        let body = try fixture("news-collection")
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!), body)
        }
        let client = self.makeClient(token: "tok") // no appVersion

        _ = try await client.fetch(NewsTestResource.self, at: "news")

        let request = try XCTUnwrap(MockURLProtocol.recordedRequests.first)
        XCTAssertNil(request.value(forHTTPHeaderField: "X-App-Version"))
    }

    // MARK: - Error reference + reportable problem

    func test_fetch_parsesErrorReference_fromErrorDocument() async throws {
        MockURLProtocol.handler = { req in
            (
                MockURLProtocol.jsonApiResponse(url: req.url!, status: 500),
                Data(#"{"errors":[{"id":"a1b2c3d4e5","status":"500","title":"Server error"}]}"#.utf8)
            )
        }
        let client = self.makeClient(token: "tok")

        do {
            _ = try await client.fetch(NewsTestResource.self, at: "news")
            XCTFail("Expected throw")
        } catch let error as JsonApiError {
            XCTAssertEqual(error.status, 500)
            XCTAssertEqual(error.reference, "a1b2c3d4e5", "the 10-hex id becomes the reference")
        }
    }

    func test_fetch_dropsNonHexOrWrongLengthReference() async throws {
        MockURLProtocol.handler = { req in
            // A resource-style id, not a 10-hex reference: must not be shown.
            (
                MockURLProtocol.jsonApiResponse(url: req.url!, status: 500),
                Data(#"{"errors":[{"id":"not-a-reference","status":"500"}]}"#.utf8)
            )
        }
        let client = self.makeClient(token: "tok")

        do {
            _ = try await client.fetch(NewsTestResource.self, at: "news")
            XCTFail("Expected throw")
        } catch let error as JsonApiError {
            XCTAssertNil(error.reference, "a non-10-hex id is not a reference")
        }
    }

    func test_fetch_callsOnProblem_onServerErrorWithReference() async {
        let problem = LockedValue<JsonApiServerProblem?>(nil)
        MockURLProtocol.handler = { req in
            (
                MockURLProtocol.jsonApiResponse(url: req.url!, status: 500),
                Data(#"{"errors":[{"id":"0011223344","status":"500","title":"down"}]}"#.utf8)
            )
        }
        let client = JsonApiClient(
            baseURL: baseURL,
            tokenProvider: { "tok" },
            onProblem: { reported, _ in problem.mutate { $0 = reported } },
            session: MockURLProtocol.makeSession()
        )

        _ = try? await client.fetch(NewsTestResource.self, at: "news")

        XCTAssertEqual(problem.value?.status, 500)
        XCTAssertEqual(problem.value?.reference, "0011223344", "the reference reaches the hook")
    }

    func test_fetch_doesNotCallOnProblem_onCorrectRejection() async {
        let called = LockedValue(false)
        // A 403 the plugin raises as a policy rejection (the access notice handles the block
        // / privileged ones; a wrong-client token is still a correct refusal).
        MockURLProtocol.handler = { req in
            (
                MockURLProtocol.jsonApiResponse(url: req.url!, status: 403),
                Data(#"{"errors":[{"status":"403","code":"app-connect-wrong-client"}]}"#.utf8)
            )
        }
        let client = JsonApiClient(
            baseURL: baseURL,
            tokenProvider: { "tok" },
            onProblem: { _, _ in called.mutate { $0 = true } },
            session: MockURLProtocol.makeSession()
        )

        _ = try? await client.fetch(NewsTestResource.self, at: "news")
        XCTAssertFalse(called.value, "a correct rejection is not a reportable problem")
    }

    func test_fetch_throws401_whenNoUnauthorizedHook() async throws {
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!, status: 401), Data())
        }
        let client = self.makeClient(token: "tok") // without onUnauthorized
        do {
            _ = try await client.fetch(NewsTestResource.self, at: "news")
            XCTFail("Expected throw")
        } catch let error as JsonApiError {
            XCTAssertEqual(error.status, 401)
        }
    }

    func test_fetch_throws401_whenRefreshDoesNotResolveIt() async throws {
        let refreshCalled = LockedValue(false)
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!, status: 401), Data())
        }
        let client = JsonApiClient(
            baseURL: baseURL,
            tokenProvider: { "tok" },
            onUnauthorized: { refreshCalled.mutate { $0 = true } },
            session: MockURLProtocol.makeSession()
        )

        do {
            _ = try await client.fetch(NewsTestResource.self, at: "news")
            XCTFail("Expected throw")
        } catch let error as JsonApiError {
            XCTAssertEqual(error.status, 401)
            XCTAssertTrue(refreshCalled.value, "onUnauthorized wurde aufgerufen, aber 401 blieb")
        }
    }

    // MARK: - Pagination

    func test_paginate_walksLinksNext_andTerminates() async throws {
        let p1 = try fixture("news-page-1")
        let p2 = try fixture("news-page-2")
        let calls = LockedValue(0)

        MockURLProtocol.handler = { req in
            calls.mutate { $0 += 1 }
            let url = req.url!.absoluteString
            if url.contains("page%5Bnumber%5D=2") || url.contains("page[number]=2") {
                return (MockURLProtocol.jsonApiResponse(url: req.url!), p2)
            }
            return (MockURLProtocol.jsonApiResponse(url: req.url!), p1)
        }

        let client = self.makeClient(token: "tok")
        var collected: [String] = []
        for try await item in client.paginate(NewsTestResource.self, at: "news", pageSize: 1) {
            collected.append(item.id)
        }
        XCTAssertEqual(collected, ["page1-news-1", "page2-news-1"])
        XCTAssertEqual(calls.value, 2, "Genau zwei Page-Requests, dann links.next == null")
    }

    func test_paginate_emitsPageSizeQueryParam() async throws {
        let p2EmptyNext = #"""
        {"data": [], "links": {"self": "/v1/news", "next": null}}
        """#
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!), Data(p2EmptyNext.utf8))
        }

        let client = self.makeClient(token: "tok")
        for try await _ in client.paginate(NewsTestResource.self, at: "news", pageSize: 50) { /* drain */ }

        let firstReq = MockURLProtocol.recordedRequests.first
        XCTAssertNotNil(firstReq)
        let qs = firstReq?.url?.query ?? ""
        XCTAssertTrue(
            qs.contains("page%5Blimit%5D=50") || qs.contains("page[limit]=50"),
            "Query muss page[limit]=50 enthalten (Stud.IP-Schema, nicht JSON:API-Standard page[size]) – war: \(qs)"
        )
    }

    // MARK: - Helpers

    private func makeClient(token: String) -> JsonApiClient {
        JsonApiClient(
            baseURL: self.baseURL,
            tokenProvider: { token },
            session: MockURLProtocol.makeSession()
        )
    }

    private func fixture(_ name: String) throws -> Data {
        let bundle = Bundle.module
        guard let url = bundle.url(forResource: name, withExtension: "json") else {
            // A missing fixture is a broken test, not a reason to skip it: a skip
            // keeps the run green while the case it covers is never exercised.
            throw MissingFixture(name: name)
        }
        return try Data(contentsOf: url)
    }

    private func runFetchAndAssertURL(
        path: String,
        filters: [String: String],
        includes: [String],
        expectedPath: String
    ) async throws {
        let body = try fixture("news-collection")
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!), body)
        }
        let client = self.makeClient(token: "tok")
        _ = try await client.fetch(
            NewsTestResource.self,
            at: path,
            filters: filters,
            includes: includes
        )
        let req = MockURLProtocol.recordedRequests.first
        XCTAssertEqual(req?.url?.path, expectedPath)
    }

    private func runFetchAndAssertQueryItems(
        path: String,
        filters: [String: String],
        includes: [String],
        mustContain expected: [String: String]
    ) async throws {
        let body = try fixture("news-collection")
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!), body)
        }
        let client = self.makeClient(token: "tok")
        _ = try await client.fetch(
            NewsTestResource.self,
            at: path,
            filters: filters,
            includes: includes
        )
        let req = MockURLProtocol.recordedRequests.first
        let comp = URLComponents(url: req!.url!, resolvingAgainstBaseURL: false)!
        let items = comp.queryItems ?? []
        for (key, value) in expected {
            XCTAssertTrue(
                items.contains(where: { $0.name == key && $0.value == value }),
                "Erwarteter Query-Param \(key)=\(value) fehlt in \(items)"
            )
        }
    }

    private func runFetchAndCaptureRequest(
        path: String,
        responseFixture: String,
        token: String = "tok"
    ) async throws -> URLRequest {
        let body = try fixture(responseFixture)
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!), body)
        }
        let client = self.makeClient(token: token)
        _ = try await client.fetch(NewsTestResource.self, at: path)
        return MockURLProtocol.recordedRequests.first!
    }

    // MARK: - Write paths (POST / PATCH / DELETE / Upload)

    /// Reads the JSON:API body of a POST request from `httpBodyStream` –
    /// `URLSession` moves the body from `URLRequest.httpBody` to
    /// `httpBodyStream` once it reaches the engine (i.e. when
    /// `URLProtocol` sees the request, `httpBody` is `nil`). Helper
    /// reads from both sources and returns the bytes for the body
    /// assertions.
    private func readBody(from request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let bufferSize = 4_096
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        while stream.hasBytesAvailable {
            let read = buffer.withUnsafeMutableBufferPointer { ptr in
                stream.read(ptr.baseAddress!, maxLength: bufferSize)
            }
            if read > 0 {
                data.append(buffer, count: read)
            } else {
                break
            }
        }
        return data
    }

    private func parseJsonObject(_ data: Data) throws -> [String: Any] {
        let obj = try JSONSerialization.jsonObject(with: data)
        guard let dict = obj as? [String: Any] else {
            throw JsonApiError(status: -1, code: "test", title: "Body ist kein JSON-Objekt")
        }
        return dict
    }

    // MARK: POST

    func test_post_sendsVndApiContentType_andEncodesBody() async throws {
        // Typical Stud.IP response to POST /messages → the created resource.
        let respJson = #"""
        {
          "data": {
            "type": "messages",
            "id": "msg-new-1",
            "attributes": {
              "subject": "Hallo",
              "message": "Welt",
              "is-read": false
            }
          }
        }
        """#
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!, status: 201), Data(respJson.utf8))
        }

        let client = self.makeClient(token: "tok")
        let body = JsonApiWriteBody(
            type: "messages",
            attributes: [
                "subject": .string("Hallo"),
                "message": .string("Welt")
            ],
            relationships: [
                "recipients": .toMany([("users", "user-42")])
            ]
        )
        let doc = try await client.post(MessageTestResource.self, body: body, at: "messages")

        // Decoding round-trip
        guard case let .single(msg) = doc.data else {
            return XCTFail("Expected single payload")
        }
        XCTAssertEqual(msg.id, "msg-new-1")
        XCTAssertEqual(msg.subject, "Hallo")
        XCTAssertFalse(msg.isRead)

        // Request asserts
        let req = try XCTUnwrap(MockURLProtocol.recordedRequests.first)
        XCTAssertEqual(req.httpMethod, "POST")
        XCTAssertEqual(
            req.value(forHTTPHeaderField: "Content-Type"),
            "application/vnd.api+json"
        )
        XCTAssertEqual(
            req.value(forHTTPHeaderField: "Accept"),
            "application/vnd.api+json"
        )
        XCTAssertEqual(
            req.value(forHTTPHeaderField: "Authorization"),
            "Bearer tok"
        )

        let bodyDict = try parseJsonObject(readBody(from: req))
        let dataDict = try XCTUnwrap(bodyDict["data"] as? [String: Any])
        XCTAssertEqual(dataDict["type"] as? String, "messages")
        XCTAssertNil(dataDict["id"], "POST darf keine id mitsenden – die wird vom Server vergeben")
        let attrs = try XCTUnwrap(dataDict["attributes"] as? [String: Any])
        XCTAssertEqual(attrs["subject"] as? String, "Hallo")
        XCTAssertEqual(attrs["message"] as? String, "Welt")

        let rels = try XCTUnwrap(dataDict["relationships"] as? [String: Any])
        let recipients = try XCTUnwrap(rels["recipients"] as? [String: Any])
        let arr = try XCTUnwrap(recipients["data"] as? [[String: Any]])
        XCTAssertEqual(arr.count, 1)
        XCTAssertEqual(arr[0]["type"] as? String, "users")
        XCTAssertEqual(arr[0]["id"] as? String, "user-42")
    }

    func test_post_throwsJsonApiError_on422() async throws {
        let errorBody = try fixture("news-error-422")
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!, status: 422), errorBody)
        }
        let client = self.makeClient(token: "tok")

        do {
            _ = try await client.post(
                MessageTestResource.self,
                body: JsonApiWriteBody(type: "messages", attributes: ["subject": .string("x")]),
                at: "messages"
            )
            XCTFail("Expected throw")
        } catch let error as JsonApiError {
            XCTAssertEqual(error.status, 422)
            XCTAssertEqual(error.code, "validation_failed")
        }
    }

    func test_post_callsOnUnauthorized_andRetries() async throws {
        let respJson = #"""
        {"data":{"type":"messages","id":"m1","attributes":{"subject":"s","message":"m","is-read":false}}}
        """#
        let callCount = LockedValue(0)
        let refreshCalled = LockedValue(false)

        MockURLProtocol.handler = { req in
            callCount.mutate { $0 += 1 }
            if callCount.value == 1 {
                return (MockURLProtocol.jsonApiResponse(url: req.url!, status: 401), Data())
            } else {
                return (MockURLProtocol.jsonApiResponse(url: req.url!, status: 201), Data(respJson.utf8))
            }
        }

        let client = JsonApiClient(
            baseURL: baseURL,
            tokenProvider: { "tok" },
            onUnauthorized: { refreshCalled.mutate { $0 = true } },
            session: MockURLProtocol.makeSession()
        )

        _ = try await client.post(
            MessageTestResource.self,
            body: JsonApiWriteBody(type: "messages", attributes: ["subject": .string("x")]),
            at: "messages"
        )
        XCTAssertEqual(callCount.value, 2, "Erster Call 401, zweiter Call 201")
        XCTAssertTrue(refreshCalled.value)
    }

    // MARK: PATCH (sparse fieldset)

    func test_patch_sendsSparseFieldset_withIdAndType() async throws {
        let respJson = #"""
        {"data":{"type":"messages","id":"msg-1","attributes":{"subject":"S","message":"M","is-read":true}}}
        """#
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!), Data(respJson.utf8))
        }
        let client = self.makeClient(token: "tok")

        let doc = try await client.patch(
            MessageTestResource.self,
            id: "msg-1",
            type: "messages",
            fields: ["is-read": .boolean(true)],
            at: "messages/msg-1"
        )

        guard case let .single(msg) = doc.data else {
            return XCTFail("Expected single payload")
        }
        XCTAssertTrue(msg.isRead)

        let req = try XCTUnwrap(MockURLProtocol.recordedRequests.first)
        XCTAssertEqual(req.httpMethod, "PATCH")
        XCTAssertEqual(req.url?.path, "/jsonapi.php/v1/messages/msg-1")
        XCTAssertEqual(
            req.value(forHTTPHeaderField: "Content-Type"),
            "application/vnd.api+json"
        )

        let bodyDict = try parseJsonObject(readBody(from: req))
        let dataDict = try XCTUnwrap(bodyDict["data"] as? [String: Any])
        XCTAssertEqual(dataDict["type"] as? String, "messages")
        XCTAssertEqual(dataDict["id"] as? String, "msg-1")
        let attrs = try XCTUnwrap(dataDict["attributes"] as? [String: Any])
        XCTAssertEqual(attrs.count, 1, "Sparse-Fieldset: nur das übergebene Feld darf im Body stehen")
        XCTAssertEqual(attrs["is-read"] as? Bool, true)
    }

    // MARK: DELETE

    func test_delete_sendsDeleteMethod_andSucceedsOn204() async throws {
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!, status: 204), Data())
        }
        let client = self.makeClient(token: "tok")

        try await client.delete(at: "messages/msg-1")

        let req = try XCTUnwrap(MockURLProtocol.recordedRequests.first)
        XCTAssertEqual(req.httpMethod, "DELETE")
        XCTAssertEqual(req.url?.path, "/jsonapi.php/v1/messages/msg-1")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer tok")
    }

    func test_delete_throwsJsonApiError_on404() async throws {
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!, status: 404), Data())
        }
        let client = self.makeClient(token: "tok")

        do {
            try await client.delete(at: "messages/missing")
            XCTFail("Expected throw")
        } catch let error as JsonApiError {
            XCTAssertEqual(error.status, 404)
        }
    }

    // MARK: Upload (multipart/form-data)

    func test_upload_sendsMultipartContentType_withBoundary_andSlugHeader() async throws {
        let respJson = #"""
        {"data":{"type":"file-refs","id":"fr-new-1","attributes":{"name":"Probe.pdf","size":12,"mkdate":"2026-05-03T10:00:00+00:00","chdate":"2026-05-03T10:00:00+00:00","mime-type":"application/pdf"}}}
        """#
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!, status: 201), Data(respJson.utf8))
        }
        let client = self.makeClient(token: "tok")

        let upload = MultipartUpload(
            fileData: Data("Hello world!".utf8),
            mimeType: "application/pdf",
            filename: "Probe.pdf"
        )
        let doc = try await client.upload(
            FileRefTestResource.self,
            multipart: upload,
            at: "folders/folder-7/file-refs"
        )

        guard case let .single(fileRef) = doc.data else {
            return XCTFail("Expected single payload")
        }
        XCTAssertEqual(fileRef.id, "fr-new-1")
        XCTAssertEqual(fileRef.name, "Probe.pdf")

        let req = try XCTUnwrap(MockURLProtocol.recordedRequests.first)
        XCTAssertEqual(req.httpMethod, "POST")

        let contentType = try XCTUnwrap(req.value(forHTTPHeaderField: "Content-Type"))
        XCTAssertTrue(
            contentType.hasPrefix("multipart/form-data; boundary="),
            "Content-Type muss multipart/form-data mit Boundary-Parameter sein – war: \(contentType)"
        )
        XCTAssertEqual(req.value(forHTTPHeaderField: "Slug"), "Probe.pdf")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Accept"), "application/vnd.api+json")
        XCTAssertEqual(req.value(forHTTPHeaderField: "Authorization"), "Bearer tok")

        // Body contains the boundary markers and our bytes.
        let bodyData = self.readBody(from: req)
        let bodyString = String(data: bodyData, encoding: .utf8) ?? ""
        let boundary = String(contentType.dropFirst("multipart/form-data; boundary=".count))
        XCTAssertTrue(
            bodyString.contains("--\(boundary)\r\n"),
            "Body muss mit --<boundary>\\r\\n beginnen"
        )
        XCTAssertTrue(
            bodyString.contains(#"name="file"; filename="Probe.pdf""#),
            "Multipart-Part muss filename=\"Probe.pdf\" tragen"
        )
        XCTAssertTrue(
            bodyString.contains("Content-Type: application/pdf\r\n"),
            "Multipart-Part muss MIME-Type tragen"
        )
        XCTAssertTrue(
            bodyString.contains("Hello world!"),
            "Multipart-Body muss die Datei-Bytes enthalten"
        )
        XCTAssertTrue(
            bodyString.hasSuffix("--\(boundary)--\r\n"),
            "Body muss mit closing delimiter --<boundary>--\\r\\n enden – war: \(bodyString.suffix(50))"
        )
    }

    func test_multipart_escapesAQuoteInTheFilename() {
        let payload = MultipartUpload(fileData: Data(), mimeType: "application/pdf", filename: #"Skript "neu".pdf"#)

        let body = String(bytes: JsonApiClient.encodeMultipart(payload, boundary: "b"), encoding: .utf8)

        XCTAssertEqual(body?.contains(#"filename="Skript %22neu%22.pdf""#), true)
    }

    func test_upload_percentEncodesUnicodeFilename_inSlugHeader() async throws {
        let respJson = #"""
        {"data":{"type":"file-refs","id":"fr-2","attributes":{"name":"Übungsblatt 1.pdf","size":1,"mkdate":"2026-05-03T10:00:00+00:00","chdate":"2026-05-03T10:00:00+00:00","mime-type":"application/pdf"}}}
        """#
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!, status: 201), Data(respJson.utf8))
        }
        let client = self.makeClient(token: "tok")

        _ = try await client.upload(
            FileRefTestResource.self,
            multipart: MultipartUpload(
                fileData: Data([0x25, 0x50, 0x44, 0x46]),
                mimeType: "application/pdf",
                filename: "Übungsblatt 1.pdf"
            ),
            at: "folders/f-1/file-refs"
        )

        let req = try XCTUnwrap(MockURLProtocol.recordedRequests.first)
        let slug = try XCTUnwrap(req.value(forHTTPHeaderField: "Slug"))
        // Stud.IP convention: the Slug header is URL-encoded so Unicode +
        // spaces transfer without header mangling.
        XCTAssertFalse(
            slug.contains(" "),
            "Slug-Header darf keine rohen Spaces enthalten – war: \(slug)"
        )
        XCTAssertTrue(
            slug.contains("%C3%9C") || slug.contains("%c3%9c"),
            "Ü muss als %C3%9C percent-encoded sein – war: \(slug)"
        )
    }

    func test_upload_rejectsCRLF_inFilename() async throws {
        // CRLF in the filename = header-injection vector. We do not accept
        // it further down in the slug-header build (edge validation).
        MockURLProtocol.handler = { _ in
            XCTFail("Request darf nicht abgesetzt werden – Validierung muss vorher fehlschlagen")
            return (MockURLProtocol.jsonApiResponse(url: URL(string: "https://x")!, status: 200), Data())
        }
        let client = self.makeClient(token: "tok")

        do {
            _ = try await client.upload(
                FileRefTestResource.self,
                multipart: MultipartUpload(
                    fileData: Data("x".utf8),
                    mimeType: "application/pdf",
                    filename: "Foo.pdf\r\nX-Injected: yes"
                ),
                at: "folders/f-1/file-refs"
            )
            XCTFail("Expected throw")
        } catch let error as JsonApiError {
            XCTAssertEqual(error.status, -1)
            XCTAssertEqual(error.code, "invalid_filename")
        }
    }

    func test_upload_callsOnUnauthorized_andRetries() async throws {
        let respJson = #"""
        {"data":{"type":"file-refs","id":"fr-3","attributes":{"name":"a.pdf","size":1,"mkdate":"2026-05-03T10:00:00+00:00","chdate":"2026-05-03T10:00:00+00:00","mime-type":"application/pdf"}}}
        """#
        let callCount = LockedValue(0)
        let refreshCalled = LockedValue(false)

        MockURLProtocol.handler = { req in
            callCount.mutate { $0 += 1 }
            if callCount.value == 1 {
                return (MockURLProtocol.jsonApiResponse(url: req.url!, status: 401), Data())
            } else {
                return (MockURLProtocol.jsonApiResponse(url: req.url!, status: 201), Data(respJson.utf8))
            }
        }

        let client = JsonApiClient(
            baseURL: baseURL,
            tokenProvider: { "tok" },
            onUnauthorized: { refreshCalled.mutate { $0 = true } },
            session: MockURLProtocol.makeSession()
        )

        _ = try await client.upload(
            FileRefTestResource.self,
            multipart: MultipartUpload(
                fileData: Data("x".utf8),
                mimeType: "application/pdf",
                filename: "a.pdf"
            ),
            at: "folders/f-1/file-refs"
        )

        XCTAssertEqual(callCount.value, 2)
        XCTAssertTrue(refreshCalled.value)
    }
}

// MARK: - Write-path test resources

/// Minimal message resource stub for the POST/PATCH tests. A decoupled
/// decoder shape is enough here; the domain resource lives elsewhere.
private struct MessageTestResource: JsonApiResource, Equatable {
    static let type = "messages"
    let id: String
    let subject: String
    let message: String
    let isRead: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case subject
        case message
        case isRead = "is-read"
    }
}

/// Minimal FileRef resource stub for the upload tests. The real domain
/// `FileRefResource` is unchanged; this mirrors only the fields relevant
/// to the wire layer.
private struct FileRefTestResource: JsonApiResource, Equatable {
    static let type = "file-refs"
    let id: String
    let name: String
    let size: Int
    let mkdate: Date
    let chdate: Date

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case size
        case mkdate
        case chdate
    }
}
