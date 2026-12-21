//
//  OwnCourseMembershipIndex.swift
//  StudIpCore / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Maps the current user's *own* course-membership rows to a
//  `courseId → membership` dictionary.
//
//  Motivation: discovering the current user's colour marker
//  (`seminar_user.gruppe`) and role by paginating the **full member
//  roster** of every course (`GET /courses/{id}/memberships`) would
//  cost many pages *per course* at a large university – hundreds of
//  HTTP requests that starve the rest of the cold-start sync.
//
//  The user's own membership for *all* their courses is already
//  available as a single collection under
//  `GET /users/{id}/course-memberships`. That endpoint returns exactly
//  one row per enrolled course (the caller's own), so one paginated
//  resource replaces the per-course roster storm. This helper turns
//  that collection into a lookup keyed by course.
//

import Foundation

/// Pure derivation over the current user's own course-membership rows.
///
/// Stateless namespace – kept separate from the networking layer so the
/// id-parsing rules can be unit-tested without a live server.
public enum OwnCourseMembershipIndex {
    /// Builds a `courseId → membership` lookup from the current user's own
    /// membership rows (as returned by `GET /users/{id}/course-memberships`).
    ///
    /// Membership id convention in Stud.IP 6.2 is `"<courseId>_<userId>"`.
    /// The `courseId` is recovered by
    /// stripping the trailing `"_<userId>"`; on the rare row that does not
    /// carry the expected suffix we fall back to the substring before the
    /// first underscore (courseId/userId are underscore-free hashes, so the
    /// two agree). Rows without any underscore are skipped.
    ///
    /// On the off chance the same course appears twice, the **first** row
    /// wins – the collection is the caller's own memberships, so duplicates
    /// are not expected in practice.
    ///
    /// - Parameters:
    ///   - memberships: the caller's own membership rows.
    ///   - userId: the logged-in user's Stud.IP id, used to strip the suffix.
    /// - Returns: a dictionary keyed by course id.
    public static func byCourseId(
        _ memberships: [CourseMembershipResource],
        userId: String
    ) -> [String: CourseMembershipResource] {
        let suffix = "_\(userId)"
        var result: [String: CourseMembershipResource] = [:]
        for membership in memberships {
            guard let courseId = self.courseId(from: membership.id, suffix: suffix) else {
                continue
            }
            if result[courseId] == nil {
                result[courseId] = membership
            }
        }
        return result
    }

    /// Course part of a `"<courseId>_<userId>"` membership id, split on
    /// the first underscore (course ids are underscore-free hashes).
    /// `nil` for ids without an underscore or with an empty course part.
    public static func courseId(fromMembershipId membershipId: String) -> String? {
        guard let separator = membershipId.firstIndex(of: "_") else { return nil }
        let courseId = membershipId[..<separator]
        return courseId.isEmpty ? nil : String(courseId)
    }

    /// Recovers the course id from a membership id of the form
    /// `"<courseId>_<userId>"`. Returns `nil` for ids that carry no
    /// underscore at all (malformed / system rows).
    private static func courseId(from membershipId: String, suffix: String) -> String? {
        if membershipId.hasSuffix(suffix), membershipId.count > suffix.count {
            return String(membershipId.dropLast(suffix.count))
        }
        return self.courseId(fromMembershipId: membershipId)
    }
}
