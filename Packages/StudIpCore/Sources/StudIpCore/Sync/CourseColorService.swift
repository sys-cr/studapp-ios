//
//  CourseColorService.swift
//  StudIpCore / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  A course's colour starts as the Stud.IP colour group of the person's
//  membership. Changing it in the app stays in the app: the tones follow
//  the colour scheme anyway, so Stud.IP is not written. The choice is
//  recorded so the colour sync does not overwrite it with the server's.
//

import Foundation

/// Changes the colour of a course on this device.
public struct CourseColorService: Sendable {
    /// The group was outside Stud.IP's colours; nothing changed.
    public struct InvalidGroup: Error, Equatable, Sendable {
        /// The rejected group.
        public let group: Int
    }

    private let courseRepository: any CourseRepository
    private let recordChoice: @Sendable (_ courseId: String, _ orgId: String) async -> Void

    /// Creates the service.
    ///
    /// - Parameters:
    ///   - courseRepository: Local course store.
    ///   - recordChoice: Remembers that the person chose this course's colour.
    public init(
        courseRepository: any CourseRepository,
        recordChoice: @Sendable @escaping (_ courseId: String, _ orgId: String) async -> Void
    ) {
        self.courseRepository = courseRepository
        self.recordChoice = recordChoice
    }

    /// Sets the colour group (0 … 8) of `courseId` and records the choice.
    public func setColorGroup(_ group: Int, courseId: String, orgId: String) async throws {
        guard Course.colorGroupRange.contains(group) else { throw InvalidGroup(group: group) }
        try await self.courseRepository.updateColorGroup(group, id: courseId, orgId: orgId)
        await self.recordChoice(courseId, orgId)
    }
}
