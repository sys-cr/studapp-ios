//
//  UserEventsRouteTests.swift
//  StudIpCoreTests / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The app-connect calendar route: the request it is asked with, paging by
//  offset until `meta.page.total`, the colour of course dates and the error
//  codes that send the app back to the core way.
//

@testable import StudIpCore
import XCTest

final class UserEventsRouteTests: StudIpTestCase {
    private let baseURL = URL(string: "https://studip.example.org/jsonapi.php/v1/")!

    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    // MARK: - Request

    func test_url_carriesTimestampOffsetAndTheLargestLimit() throws {
        let url = try JsonApiClient.userEventsURL(
            base: self.baseURL,
            start: Date(timeIntervalSince1970: 1_793_000_000.7),
            offset: 100
        )
        let parts = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(parts.path, "/jsonapi.php/v1/app-connect/user-events")
        let query = Dictionary(uniqueKeysWithValues: (parts.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(query["filter[timestamp]"], "1793000000")
        XCTAssertEqual(query["page[offset]"], "100")
        XCTAssertEqual(query["page[limit]"], "100")
    }

    // MARK: - Paging

    func test_pagesByOffsetUntilTheTotal() async throws {
        let offsets = LockedValue<[String]>([])
        MockURLProtocol.handler = { request in
            let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let offset = query.first { $0.name == "page[offset]" }?.value ?? "?"
            offsets.mutate { $0.append(offset) }
            let count = offset == "0" ? 100 : 50
            let first = Int(offset) ?? 0
            let items = (first ..< first + count).map { EventSyncUserEventsTests.personalEvent(id: "p-\($0)") }
            let body = #"{"data":["# + items.joined(separator: ",")
                + #"],"meta":{"page":{"offset":\#(first),"limit":100,"total":150}}}"#
            return (MockURLProtocol.jsonApiResponse(url: request.url!), Data(body.utf8))
        }
        let client = self.makeClient()

        let events = try await client.userEvents(windowStart: Date(timeIntervalSince1970: 1_793_000_000))

        XCTAssertEqual(offsets.value, ["0", "100"])
        XCTAssertEqual(events.count, 150)
        XCTAssertEqual(Set(events.map(\.id)).count, 150)
    }

    func test_emptyWindow_isOneRequest() async throws {
        let requests = LockedValue(0)
        MockURLProtocol.handler = { request in
            requests.mutate { $0 += 1 }
            let body = #"{"data":[],"meta":{"page":{"offset":0,"limit":100,"total":0}}}"#
            return (MockURLProtocol.jsonApiResponse(url: request.url!), Data(body.utf8))
        }

        let events = try await self.makeClient().userEvents(windowStart: Date())

        XCTAssertTrue(events.isEmpty)
        XCTAssertEqual(requests.value, 1)
    }

    // MARK: - Decoding

    func test_courseDate_carriesCourseColourAndCancellation() throws {
        let body = #"{"data":["# + EventSyncUserEventsTests.courseEvent(id: "d-1", color: 0) + "]}"
        let document = try JsonApiClient.decodeDocument(EventResource.self, from: Data(body.utf8))
        let event = try XCTUnwrap(document.data.items.first)
        XCTAssertEqual(event.courseId, "c-1")
        XCTAssertEqual(event.colorGroup, 0, "0 is a colour too")
        XCTAssertTrue(event.isCancelled)
        XCTAssertEqual(event.categories, ["Sitzung"])
    }

    func test_colourOutsideTheGroups_isDropped() throws {
        let body = #"{"data":["# + EventSyncUserEventsTests.courseEvent(id: "d-1", color: 12) + "]}"
        let document = try JsonApiClient.decodeDocument(EventResource.self, from: Data(body.utf8))
        XCTAssertNil(document.data.items.first?.colorGroup)
    }

    func test_personalEntry_ownedByThePerson_namesNoCourse() throws {
        let body = #"{"data":["# + EventSyncUserEventsTests.personalEvent(id: "p-1") + "]}"
        let document = try JsonApiClient.decodeDocument(EventResource.self, from: Data(body.utf8))
        let event = try XCTUnwrap(document.data.items.first)
        XCTAssertNil(event.courseId)
        XCTAssertNil(event.colorGroup)
        XCTAssertFalse(event.isCancelled)
    }

    // MARK: - Error codes

    func test_switchedOffAnswers_countAsRouteGone() {
        XCTAssertTrue(JsonApiError(status: 404, code: "app-connect-feature-off").isAppConnectRouteSwitchedOff)
        XCTAssertTrue(JsonApiError(status: 404, code: "app-connect-disabled").isAppConnectRouteSwitchedOff)
        XCTAssertTrue(JsonApiError(status: 404, code: "app-connect-ical-key-disabled").isAppConnectRouteSwitchedOff)
        XCTAssertTrue(JsonApiError(status: 404).isAppConnectRouteSwitchedOff, "a site without the plugin")
        XCTAssertFalse(JsonApiError(status: 403, code: "app-connect-wrong-client").isAppConnectRouteSwitchedOff)
        XCTAssertFalse(JsonApiError(status: 400, code: "app-connect-invalid-page").isAppConnectRouteSwitchedOff)
        XCTAssertFalse(JsonApiError(status: 500).isAppConnectRouteSwitchedOff)
    }

    func test_appConnectCode_readsTheFirstErrorsCode() {
        let error = JsonApiClient.parseError(
            status: 403,
            data: Data(#"{"errors":[{"status":"403","code":"app-connect-wrong-client"}]}"#.utf8)
        )
        XCTAssertEqual(error.appConnectCode, .wrongClient)
        XCTAssertNil(JsonApiError(status: 400, code: "something-else").appConnectCode)
    }

    private func makeClient() -> JsonApiClient {
        JsonApiClient(baseURL: self.baseURL, tokenProvider: { "tok" }, session: MockURLProtocol.makeSession())
    }
}
