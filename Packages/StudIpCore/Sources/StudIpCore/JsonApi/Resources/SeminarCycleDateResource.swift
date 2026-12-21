//
// SeminarCycleDateResource.swift
// StudIpCore / JsonApi / Resources
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// JSON:API type `seminar-cycle-dates` (Stud.IP's course-bound recurring
// dates).
//
// Server schema: `lib/classes/JsonApi/Schemas/SeminarCycleDate.php`
// {
// "type": "seminar-cycle-dates",
// "id": "<cycle-id>",
// "attributes": {
// "title": "INF-1101 Algorithms",
// "description": "Tutorial in lecture hall", // optional
// "start": "08:15",
// "end": "09:45",
// "weekday": 1, // 0–6
// "recurrence": {
// "FREQ": "WEEKLY",
// "INTERVAL": 1,
// "DTSTART": "2026-04-15T08:15:00+02:00",
// "UNTIL": "2026-07-12T09:45:00+02:00",
// "EXDATES": ["2026-05-01T08:15:00+02:00"] // optional, may be absent
// },
// "locations": ["Lecture hall 3", "1101.A.404"]
// },
// "relationships": { "owner": { "data": { "type": "courses", "id": "<course-id>" } } }
// }
//
// Mapping into ScheduleSlot/Origin/course(courseId:) (the sender's
// `owner` relationship provides the courseId).
//

import Foundation

/// Incoming JSON:API resource for course-bound schedule cycles
/// (`type = "seminar-cycle-dates"`).
public struct SeminarCycleDateResource: JsonApiResource, Equatable {
    /// JSON:API resource type.
    public static let type = "seminar-cycle-dates"

    /// Stud.IP cycle ID.
    public let id: String

    /// Stud.IP `attributes.title` – server-composed from
    /// `<course-number> <name>`. Already display-ready.
    public let title: String

    /// Stud.IP `attributes.description` – cycle description ("Tutorial",
    /// "Lab", …). Optional.
    public let description: String?

    /// Stud.IP `attributes.start` – wallclock `"HH:mm"`.
    public let start: TimeOfDay

    /// Stud.IP `attributes.end` – wallclock `"HH:mm"`.
    public let end: TimeOfDay

    /// Stud.IP `attributes.weekday` – 0 = Sunday, 1 = Monday, …, 6 = Saturday.
    public let weekday: Int

    /// Stud.IP `attributes.recurrence` – RRULE-light. **Mandatory** in
    /// `seminar-cycle-dates` per the server schema, treated as
    /// non-optional in the decoder.
    public let recurrence: RecurrenceWire

    /// Stud.IP `attributes.locations` – list of room strings.
    public let locations: [String]

    /// Wire format of the recurrence – converted via the domain mapper
    /// into WeeklyRecurrence. Local here because the JSON form is highly
    /// domain-specific.
    public struct RecurrenceWire: Equatable, Codable, Sendable {
        /// Recurrence frequency (`FREQ`).
        public let freq: String
        /// Recurrence interval (`INTERVAL`).
        public let interval: Int
        /// First occurrence (`DTSTART`).
        public let dtstart: Date
        /// End of the recurrence (`UNTIL`).
        public let until: Date
        /// Excluded occurrence dates (`EXDATES`).
        public let exdates: [Date]

        /// Creates a recurrence value.
        public init(
            freq: String,
            interval: Int,
            dtstart: Date,
            until: Date,
            exdates: [Date] = []
        ) {
            self.freq = freq
            self.interval = interval
            self.dtstart = dtstart
            self.until = until
            self.exdates = exdates
        }

        /// The Stud.IP server sends iCal-style `UPPERCASE` keys.
        enum CodingKeys: String, CodingKey {
            case freq = "FREQ"
            case interval = "INTERVAL"
            case dtstart = "DTSTART"
            case until = "UNTIL"
            case exdates = "EXDATES"
        }

        /// Decodes the recurrence; a missing `EXDATES` key yields no exclusions.
        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            self.freq = try container.decode(String.self, forKey: .freq)
            self.interval = try container.decode(Int.self, forKey: .interval)
            self.dtstart = try Self.decodeDate(container, key: .dtstart)
            self.until = try Self.decodeDate(container, key: .until)
            // EXDATES can arrive as an array of ISO-8601 strings OR be
            // absent entirely, depending on whether the cycle has exceptions.
            if container.contains(.exdates) {
                let raws = try container.decode([String].self, forKey: .exdates)
                self.exdates = raws.compactMap { Self.formatter.date(from: $0) }
            } else {
                self.exdates = []
            }
        }

        /// Encodes dates as ISO-8601 strings and omits empty `EXDATES`.
        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(self.freq, forKey: .freq)
            try container.encode(self.interval, forKey: .interval)
            try container.encode(Self.formatter.string(from: self.dtstart), forKey: .dtstart)
            try container.encode(Self.formatter.string(from: self.until), forKey: .until)
            if !self.exdates.isEmpty {
                try container.encode(
                    self.exdates.map { Self.formatter.string(from: $0) },
                    forKey: .exdates
                )
            }
        }

        private static let formatter: ISO8601DateFormatter = {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime]
            return f
        }()

        private static func decodeDate(
            _ container: KeyedDecodingContainer<CodingKeys>,
            key: CodingKeys
        ) throws -> Date {
            let raw = try container.decode(String.self, forKey: key)
            guard let parsed = Self.formatter.date(from: raw) else {
                throw DecodingError.dataCorruptedError(
                    forKey: key,
                    in: container,
                    debugDescription: "Invalid ISO-8601 date '\(raw)' for \(key.stringValue)"
                )
            }
            return parsed
        }
    }

    /// Creates a cycle resource from decoded values.
    public init(
        id: String,
        title: String,
        description: String? = nil,
        start: TimeOfDay,
        end: TimeOfDay,
        weekday: Int,
        recurrence: RecurrenceWire,
        locations: [String] = []
    ) {
        self.id = id
        self.title = title
        self.description = description
        self.start = start
        self.end = end
        self.weekday = weekday
        self.recurrence = recurrence
        self.locations = locations
    }

    enum CodingKeys: String, CodingKey {
        case id, title, description, start, end, weekday, recurrence, locations
    }
}
