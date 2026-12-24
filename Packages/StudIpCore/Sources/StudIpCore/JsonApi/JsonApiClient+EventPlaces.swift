//
//  JsonApiClient+EventPlaces.swift
//  StudIpCore / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Places of course dates from the app-connect plugin
//  (`app-connect/course-dates/places`). Plain JSON, not JSON:API:
//  `{ "data": [ { "dateId": …, "places": [ { "name", "coordinates", "link" } ] } ] }`.
//

import Foundation

public extension JsonApiClient {
    /// Places of the given course dates, by date id. Asks in batches of
    /// fifty; dates the person may not see are simply missing.
    func eventPlaces(dateIds: [String]) async throws -> [String: [EventPlace]] {
        var result: [String: [EventPlace]] = [:]
        for batch in Self.eventPlaceBatches(dateIds) {
            let url = try Self.buildURL(
                base: self.baseURL,
                path: EventPlaceCapability.route,
                filters: ["ids": batch.joined(separator: ",")],
                includes: [],
                pageSize: nil
            )
            let data = try await self.getRaw(url)
            try result.merge(Self.decodeEventPlaces(from: data)) { _, new in new }
        }
        return result
    }
}

extension JsonApiClient {
    /// Most date ids per request, as the route accepts them.
    static let eventPlaceBatchSize = 50

    static func eventPlaceBatches(_ ids: [String]) -> [[String]] {
        stride(from: 0, to: ids.count, by: self.eventPlaceBatchSize).map {
            Array(ids[$0 ..< min($0 + self.eventPlaceBatchSize, ids.count)])
        }
    }

    /// GET with the usual one retry after a token refresh.
    func getRaw(_ url: URL) async throws -> Data {
        let (status, data) = try await self.sendRefreshingOnce(method: "GET", url: url, body: nil, extraHeaders: [:])
        guard (200 ..< 300).contains(status) else {
            throw Self.parseError(status: status, data: data)
        }
        return data
    }

    /// `send` with the usual one retry after a token refresh: a `401` calls
    /// the refresh hook once and repeats the request; the second answer is
    /// returned whatever its status. Mapping the status is the caller's.
    func sendRefreshingOnce(
        method: String,
        url: URL,
        body: Data?,
        extraHeaders: [String: String]
    ) async throws -> (status: Int, body: Data) {
        let first = try await self.send(method: method, url: url, body: body, extraHeaders: extraHeaders)
        guard first.status == 401, let hook = self.onUnauthorized else { return first }
        try await hook()
        return try await self.send(method: method, url: url, body: body, extraHeaders: extraHeaders)
    }

    /// Decodes the place payload. Entries without a date id or a name are
    /// skipped; coordinates and links are checked by ``EventPlace``.
    static func decodeEventPlaces(from data: Data) throws -> [String: [EventPlace]] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let entries = root["data"] as? [[String: Any]]
        else {
            throw JsonApiError(status: -1, code: "decode", title: "Places not readable")
        }
        var result: [String: [EventPlace]] = [:]
        for entry in entries {
            guard let dateId = entry["dateId"] as? String else { continue }
            let places = (entry["places"] as? [[String: Any]] ?? []).compactMap(Self.decodePlace)
            result[dateId] = places
        }
        return result
    }

    private static func decodePlace(_ raw: [String: Any]) -> EventPlace? {
        guard let name = (raw["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              name.isEmpty == false else { return nil }
        let coordinates = raw["coordinates"] as? [String: Any]
        return EventPlace(
            name: name,
            latitude: (coordinates?["lat"] as? NSNumber)?.doubleValue,
            longitude: (coordinates?["lon"] as? NSNumber)?.doubleValue,
            link: (raw["link"] as? String).flatMap(URL.init(string:))
        )
    }
}
