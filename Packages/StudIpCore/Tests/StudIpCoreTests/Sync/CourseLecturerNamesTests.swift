//
//  CourseLecturerNamesTests.swift
//  StudIpCoreTests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudIpCore
import XCTest

/// The course search reads a course's lecturers with one request and
/// leaves tutors out.
final class CourseLecturerNamesTests: StudIpTestCase {
    override func setUp() async throws {
        try await super.setUp()
        MockURLProtocol.reset()
    }

    override func tearDown() async throws {
        MockURLProtocol.reset()
        try await super.tearDown()
    }

    func test_oneFilteredRequestYieldsTheLecturersNames() async throws {
        let requested = LockedValue<[URL]>([])
        MockURLProtocol.handler = { request in
            let url = request.url!
            requested.mutate { $0.append(url) }
            return (MockURLProtocol.jsonApiResponse(url: url, status: 200), Data(Self.memberships.utf8))
        }
        let client = try JsonApiClient(
            baseURL: XCTUnwrap(URL(string: "https://hs.example/jsonapi.php/v1/")),
            tokenProvider: { "test-token" },
            session: MockURLProtocol.makeSession()
        )

        let names = try await client.courseLecturerNames(courseId: "c1")

        XCTAssertEqual(names, ["Prof. Dr. Ada Lovelace"])
        let urls = requested.value
        XCTAssertEqual(urls.count, 1)
        let url = try XCTUnwrap(urls.first)
        XCTAssertTrue(url.path.hasSuffix("/courses/c1/memberships"))
        let items = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(items.first { $0.name == "filter[permission]" }?.value, "dozent")
        XCTAssertEqual(items.first { $0.name == "include" }?.value, "user")
    }

    private static let memberships = """
    {"data":[
      {"id":"m1","type":"course-memberships","attributes":{"permission":"dozent"},
       "relationships":{"user":{"data":{"type":"users","id":"u1"}}}},
      {"id":"m2","type":"course-memberships","attributes":{"permission":"tutor"},
       "relationships":{"user":{"data":{"type":"users","id":"u2"}}}},
      {"id":"m3","type":"course-memberships","attributes":{"permission":"dozent"},
       "relationships":{"user":{"data":{"type":"users","id":"u3"}}}}
    ],"included":[
      {"id":"u1","type":"users","attributes":{"formatted-name":"Prof. Dr. Ada Lovelace"}},
      {"id":"u2","type":"users","attributes":{"formatted-name":"Alan Turing"}}
    ]}
    """
}
