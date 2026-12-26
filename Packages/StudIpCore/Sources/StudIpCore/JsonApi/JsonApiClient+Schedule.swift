//
//  JsonApiClient+Schedule.swift
//  StudIpCore / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  `GET /users/{id}/schedule?filter[timestamp]=…` does not fit the
//  standard JSON:API `paginate` / `fetch` schema: the document carries a
//  **heterogeneous** `data[]` (mix of `schedule-entries` and
//  `seminar-cycle-dates`). The generic `fetch<R>(...)` decoder assumes a
//  single resource type – here we need type dispatch at decode time.
//

import Foundation

// MARK: - Schedule response (heterogeneous data[])

/// Schedule response split by resource type. The caller then maps each
/// entry with the matching domain mapper (see
/// ``ScheduleSlot/from(personalResource:orgId:)`` /
/// ``ScheduleSlot/from(courseCycleResource:orgId:courseId:)``).
public struct UserScheduleResponse: Sendable, Equatable {
    /// Personal schedule entries (user-owned blocks).
    public let personalEntries: [ScheduleEntryResource]

    /// Course-bound cycle dates. `cycle.cycleId` is the Stud.IP ID,
    /// `courseId` comes from the `relationships.owner` relationship
    /// (tuple, because the decoder `SeminarCycleDateResource` itself
    /// does not carry a `courseId` – that's relationship info).
    public let courseCycles: [(cycle: SeminarCycleDateResource, courseId: String?)]

    /// Ids of entries and cycles the answer holds in a form the app cannot
    /// read. They exist on the server, so nobody may take them for deleted.
    public let unreadableIds: Set<String>

    /// Creates a response from already split entries.
    public init(
        personalEntries: [ScheduleEntryResource],
        courseCycles: [(cycle: SeminarCycleDateResource, courseId: String?)],
        unreadableIds: Set<String> = []
    ) {
        self.personalEntries = personalEntries
        self.courseCycles = courseCycles
        self.unreadableIds = unreadableIds
    }

    /// Compares entries and cycles element-wise, since tuples are not `Equatable`.
    public static func == (lhs: UserScheduleResponse, rhs: UserScheduleResponse) -> Bool {
        guard lhs.personalEntries == rhs.personalEntries,
              lhs.unreadableIds == rhs.unreadableIds,
              lhs.courseCycles.count == rhs.courseCycles.count else { return false }
        for (lhsItem, rhsItem) in zip(lhs.courseCycles, rhs.courseCycles) {
            if lhsItem.cycle != rhsItem.cycle || lhsItem.courseId != rhsItem.courseId {
                return false
            }
        }
        return true
    }
}

public extension JsonApiClient {
    /// Fetches a user's schedule for one semester.
    ///
    /// Stud.IP endpoint: `GET /users/{userId}/schedule?filter[timestamp]=<unix>`.
    /// The server returns a heterogeneous `data[]` with
    /// `schedule-entries` (personal) AND `seminar-cycle-dates`
    /// (course-bound). We parse it manually and dispatch per item by
    /// `type`.
    ///
    /// - Parameters:
    ///   - userId: Stud.IP user ID (see ``currentUserId()``).
    ///   - semesterTimestamp: Unix seconds timestamp **inside** the
    ///     desired semester. Stud.IP's `UserScheduleShow` matches the
    ///     timestamp via `Semester::findByTimestamp(...)` to the
    ///     semester where `beginn ≤ timestamp ≤ ende`. `nil` =
    ///     current semester (server default).
    func fetchUserSchedule(
        userId: String,
        semesterTimestamp: Int? = nil
    ) async throws -> UserScheduleResponse {
        try await self.fetchUserSchedule(
            userId: userId,
            semesterTimestamp: semesterTimestamp,
            attemptedRefresh: false
        )
    }

    /// Transport half of ``fetchUserSchedule(userId:semesterTimestamp:)``.
    /// `attemptedRefresh` bounds the 401 retry to a single round, mirroring
    /// `performRequest`: without it a server that keeps answering 401 after a
    /// successful token refresh drives unbounded recursion – one token
    /// request per round.
    internal func fetchUserSchedule(
        userId: String,
        semesterTimestamp: Int?,
        attemptedRefresh: Bool
    ) async throws -> UserScheduleResponse {
        var filters: [String: String] = [:]
        if let semesterTimestamp {
            filters["timestamp"] = String(semesterTimestamp)
        }
        let url = try Self.buildURL(
            base: baseURL,
            path: "users/\(userId)/schedule",
            filters: filters,
            includes: [],
            pageSize: nil
        )

        let (status, data) = try await send(
            method: "GET",
            url: url,
            body: nil,
            extraHeaders: [:]
        )

        // 401 refresh hook (analogous to `performRequest`): at most one retry.
        if status == 401, attemptedRefresh == false, let onUnauthorized {
            try await onUnauthorized()
            return try await self.fetchUserSchedule(
                userId: userId,
                semesterTimestamp: semesterTimestamp,
                attemptedRefresh: true
            )
        }

        guard (200 ..< 300).contains(status) else {
            throw Self.parseError(status: status, data: data)
        }

        return try Self.parseScheduleResponse(data: data)
    }

    // MARK: - Parsers

    nonisolated static func parseScheduleResponse(data: Data) throws -> UserScheduleResponse {
        guard
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let dataArray = json["data"] as? [[String: Any]]
        else {
            throw JsonApiError(
                status: -1,
                code: "decode",
                title: "Schedule answer has no `data[]` array"
            )
        }

        /// Items of an unknown type are skipped: Stud.IP may add more in the
        /// future, and that must not break the timetable.
        func items(ofType type: String) -> [[String: Any]] {
            dataArray.filter { $0["type"] as? String == type }
        }
        let decoder = self.makeScheduleDecoder()
        let entryItems = items(ofType: ScheduleEntryResource.type)
        let cycleItems = items(ofType: SeminarCycleDateResource.type)
        let entries = entryItems.compactMap {
            self.decodeFlat(ScheduleEntryResource.self, item: $0, decoder: decoder)
        }
        let cycles = cycleItems.compactMap { item in
            self.decodeFlat(SeminarCycleDateResource.self, item: item, decoder: decoder)
                .map { (cycle: $0, courseId: self.ownerCourseId(from: item)) }
        }
        let listed = (entryItems + cycleItems).compactMap { $0["id"] as? String }
        return UserScheduleResponse(
            personalEntries: entries,
            courseCycles: cycles,
            unreadableIds: Set(listed).subtracting(entries.map(\.id)).subtracting(cycles.map(\.cycle.id))
        )
    }

    /// Reads ISO-8601 dates with a time zone.
    private nonisolated static func makeScheduleDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        // `ISO8601DateFormatter` is not `Sendable`. We create a fresh
        // formatter per decode directly in the closure – avoids
        // Sendable-capture warnings in strict-concurrency mode.
        decoder.dateDecodingStrategy = .custom { dec in
            let container = try dec.singleValueContainer()
            let raw = try container.decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime]
            guard let date = formatter.date(from: raw) else {
                throw DecodingError.dataCorruptedError(
                    in: container,
                    debugDescription: "Invalid ISO-8601 date '\(raw)'"
                )
            }
            return date
        }
        return decoder
    }

    /// Decodes a single JSON:API item into a resource type.
    /// Expects `id` + an `attributes` object; builds a flat-merged dict
    /// `{ id: ..., ...attributes }` and decodes with the given JSONDecoder.
    private nonisolated static func decodeFlat<R: JsonApiResource>(
        _ type: R.Type,
        item: [String: Any],
        decoder: JSONDecoder
    ) -> R? {
        guard let id = item["id"] as? String else { return nil }
        var flat: [String: Any] = ["id": id]
        if let attrs = item["attributes"] as? [String: Any] {
            for (key, value) in attrs {
                flat[key] = value
            }
        }
        guard let bytes = try? JSONSerialization.data(withJSONObject: flat) else {
            return nil
        }
        return try? decoder.decode(R.self, from: bytes)
    }

    /// Reads `relationships.owner.data.id` from a JSON:API item.
    /// For `seminar-cycle-dates`, `owner` points to the course; for
    /// `schedule-entries` it points to the user (irrelevant for our
    /// domain mapping).
    private nonisolated static func ownerCourseId(from item: [String: Any]) -> String? {
        guard
            let relationships = item["relationships"] as? [String: Any],
            let owner = relationships["owner"] as? [String: Any],
            let data = owner["data"] as? [String: Any],
            let type = data["type"] as? String,
            type == "courses",
            let id = data["id"] as? String,
            id.isNotEmpty
        else { return nil }
        return id
    }
}
