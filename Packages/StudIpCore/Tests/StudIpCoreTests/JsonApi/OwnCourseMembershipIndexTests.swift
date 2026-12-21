//
//  OwnCourseMembershipIndexTests.swift
//  StudIpCoreTests / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests for `OwnCourseMembershipIndex` and, at the client level, the
//  property that motivates it: the current user's own colour marker for
//  *every* course is obtainable from a single paginated resource
//  (`users/{id}/course-memberships`) instead of paginating each course's
//  full member roster. On a large-university roster that per-course scan
//  cost 15–25+ page requests per course; this proves the replacement
//  costs one request set for the whole enrolment.
//

@testable import StudIpCore
import XCTest

final class OwnCourseMembershipIndexTests: StudIpTestCase {
    // MARK: - Pure index derivation

    func test_byCourseId_stripsUserSuffix_toRecoverCourseId() {
        let rows = [
            CourseMembershipResource(id: "course-a_user-1", permission: "autor", group: 3, userId: "user-1"),
            CourseMembershipResource(id: "course-b_user-1", permission: "dozent", group: 5, userId: "user-1")
        ]

        let index = OwnCourseMembershipIndex.byCourseId(rows, userId: "user-1")

        XCTAssertEqual(index.count, 2)
        XCTAssertEqual(index["course-a"]?.group, 3)
        XCTAssertEqual(index["course-b"]?.permission, "dozent")
    }

    func test_byCourseId_recoversCourseId_evenWhenIdContainsUnderscoreCourse() {
        // Defensive: real Stud.IP ids are underscore-free hashes, but if a
        // course id ever carried an underscore, the suffix strip must win
        // over the "prefix before first underscore" fallback.
        let rows = [
            CourseMembershipResource(id: "cid_with_underscore_user-9", permission: "user", group: 2, userId: "user-9")
        ]

        let index = OwnCourseMembershipIndex.byCourseId(rows, userId: "user-9")

        XCTAssertEqual(index["cid_with_underscore"]?.group, 2)
    }

    func test_byCourseId_fallsBackToPrefix_whenSuffixDoesNotMatchUser() {
        // A row whose id does not end in `_<userId>` (should not happen on
        // the own-membership endpoint, but be lenient) still yields the
        // course id from the part before the first underscore.
        let rows = [
            CourseMembershipResource(id: "course-x_someone-else", permission: "user", group: 1, userId: nil)
        ]

        let index = OwnCourseMembershipIndex.byCourseId(rows, userId: "user-1")

        XCTAssertEqual(index["course-x"]?.group, 1)
    }

    func test_byCourseId_skipsRowsWithoutUnderscore() {
        let rows = [
            CourseMembershipResource(id: "malformed", permission: "user", group: 4, userId: "user-1"),
            CourseMembershipResource(id: "course-ok_user-1", permission: "autor", group: 6, userId: "user-1")
        ]

        let index = OwnCourseMembershipIndex.byCourseId(rows, userId: "user-1")

        XCTAssertEqual(index.count, 1)
        XCTAssertNil(index["malformed"])
        XCTAssertEqual(index["course-ok"]?.group, 6)
    }

    func test_courseIdFromMembershipId_splitsOnTheFirstUnderscore() {
        XCTAssertEqual(OwnCourseMembershipIndex.courseId(fromMembershipId: "abc_def"), "abc")
        XCTAssertEqual(OwnCourseMembershipIndex.courseId(fromMembershipId: "abc_def_ghi"), "abc")
        XCTAssertNil(OwnCourseMembershipIndex.courseId(fromMembershipId: "_def"))
        XCTAssertNil(OwnCourseMembershipIndex.courseId(fromMembershipId: "nounderscore"))
    }

    func test_byCourseId_firstRowWins_onDuplicateCourse() {
        let rows = [
            CourseMembershipResource(id: "course-d_user-1", permission: "autor", group: 7, userId: "user-1"),
            CourseMembershipResource(id: "course-d_user-1", permission: "autor", group: 2, userId: "user-1")
        ]

        let index = OwnCourseMembershipIndex.byCourseId(rows, userId: "user-1")

        XCTAssertEqual(index["course-d"]?.group, 7)
    }

    func test_byCourseId_emptyInput_yieldsEmptyIndex() {
        XCTAssertTrue(OwnCourseMembershipIndex.byCourseId([], userId: "user-1").isEmpty)
    }

    // MARK: - Request-count property (client level)

    /// Draining the user's own memberships for a whole enrolment
    /// (here 24 courses) that fits in one page costs exactly **one**
    /// HTTP request – and that request hits the user-scoped endpoint,
    /// never the per-course roster. This guards against a per-course
    /// roster storm.
    func test_ownMembershipsForManyCourses_costOneRequest_onUserEndpoint() async throws {
        let userId = "user-1"
        let courseIds = (1 ... 24).map { "course-\($0)" }
        let page = Self.ownMembershipsPage(courseIds: courseIds, userId: userId)

        MockURLProtocol.reset()
        defer { MockURLProtocol.reset() }
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!), Data(page.utf8))
        }

        let client = try JsonApiClient(
            baseURL: XCTUnwrap(URL(string: "https://hs.example/jsonapi.php/v1/")),
            tokenProvider: { "tok" },
            session: MockURLProtocol.makeSession()
        )

        var collected: [CourseMembershipResource] = []
        for try await row in client.paginate(
            CourseMembershipResource.self,
            at: "users/\(userId)/course-memberships",
            pageSize: 200
        ) {
            collected.append(row)
        }

        // One page, one request – independent of the course count.
        XCTAssertEqual(MockURLProtocol.recordedRequests.count, 1)
        let hitPaths = MockURLProtocol.recordedRequests.compactMap { $0.url?.path }
        XCTAssertTrue(
            hitPaths.allSatisfy { $0.hasSuffix("/users/\(userId)/course-memberships") },
            "Only the user-scoped endpoint may be hit – was: \(hitPaths)"
        )
        XCTAssertFalse(
            hitPaths.contains { $0.contains("/courses/") && $0.hasSuffix("/memberships") },
            "The per-course roster endpoint must never be paginated"
        )

        // And the single response answers the colour for every course.
        let index = OwnCourseMembershipIndex.byCourseId(collected, userId: userId)
        XCTAssertEqual(index.count, courseIds.count)
        // "course-7" is the 7th course → enumeration index 6 → group 6 % 9.
        XCTAssertEqual(index["course-7"]?.group, 6 % 9)
    }

    // MARK: - Fixtures

    /// One JSON:API page carrying the caller's own membership row for each
    /// given course. `group` cycles 0–8 so tests can assert per-course
    /// values. `links.next` is null → the stream terminates after one page.
    private static func ownMembershipsPage(courseIds: [String], userId: String) -> String {
        let rows = courseIds.enumerated().map { index, courseId in
            """
            {
              "type": "course-memberships",
              "id": "\(courseId)_\(userId)",
              "attributes": { "permission": "autor", "group": \(index % 9) },
              "relationships": { "user": { "data": { "type": "users", "id": "\(userId)" } } }
            }
            """
        }.joined(separator: ",\n")
        return """
        { "data": [\(rows)], "links": { "self": "/v1/users/\(userId)/course-memberships", "next": null } }
        """
    }
}
