//
// ScheduleEntryResource.swift
// StudIpCore / JsonApi / Resources
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// JSON:API type `schedule-entries` (Stud.IP's personal schedule blocks).
//
// Server schema: `lib/classes/JsonApi/Schemas/ScheduleEntry.php`
// {
// "type": "schedule-entries",
// "id": "<entry-id>",
// "attributes": {
// "title": "Study group",
// "description": "With Anna + Bob, Library 3rd floor", // optional
// "start": "14:00", // HH:mm
// "end": "16:00", // HH:mm
// "weekday": 2, // 0 = Sun, 1 = Mon, …
// "color": "" // delivered empty by the server
// },
// "relationships": { "owner": { "data": { "type": "users", "id": "<user-id>" } } }
// }
//
// Mapping into ScheduleSlot/Origin/personal (see domain mapper).
//

import Foundation

/// Incoming JSON:API resource for personal schedule blocks
/// (`type = "schedule-entries"`).
public struct ScheduleEntryResource: JsonApiResource, Equatable {
    /// JSON:API resource type.
    public static let type = "schedule-entries"

    /// Stud.IP schedule entry ID.
    public let id: String

    /// Stud.IP `attributes.title` – user-set title of the block.
    public let title: String

    /// Stud.IP `attributes.description` – optional free-text description.
    public let description: String?

    /// Stud.IP `attributes.start` – wallclock `"HH:mm"`.
    public let start: TimeOfDay

    /// Stud.IP `attributes.end` – wallclock `"HH:mm"`.
    public let end: TimeOfDay

    /// Stud.IP `attributes.weekday` – 0 = Sunday, 1 = Monday, …, 6 = Saturday.
    public let weekday: Int

    /// Stud.IP `attributes.color` – hex code without `#`, empty string if
    /// no choice. Optional (some server versions send `null`).
    public let color: String?

    /// Creates a schedule entry resource from decoded values.
    public init(
        id: String,
        title: String,
        description: String? = nil,
        start: TimeOfDay,
        end: TimeOfDay,
        weekday: Int,
        color: String? = nil
    ) {
        self.id = id
        self.title = title
        self.description = description
        self.start = start
        self.end = end
        self.weekday = weekday
        self.color = color
    }

    enum CodingKeys: String, CodingKey {
        case id, title, description, start, end, weekday, color
    }
}
