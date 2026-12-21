//
//  EventResource.swift
//  StudIpCore / JsonApi / Resources
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  JSON:API type `events`, incoming representation.
//
//  Decoded by the JsonApiClient and immediately converted into the
//  domain via Event/from(resource:orgId:courseId:) – the raw HTML
//  description is not persisted.
//

import Foundation

/// Incoming JSON:API resource for Stud.IP events (`type = "events"`).
///
/// **Wire-format quirk (Stud.IP 6.2):** `categories` is documented as
/// a list but the server actually emits it as a **single comma-
/// separated string** for legacy compatibility (matches the underlying
/// `seminare.categorie`-style storage). We accept both – array
/// (forward-compat) and string (current 6.2 reality) – via a custom
/// `init(from:)`, otherwise the whole `/users/{id}/events` collection
/// fails to decode and the Home-today widget + schedule tab stay empty.
public struct EventResource: JsonApiResource, Equatable {
    /// JSON:API resource type.
    public static let type = "events"

    /// Stud.IP event ID.
    public let id: String

    /// Course foreign key from `relationships.course.data.id` (Stud.IP 6.2
    /// course-bound events) – the JsonApiClient flattens that to a
    /// `course-id` decoder key. `nil` for global / non-course events.
    /// Drives the per-course color marker in the events list.
    public let courseId: String?

    /// Stud.IP `attributes.title` – event title.
    public let title: String

    /// Stud.IP `attributes.description` – **raw** description string.
    /// Some modules store HTML there; always filter through
    /// HtmlBodySanitizer. Optional – not every event has a description.
    public let description: String?

    /// Stud.IP `attributes.location` – location / room, optional.
    public let location: String?

    /// Stud.IP `attributes.categories` – list of category strings, optional.
    /// Normalized at decode time: server may send `["Lecture","Tutorial"]`
    /// or `"Lecture,Tutorial"` (or `""`). Always surfaces as the array
    /// form to the rest of the codebase.
    public let categories: [String]?

    /// Stud.IP `attributes.start` – start timestamp (Unix epoch s).
    public let start: Date

    /// Stud.IP `attributes.end` – end timestamp (Unix epoch s).
    public let end: Date

    /// Stud.IP `attributes.mkdate` – creation timestamp.
    public let mkdate: Date

    /// Stud.IP `attributes.chdate` – modification timestamp.
    public let chdate: Date

    /// Stud.IP `attributes.is-cancelled` – set on cancelled sessions of a
    /// course (`courses/{id}/events` returns them next to the regular
    /// ones). Missing means not cancelled.
    public let isCancelled: Bool

    /// `attributes.color` of the app-connect calendar route: the person's
    /// colour group of the owning course, 0–8 as in the Stud.IP web
    /// interface. `nil` for the core routes, which carry no colour, and for
    /// a value outside that range.
    public let colorGroup: Int?

    /// Creates an event resource from decoded values.
    public init(
        id: String,
        courseId: String? = nil,
        title: String,
        description: String? = nil,
        location: String? = nil,
        categories: [String]? = nil,
        start: Date,
        end: Date,
        mkdate: Date,
        chdate: Date,
        isCancelled: Bool = false,
        colorGroup: Int? = nil
    ) {
        self.id = id
        self.courseId = courseId
        self.title = title
        self.description = description
        self.location = location
        self.categories = categories
        self.start = start
        self.end = end
        self.mkdate = mkdate
        self.chdate = chdate
        self.isCancelled = isCancelled
        self.colorGroup = colorGroup
    }

    enum CodingKeys: String, CodingKey {
        case id, title, description, location, categories, start, end, mkdate, chdate
        case isCancelled = "is-cancelled"
        case color
        // JsonApiClient flattens `relationships.course.data.id` to
        // `course-id`. Other Stud.IP 6.2 candidate relationship names
        // for an event's owning course (`range`, `seminar`, `owner`)
        // are tried separately at decode time – see
        // `decodeCourseId(from:)`.
        case courseRelId = "course-id"
        case rangeRelId = "range-id"
        case seminarRelId = "seminar-id"
        case ownerRelId = "owner-id"
        case ownerRelType = "owner-type"
    }

    /// Decodes the event, tolerating a missing title and resolving the course from several relationship keys.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.description = try container.decodeIfPresent(String.self, forKey: .description)
        self.location = try container.decodeIfPresent(String.self, forKey: .location)
        self.start = try container.decode(Date.self, forKey: .start)
        self.end = try container.decode(Date.self, forKey: .end)
        self.mkdate = try container.decode(Date.self, forKey: .mkdate)
        self.chdate = try container.decode(Date.self, forKey: .chdate)
        self.isCancelled = (try? container.decodeIfPresent(Bool.self, forKey: .isCancelled)) ?? false
        self.colorGroup = (try? container.decodeIfPresent(Int.self, forKey: .color))
            .flatMap { Course.colorGroupRange.contains($0) ? $0 : nil }
        self.categories = try Self.decodeCategories(from: container)
        self.courseId = Self.decodeCourseId(from: container)
    }

    /// Tries the possible relationship names that Stud.IP uses for the
    /// course relationship of an event in order. Returns the first hit.
    /// Nil if none is set (= event with no course binding, e.g. global
    /// university appointments). An `owner` of another type than `courses`
    /// – the person owning a personal `calendar-events` entry – names no
    /// course.
    private static func decodeCourseId(
        from container: KeyedDecodingContainer<CodingKeys>
    ) -> String? {
        let ownerType = try? container.decodeIfPresent(String.self, forKey: .ownerRelType)
        let ownerIsCourse = ownerType.map { $0 == "courses" } ?? true
        for key in [CodingKeys.courseRelId, .rangeRelId, .seminarRelId, .ownerRelId] {
            if key == .ownerRelId, ownerIsCourse == false { continue }
            if let id = try? container.decodeIfPresent(String.self, forKey: key),
               id.isNotEmpty {
                return id
            }
        }
        return nil
    }

    /// Accepts `["a","b"]`, `"a,b"`, `""`, `null`, or missing key, and
    /// always surfaces an `[String]?` (whitespace-trimmed, empties
    /// dropped). String form is the actual Stud.IP 6.2 wire format –
    /// see the type-level doc comment.
    private static func decodeCategories(
        from container: KeyedDecodingContainer<CodingKeys>
    ) throws -> [String]? {
        if let array = try? container.decodeIfPresent([String].self, forKey: .categories) {
            return array
        }
        if let raw = try container.decodeIfPresent(String.self, forKey: .categories) {
            let parts = raw
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter(\.isNotEmpty)
            return parts.isEmpty ? nil : parts
        }
        return nil
    }
}
