//
// SemesterResource.swift
// StudIpCore / JsonApi / Resources
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// JSON:API type `semesters`, incoming representation.
//
// Source: `GET /semesters` (unauthenticated possible, see internal
// docs §Read-Routes).
//
// Decoded by the JsonApiClient and immediately converted into the
// domain via Semester/from(resource:orgId:).
//

import Foundation

/// Incoming JSON:API resource for Stud.IP semesters (`type = "semesters"`).
///
/// The `attributes` are flat-decoded by the JsonApiClient – `id` comes
/// from the JSON:API resource top level, the rest from the `attributes`
/// object. Stud.IP uses **kebab-case** for multi-part attribute names
/// (`start-of-lectures`, `is-current`); we map them onto camelCase
/// properties through explicit CodingKeys.
public struct SemesterResource: JsonApiResource, Equatable {
    /// JSON:API resource type.
    public static let type = "semesters"

    /// Stud.IP semester ID.
    public let id: String

    /// Stud.IP `attributes.title` – display name, e.g. `"Summer semester 2026"`.
    public let title: String

    /// Stud.IP `attributes.token` – short form, e.g. `"SoSe26"`. May be
    /// empty when the institution does not maintain a short name – old
    /// default Stud.IP demo semesters have `""` here.
    public let token: String

    /// Stud.IP `attributes.start` – official semester start.
    public let start: Date

    /// Stud.IP `attributes.end` – official semester end.
    public let end: Date

    /// Stud.IP `attributes.start-of-lectures` – start of the lecture
    /// period (may be after `start`, since semester ≠ lecture period).
    public let startOfLectures: Date

    /// Stud.IP `attributes.end-of-lectures` – end of the lecture period
    /// (before `end`).
    public let endOfLectures: Date

    /// Stud.IP `attributes.visible` – `false` hides the semester in the
    /// default listing (the admin tool can still assign it).
    public let visible: Bool

    /// Stud.IP `attributes.is-current` – server flag "today falls in
    /// `[start, end]`". We trust the server and do not recompute from
    /// the date bounds.
    public let isCurrent: Bool

    /// Creates a semester resource from decoded values.
    public init(
        id: String,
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
        self.title = title
        self.token = token
        self.start = start
        self.end = end
        self.startOfLectures = startOfLectures
        self.endOfLectures = endOfLectures
        self.visible = visible
        self.isCurrent = isCurrent
    }

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case token
        case start
        case end
        case startOfLectures = "start-of-lectures"
        case endOfLectures = "end-of-lectures"
        case visible
        case isCurrent = "is-current"
    }
}
