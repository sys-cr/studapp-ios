//
//  JsonApiClient+ActivityStream.swift
//  StudIpCore / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The Stud.IP activity stream (`GET /users/{id}/activitystream`): one
//  indexed query over every course, institute and contact of the person
//  for "what happened between two points in time". The background refresh
//  uses it to decide whether there is anything worth a notification,
//  instead of walking each course's tools.
//
//  Route, filters and paging as Stud.IP 6.2 serves them:
//  `filter[start]` / `filter[end]` are Unix seconds and both inclusive,
//  `page[limit]` / `page[offset]` page through the result, `links.next`
//  points at the following page.
//

import Foundation
#if canImport(OSLog)
    import OSLog
#endif

public extension JsonApiClient {
    /// The activities of `[start, end]` that someone other than the person
    /// caused, newest first as the server orders them.
    ///
    /// Fail-soft: any failure – no user id, a server without the route
    /// (404), a refusal, a broken page, cancellation – answers `nil`, so a
    /// background run can tell "nothing new" (`[]`) apart from "could not
    /// look" and keep its baseline for the next attempt. Reads at most
    /// `activityStreamMaxPages` pages; a burst beyond that is reported
    /// incompletely rather than walked to the end in a background budget.
    func activities(from start: Date, to end: Date) async -> [Activity]? {
        let startSeconds = Int(start.timeIntervalSince1970.rounded(.down))
        let endSeconds = Int(end.timeIntervalSince1970.rounded(.down))
        guard endSeconds >= startSeconds else { return [] }
        do {
            let userId = try await self.currentUserId()
            var pagesRead = 0
            let firstURL = try Self.buildURL(
                base: self.baseURL,
                path: "users/\(userId)/activitystream",
                filters: ["start": String(startSeconds), "end": String(endSeconds)],
                includes: [],
                pageSize: Self.activityStreamPageSize
            )
            var pages = PaginationGuard(first: firstURL)
            var nextURL: URL? = firstURL
            var result: [Activity] = []
            while let url = nextURL, pagesRead < Self.activityStreamMaxPages {
                try Task.checkCancellation()
                let page = try await Self.decodeActivityStream(from: self.getRaw(url), excludingActor: userId)
                result.append(contentsOf: page.activities)
                pagesRead += 1
                nextURL = try? self.nextPage(page.next, admittedBy: &pages)
            }
            return result
        } catch {
            // The status only; the server's free text can
            // quote content, and the user id is in the route.
            let reason = (error as? JsonApiError).map { "status=\($0.status)" } ?? String(describing: type(of: error))
            Self.activityStreamLogger.info("Activity stream unavailable – \(reason, privacy: .public)")
            return nil
        }
    }
}

extension JsonApiClient {
    /// Page size of the stream request – the value Stud.IP's own activity
    /// widget asks for.
    static let activityStreamPageSize = 50

    /// Most pages one call reads: 200 activities say "a lot happened" as
    /// clearly as the full count would.
    static let activityStreamMaxPages = 4

    private static let activityStreamLogger = Logger(subsystem: "de.studapp2.open", category: "jsonapi.activities")

    /// One decoded page of the stream.
    struct ActivityStreamPage: Equatable {
        let activities: [Activity]
        /// `links.next`, unresolved.
        let next: String?
    }

    /// Decodes one stream page. Entries without an id or a readable
    /// `mkdate`, and those whose actor is `ownUserId`, are left out; the
    /// page fails as a whole only when it is not a JSON:API collection.
    static func decodeActivityStream(from data: Data, excludingActor ownUserId: String?) throws -> ActivityStreamPage {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = root["data"] as? [[String: Any]]
        else {
            throw JsonApiError(status: -1, code: "decode", title: "Activities not readable")
        }
        let activities = entries.compactMap { Self.decodeActivity($0, excludingActor: ownUserId) }
        let next = (root["links"] as? [String: Any])?["next"] as? String
        return ActivityStreamPage(activities: activities, next: next)
    }

    private static func decodeActivity(_ entry: [String: Any], excludingActor ownUserId: String?) -> Activity? {
        guard let id = entry["id"] as? String, id.isEmpty == false else { return nil }
        let attributes = entry["attributes"] as? [String: Any] ?? [:]
        guard let rawDate = attributes["mkdate"] as? String,
              let mkdate = Self.iso8601NoFractional.date(from: rawDate)
              ?? Self.iso8601WithFractional.date(from: rawDate)
        else { return nil }
        let relationships = entry["relationships"] as? [String: Any] ?? [:]
        let actorId = Self.relatedId(relationships["actor"], ofType: "users")
        // What the person did themselves is no news to them.
        if let ownUserId, actorId == ownUserId {
            return nil
        }
        return Activity(
            id: id,
            courseId: Self.relatedId(relationships["context"], ofType: "courses"),
            activityType: (attributes["activity-type"] as? String).flatMap { $0.isEmpty ? nil : $0 },
            mkdate: mkdate,
            actorId: actorId
        )
    }

    /// The id of a to-one relationship's `data`, when it is of `type`.
    private static func relatedId(_ relationship: Any?, ofType type: String) -> String? {
        guard let linkage = (relationship as? [String: Any])?["data"] as? [String: Any],
              linkage["type"] as? String == type,
              let id = linkage["id"] as? String, id.isEmpty == false
        else { return nil }
        return id
    }
}
