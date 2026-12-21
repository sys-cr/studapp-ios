//
// Semester.swift
// StudIpCore / Domain
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Domain type for Stud.IP semesters.
//
// Tenant-isolated via `orgId`. `isCurrent` comes from the server –
// not computed client-side from date bounds, because Stud.IP has its
// own transition rules (lecture-free periods, advanced cycles).
//

import Foundation

/// A Stud.IP semester.
///
/// Key within an institution: `id`. Unique across all institutions:
/// `(id, orgId)`.
public struct Semester: Hashable, Sendable, Codable, Identifiable {
    /// JSON:API `id`. Unique within the institution.
    public let id: String

    /// Institution slug (tenant isolation).
    public let orgId: String

    /// Display name, e.g. `"Summer semester 2026"`.
    public let title: String

    /// Short token, e.g. `"SoSe26"`. Empty if the institution does not maintain one.
    public let token: String

    /// Official semester start.
    public let start: Date

    /// Official semester end.
    public let end: Date

    /// Start of the lecture period (may be after `start`).
    public let startOfLectures: Date

    /// End of the lecture period (before `end`).
    public let endOfLectures: Date

    /// `false` = the server has hidden the semester – the UI should not
    /// show it in the default picker, but should still render it for
    /// already assigned courses.
    public let visible: Bool

    /// Server flag "current semester". Exactly one semester per
    /// institution is `true` (on conflict: the server decides).
    public let isCurrent: Bool

    /// Creates a semester.
    public init(
        id: String,
        orgId: String,
        title: String,
        token: String = "",
        start: Date,
        end: Date,
        startOfLectures: Date,
        endOfLectures: Date,
        visible: Bool = true,
        isCurrent: Bool = false
    ) {
        self.id = id
        self.orgId = orgId
        self.title = title
        self.token = token
        self.start = start
        self.end = end
        self.startOfLectures = startOfLectures
        self.endOfLectures = endOfLectures
        self.visible = visible
        self.isCurrent = isCurrent
    }
}

// MARK: - Mapping from JSON:API

public extension Semester {
    /// Builds a Semester from the JSON:API resource type.
    static func from(
        resource: SemesterResource,
        orgId: String
    ) -> Semester {
        Semester(
            id: resource.id,
            orgId: orgId,
            title: resource.title,
            token: resource.token,
            start: resource.start,
            end: resource.end,
            startOfLectures: resource.startOfLectures,
            endOfLectures: resource.endOfLectures,
            visible: resource.visible,
            isCurrent: resource.isCurrent
        )
    }
}

// MARK: - Sorting

public extension Semester {
    /// Stable sort: ascending by `start`. On equal `start` (Stud.IP demo
    /// semesters do overlap in practice) `id` decides lexicographically – no semantic
    /// meaning, but deterministic for snapshot tests.
    static func chronological(_ lhs: Semester, _ rhs: Semester) -> Bool {
        if lhs.start != rhs.start { return lhs.start < rhs.start }
        return lhs.id < rhs.id
    }
}

// MARK: - Schedule filter

public extension Semester {
    /// Unix timestamp inside the semester (its midpoint), as Stud.IP's
    /// `filter[timestamp]` on the schedule endpoint expects.
    var scheduleTimestamp: Int {
        Int(self.start.timeIntervalSince1970 + self.end.timeIntervalSince(self.start) / 2)
    }
}
