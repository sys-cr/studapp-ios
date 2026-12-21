//
//  ServerProblemReportingTests.swift
//  StudIpCoreTests / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Which failed requests the client reports to the app: only a call that
//  failed for good, and only an answer support can do something with.
//

@testable import StudIpCore
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
import XCTest

final class ServerProblemReportingTests: StudIpTestCase {
    private static let base = URL(string: "https://hs.example/studip/jsonapi.php/v1/")!
    private static let empty = #"{"data":[]}"#
    private let problems = LockedValue<[JsonApiServerProblem]>([])

    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
    }

    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    private func client() -> JsonApiClient {
        JsonApiClient(
            baseURL: Self.base,
            tokenProvider: { "tok" },
            onProblem: { [problems] problem, _ in problems.mutate { $0.append(problem) } },
            session: MockURLProtocol.makeSession()
        )
    }

    /// Answers every request with `status`; `limit` restricts that to
    /// requests with this page size, all others get an empty list.
    private static func respond(_ status: Int, code: String? = nil, whenLimitIs limit: String? = nil) {
        MockURLProtocol.handler = { request in
            let url = request.url!
            let query = url.query?.removingPercentEncoding ?? ""
            if url.path.hasSuffix("users/me") {
                let me = #"{"data":{"type":"users","id":"u1","attributes":{"username":"u"}}}"#
                return (MockURLProtocol.jsonApiResponse(url: url), Data(me.utf8))
            }
            if let limit, query.contains("page[limit]=\(limit)") == false {
                return (MockURLProtocol.jsonApiResponse(url: url), Data(Self.empty.utf8))
            }
            let codeMember = code.map { #","code":"\#($0)""# } ?? ""
            let body = #"{"errors":[{"status":"\#(status)"\#(codeMember)}]}"#
            return (MockURLProtocol.jsonApiResponse(url: url, status: status), Data(body.utf8))
        }
    }

    // MARK: - Finally failed

    func test_refusedPageSize_thatTheSmallerOneRepairs_isNoProblem() async throws {
        Self.respond(500, whenLimitIs: "200")
        _ = try await self.client().ownCourseMemberships()
        XCTAssertEqual(self.problems.value, [])
    }

    func test_failureAtBothPageSizes_isOneProblem() async {
        Self.respond(500)
        _ = try? await self.client().ownCourseMemberships()
        XCTAssertEqual(self.problems.value.map(\.status), [500])
    }

    func test_failedWebLogin_staysSilent() async {
        Self.respond(500, code: "app-connect-web-login-failed")
        let url = await self.client().webLoginUrl(returnTo: "index.php")
        XCTAssertNil(url)
        XCTAssertEqual(self.problems.value, [])
    }

    func test_hold_dropsWhatIsNotReleased_andPassesOnToAnOuterHold() async {
        Self.respond(500)
        let client = self.client()
        let hold = ServerProblemHold()
        await ServerProblemHold.silently {
            _ = try? await hold.during { try await client.collectPages(CourseResource.self, at: "courses") }
            await hold.release()
        }
        XCTAssertEqual(self.problems.value, [], "the outer hold keeps it")

        _ = try? await hold.during { try await client.collectPages(CourseResource.self, at: "courses") }
        XCTAssertEqual(self.problems.value, [])
        await hold.release()
        await hold.release()
        XCTAssertEqual(self.problems.value.count, 1, "released once")
    }

    // MARK: - Worth reporting

    func test_maintenanceAnswers_areNoProblem_unlessThePluginNamesOne() {
        for status in [502, 503, 504] {
            XCTAssertNil(JsonApiError(status: status).reportableProblem, "\(status)")
            XCTAssertNil(JsonApiError(status: status, code: "proxy").reportableProblem, "\(status)")
            XCTAssertEqual(
                JsonApiError(status: status, code: "app-connect-keys-missing").reportableProblem?.code,
                "app-connect-keys-missing"
            )
        }
        XCTAssertNotNil(JsonApiError(status: 500).reportableProblem)
    }

    func test_alreadyRegistered_isNoProblem() {
        XCTAssertNil(JsonApiError(status: 409, code: "app-connect-already-registered").reportableProblem)
        XCTAssertNotNil(JsonApiError(status: 409, code: "app-connect-other-conflict").reportableProblem)
    }

    func test_onlyPluginCodes_reachTheNotice() {
        XCTAssertNil(JsonApiError(status: 500, code: "SQLSTATE[42S02]").reportableProblem?.code)
        let long = "app-connect-" + String(repeating: "x", count: 200)
        XCTAssertNil(JsonApiError(status: 500, code: long).reportableProblem?.code)
        XCTAssertNil(JsonApiError(status: 500, code: "app-connect-a\nb").reportableProblem?.code)
    }
}
