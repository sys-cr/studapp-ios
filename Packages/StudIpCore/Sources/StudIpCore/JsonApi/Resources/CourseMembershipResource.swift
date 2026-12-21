//
// CourseMembershipResource.swift
// StudIpCore / JsonApi / Resources
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// JSON:API type `course-memberships`, incoming representation.
//
// Source: `GET /courses/{id}/memberships`
// (see `JsonApi/Routes/Courses/CoursesMembershipsIndex.php`).
//
// Delivers all member records per course. Stud.IP's schema
// (`JsonApi/Schemas/CourseMember.php`) exposes the fields:
// - `permission` → role (dozent/tutor/autor/user)
// - `position` → sort index
// - `group` → user color choice (`seminar_user.gruppe`, 0–8)
// - `mkdate` → join date
// - `label` → optional label text
//
// We use the `group` field to mirror the current user's
// course color marker (their calendar counterpart in the web UI).
// Other fields are passed through but not persisted.
//

import Foundation

/// Incoming JSON:API resource for course memberships
/// (`type = "course-memberships"`).
///
/// We deliberately decode only the fields we currently use – new
/// Stud.IP fields are therefore **not** breaking (the decoder ignores
/// unknown keys).
public struct CourseMembershipResource: JsonApiResource, Equatable {
    /// JSON:API resource type.
    public static let type = "course-memberships"

    /// Stud.IP membership ID.
    public let id: String

    /// Stud.IP `attributes.permission` – Stud.IP course role (`dozent`,
    /// `tutor`, `autor`, `user`).
    public let permission: String

    /// Stud.IP `attributes.group` – user-specific color marker
    /// (`seminar_user.gruppe`, 0–8). Every value, 0 included, is a colour.
    public let group: Int

    /// Stud.IP `relationships.user.data.id` – the JSON:API id of the
    /// user behind this membership row. Flattened by the JSON:API
    /// decoder as `user-id` (same trick as `start-semester-id` on
    /// `CourseResource`). `nil` only on malformed records – Stud.IP
    /// always emits the relation for valid memberships.
    public let userId: String?

    /// Stud.IP `attributes.label` – the member's display name. May be empty
    /// for system-owned rows; the participant roster falls back to the user id.
    public let label: String

    /// Creates a membership resource from decoded values.
    public init(
        id: String,
        permission: String,
        group: Int = 0,
        userId: String? = nil,
        label: String = ""
    ) {
        self.id = id
        self.permission = permission
        self.group = max(0, min(8, group))
        self.userId = userId
        self.label = label
    }

    enum CodingKeys: String, CodingKey {
        case id
        case permission
        case group
        case userId = "user-id"
        case label
    }

    /// Decodes the membership, tolerating missing or `null` attributes.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        // Tolerate omission / null – Stud.IP 6.2 occasionally drops
        // `permission` for system-owned memberships, and `group` is
        // null whenever the user has not picked a color (instead of
        // 0 as documented). The field name is plain `group` (not `gruppe` or similar)
        // and decodes as Int directly.
        self.permission = try container.decodeIfPresent(String.self, forKey: .permission) ?? ""
        let raw = try container.decodeIfPresent(Int.self, forKey: .group) ?? 0
        self.group = max(0, min(8, raw))
        self.userId = try container.decodeIfPresent(String.self, forKey: .userId)
        self.label = try container.decodeIfPresent(String.self, forKey: .label) ?? ""
    }
}
