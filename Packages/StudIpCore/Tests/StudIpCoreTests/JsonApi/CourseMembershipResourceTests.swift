//
//  CourseMembershipResourceTests.swift
//  StudIpCoreTests / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Freeze tests for the `course-memberships` decoder. The course-
//  detail lecturers card and (later) the participants list both
//  depend on the `user-id` relationship being surfaced through
//  the flat-decoder shortcut – any wire-format drift on that
//  relationship would silently empty the card.
//

@testable import StudIpCore
import XCTest

final class CourseMembershipResourceTests: StudIpTestCase {
    func test_decodes_permissionAndGroup() throws {
        let json = #"""
        {
          "id": "course-1_user-1",
          "permission": "dozent",
          "group": 3
        }
        """#
        let resource = try JSONDecoder().decode(
            CourseMembershipResource.self,
            from: Data(json.utf8)
        )
        XCTAssertEqual(resource.id, "course-1_user-1")
        XCTAssertEqual(resource.permission, "dozent")
        XCTAssertEqual(resource.group, 3)
        XCTAssertNil(resource.userId)
    }

    func test_decodes_userIdFromFlattenedRelationship() throws {
        // Simulates the post-flattening shape produced by
        // `JsonApiClient.decodeResource` for a wire response with
        // `relationships.user.data.id`.
        let json = #"""
        {
          "id": "course-1_user-1",
          "permission": "dozent",
          "group": 0,
          "user-id": "u-42"
        }
        """#
        let resource = try JSONDecoder().decode(
            CourseMembershipResource.self,
            from: Data(json.utf8)
        )
        XCTAssertEqual(resource.userId, "u-42")
    }

    func test_clamps_groupValueToValidRange() throws {
        let json = #"""
        { "id": "x", "permission": "autor", "group": 99 }
        """#
        let resource = try JSONDecoder().decode(
            CourseMembershipResource.self,
            from: Data(json.utf8)
        )
        XCTAssertEqual(resource.group, 8)
    }

    func test_tolerates_missingPermissionAndGroup() throws {
        let json = #"""
        { "id": "x" }
        """#
        let resource = try JSONDecoder().decode(
            CourseMembershipResource.self,
            from: Data(json.utf8)
        )
        XCTAssertEqual(resource.permission, "")
        XCTAssertEqual(resource.group, 0)
        XCTAssertNil(resource.userId)
    }
}
