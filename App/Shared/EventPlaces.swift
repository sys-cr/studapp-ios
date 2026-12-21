//
//  EventPlaces.swift
//  App / Shared
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Where a session takes place. Institutions with the app-connect plugin
//  deliver the room with coordinates and a link to their own room finder;
//  everywhere else the free-text room from Stud.IP stays plain text.
//

import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

/// Looks up the rooms of one session; empty when the institution does not
/// offer them or the request fails.
struct EventPlaceLookup {
    let places: @Sendable (Event) async -> [EventPlace]

    /// Asks the institution's place route, if its discovery announced it. A
    /// missing route (404) or any other failure leaves the free-text room.
    static func live(dependencies: AppDependencies) -> EventPlaceLookup {
        let sessions = dependencies.sessionStateRepository
        let factory = dependencies.jsonApiClientFactory
        return EventPlaceLookup { event in
            guard let session = try? await sessions.loadCurrentSession(),
                  let organization = session.decodeOrgSnapshot(),
                  EventPlaceCapability.isEnabled(for: organization),
                  let client = try? await factory.make(forOrgId: session.orgId),
                  let places = try? await client.eventPlaces(dateIds: [event.id])
            else { return [] }
            return places[event.id] ?? []
        }
    }

    /// No lookup: the free-text room only.
    static let none = EventPlaceLookup { _ in [] }
}

extension EnvironmentValues {
    @Entry var eventPlaces: EventPlaceLookup = .none
}

/// The rooms of a session: plain text until the lookup answers, then a
/// menu for every room the institution can point to.
struct EventPlaceView: View {
    let event: Event

    @Environment(\.eventPlaces) private var lookup
    @State private var places: [EventPlace] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if self.places.isEmpty {
                // No room management answered for this date, so the
                // free-text room is all there is: a tap hands it to the
                // map as a search query, which is the one thing the app
                // can do without geocoding or a location permission.
                if let location = self.event.location, location.isEmpty == false {
                    StudAppPlaceMenu(
                        name: location,
                        mapsURL: EventPlace.mapsSearchURL(forFreeText: location),
                        finderURL: nil,
                        mapsLabel: "feat.events.place.maps",
                        finderLabel: "feat.events.place.finder",
                        hint: "feat.events.place.search.a11y_hint"
                    )
                }
            } else {
                ForEach(self.places, id: \.self) { place in
                    StudAppPlaceMenu(
                        name: place.name,
                        mapsURL: place.mapsURL,
                        finderURL: place.link,
                        mapsLabel: "feat.events.place.maps",
                        finderLabel: "feat.events.place.finder",
                        hint: "feat.events.place.a11y_hint"
                    )
                }
            }
        }
        .task(id: self.event.id) {
            self.places = await self.lookup.places(self.event)
        }
    }
}
