//
//  JsonApiClient+UserEvents.swift
//  StudIpCore / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The person's calendar as the Stud.IP web calendar shows it, from the
//  app-connect plugin (`app-connect/user-events`): personal entries, dates
//  of the courses the person shows in the calendar and their cancelled
//  dates, in the resource shapes of the core route `users/{id}/events`
//  (`calendar-events`, `course-events`). Course dates also carry the
//  person's colour group of the course (`color`, 0–8).
//
//  One answer covers two weeks from `filter[timestamp]` and is paged by
//  `page[offset]` / `page[limit]` with the total in `meta.page.total`; the
//  plugin sends no `links.next`.
//

import Foundation

/// Whether an institution serves the person's whole calendar in one route.
public enum UserEventsCapability {
    /// Feature id in the app-connect discovery.
    public static let featureKey = "userEvents"

    /// The route, relative to the JSON:API base. The discovery must announce
    /// exactly this route in version 1.
    public static let route = "app-connect/user-events"

    /// Length of the window one answer covers, as the plugin defines it.
    public static let windowLength: TimeInterval = 14 * 86_400

    /// Largest `page[limit]` the plugin serves.
    static let pageLimit = 100

    /// `true` when the discovery announced the calendar route for the institution.
    public static func isEnabled(for organization: Organization) -> Bool {
        organization.hasFeature(self.featureKey)
    }

    /// `true` when `orgId` is the signed-in institution and its stored
    /// discovery announced the calendar route.
    public static func isEnabled(orgId: String, sessions: any SessionStateRepository) async -> Bool {
        guard let session = try? await sessions.loadCurrentSession(), session.orgId == orgId,
              let organization = session.decodeOrgSnapshot() else { return false }
        return self.isEnabled(for: organization)
    }
}

public extension JsonApiClient {
    /// Every entry of the two-week window that starts at `start`, all pages.
    /// Entries overlapping the window's edges may also come with the
    /// neighbouring window; callers key them by id.
    func userEvents(windowStart start: Date) async throws -> [EventResource] {
        var collected: [EventResource] = []
        var offset = 0
        for _ in 0 ..< PaginationGuard.maxPages {
            if Task.isCancelled { throw CancellationError() }
            let url = try Self.userEventsURL(base: self.baseURL, start: start, offset: offset)
            let document = try await Self.decodeDocument(EventResource.self, from: self.getRaw(url))
            let items = document.data.items
            collected.append(contentsOf: items)
            offset += items.count
            guard items.isEmpty == false else { return collected }
            if let total = document.pageTotal {
                guard offset < total else { return collected }
            } else if items.count < UserEventsCapability.pageLimit {
                return collected
            }
        }
        throw JsonApiError.incompletePaging
    }
}

extension JsonApiClient {
    /// `app-connect/user-events?filter[timestamp]=<unix>&page[offset]=…&page[limit]=100`.
    static func userEventsURL(base: URL, start: Date, offset: Int) throws -> URL {
        let url = try Self.buildURL(
            base: base,
            path: UserEventsCapability.route,
            filters: ["timestamp": String(Int(start.timeIntervalSince1970.rounded(.down)))],
            includes: [],
            pageSize: UserEventsCapability.pageLimit
        )
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        var items = components.queryItems ?? []
        items.append(URLQueryItem(name: "page[offset]", value: String(offset)))
        components.queryItems = items
        return components.url ?? url
    }
}
