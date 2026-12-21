//
//  EventPlace.swift
//  StudIpCore / Places
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Where a course date takes place: the room, its coordinates and a link
//  to the site's own room finder. Stud.IP's core API only carries the
//  free-text room; this comes from the app-connect plugin's place route.
//

import Foundation

/// One room of a course date.
public struct EventPlace: Sendable, Equatable, Hashable {
    /// Room name as Stud.IP shows it.
    public let name: String
    /// Latitude in decimal degrees, when the room management knows it.
    public let latitude: Double?
    /// Longitude in decimal degrees, when the room management knows it.
    public let longitude: Double?
    /// The site's room finder for this room (`https` only).
    public let link: URL?

    /// Creates a place. Coordinates outside the valid range are dropped,
    /// and so is every link that is not `https`.
    public init(name: String, latitude: Double?, longitude: Double?, link: URL?) {
        self.name = name
        if let latitude, let longitude, (-90 ... 90).contains(latitude), (-180 ... 180).contains(longitude) {
            self.latitude = latitude
            self.longitude = longitude
        } else {
            self.latitude = nil
            self.longitude = nil
        }
        self.link = link?.scheme?.lowercased() == "https" ? link : nil
    }

    /// Apple Maps with the free-text room of a Stud.IP date as the search
    /// query, for the dates no room management answers for.
    ///
    /// Stud.IP's `location` holds whatever the lecturer wrote: a postal
    /// address, a building and room number, or "Online". The app does not
    /// geocode any of it – it hands the text to the map and lets it try,
    /// which is why no location permission and no map data are needed. The
    /// text is all that leaves the device, and only when the person taps.
    ///
    /// `nil` for a text with nothing in it to search for.
    public static func mapsSearchURL(forFreeText text: String) -> URL? {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard query.isEmpty == false else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "maps.apple.com"
        components.path = "/"
        components.queryItems = [URLQueryItem(name: "q", value: query)]
        return components.url
    }

    /// Apple Maps at the room's coordinates, labelled with its name. Only
    /// these two values leave the device, and only when the person taps.
    public var mapsURL: URL? {
        guard let latitude, let longitude else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.host = "maps.apple.com"
        components.path = "/"
        components.queryItems = [
            URLQueryItem(name: "ll", value: "\(latitude),\(longitude)"),
            URLQueryItem(name: "q", value: self.name)
        ]
        return components.url
    }
}

/// Whether an institution offers places of course dates.
public enum EventPlaceCapability {
    /// Feature id in the app-connect discovery.
    public static let featureKey = "eventPlaces"

    /// The place route, relative to the JSON:API base. The discovery must
    /// announce exactly this route in version 1.
    public static let route = "app-connect/course-dates/places"

    /// `true` when the discovery announced the place route for the institution.
    public static func isEnabled(for organization: Organization) -> Bool {
        organization.hasFeature(self.featureKey)
    }
}
