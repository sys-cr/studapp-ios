//
//  CourseLecturerNames.swift
//  StudIpCore / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import Foundation

public extension JsonApiClient {
    /// Names of the course's lecturers without its tutors, in one request.
    /// A lecturer whose name Stud.IP withholds is left out.
    func courseLecturerNames(courseId: String, retry: RateLimitRetry = .standard) async throws -> [String] {
        let (memberships, included) = try await retry.run {
            try await self.fetchAllPages(
                CourseMembershipResource.self,
                at: "courses/\(courseId)/memberships",
                filters: ["permission": "dozent"],
                includes: ["user"],
                allowsPartial: true
            )
        }
        let nameByUserId = JsonApiLecturerCommunicationRepository.userNameIndex(from: included)
        return memberships
            .filter { $0.permission == "dozent" }
            .map {
                JsonApiLecturerCommunicationRepository.resolveName(
                    resource: $0, nameByUserId: nameByUserId, fallback: ""
                )
            }
            .filter { !$0.isEmpty }
    }
}
