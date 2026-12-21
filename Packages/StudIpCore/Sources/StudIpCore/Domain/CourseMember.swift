//
// CourseMember.swift
// StudIpCore / Domain
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// A single member of a course (participant roster – lecturer read).
// Built from `GET /courses/{id}/memberships`: `label` → name,
// `permission` → role, `user` relationship → id.
//

import Foundation

/// One participant of a course, for the lecturer roster view.
public struct CourseMember: Hashable, Sendable, Identifiable, Codable {
    /// Stable id = the membership user id when present, else the membership id.
    public let id: String
    /// Display name, resolved from the included user's `formatted-name`
    /// (then `given+family`), falling back to the membership `label` and
    /// finally the `id` when the server delivers everything empty.
    public let name: String
    /// Stud.IP course role: `dozent`, `tutor`, `autor`, `user`.
    public let permission: String
    /// Visible e-mail from the related user (`User.email`,
    /// server-side privacy-gated via `get_visible_email`). `nil`/empty
    /// when the member hid it or the lecturer lacks visibility. Only used
    /// in the lecturer CSV export – never shown in the in-app roster.
    public let email: String?

    /// Creates a course member.
    public init(id: String, name: String, permission: String, email: String? = nil) {
        self.id = id
        self.name = name
        self.permission = permission
        self.email = email
    }

    /// Roster sort weight: teachers first, then tutors, authors, students.
    public var roleRank: Int {
        switch self.permission {
        case "dozent": 0
        case "tutor": 1
        case "autor": 2
        default: 3
        }
    }

    /// Localization key for the role label. Single source for both roster
    /// views (in-course section + Home quick-action list).
    public var roleLabelKey: String {
        switch self.permission {
        case "dozent": "feat.courses.participants.role.dozent"
        case "tutor": "feat.courses.participants.role.tutor"
        case "autor": "feat.courses.participants.role.autor"
        default: "feat.courses.participants.role.user"
        }
    }
}

public extension UserSummary {
    /// Builds a message recipient from a roster member. The composer needs
    /// only id + display name; `username` is irrelevant for a preset
    /// recipient. Single source for the per-member message launchers.
    init(member: CourseMember, orgId: String) {
        self.init(id: member.id, orgId: orgId, username: "", formattedName: member.name)
    }
}
