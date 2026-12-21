//
//  JsonApiClient+IcalKey.swift
//  StudIpCore / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The key to the person's own calendar feed, from the app-connect plugin
//  (`app-connect/me/ical-key`). Stud.IP serves the feed at
//  `dispatch.php/ical/index/<key>` without a session – the key is the whole
//  authorisation – and its JSON:API has no route that hands the key out, so
//  without the plugin the person has to find the publish page in the browser
//  and copy the string over.
//
//  Plain JSON:
//  `{ "data": { "key": "k3v9…", "subscribeUrl": "webcal://…", "active": true } }`
//

import Foundation

/// Whether an institution lets the app fetch the person's calendar key.
public enum IcalKeyCapability {
    /// Feature id in the app-connect discovery.
    public static let featureKey = "icalKey"

    /// The route, relative to the JSON:API base. The discovery must announce
    /// exactly this route in version 1.
    public static let route = "app-connect/me/ical-key"

    /// `true` when the discovery announced the calendar-key route for the institution.
    public static func isEnabled(for organization: Organization) -> Bool {
        organization.hasFeature(self.featureKey)
    }
}

/// The person's calendar key and, where the site can be subscribed to, the
/// address for the system calendar.
public struct IcalSubscription: Equatable, Sendable {
    /// The key, letters and digits.
    public let key: String

    /// `webcal://…` for the system calendar. `nil` when the site is not
    /// served the way a calendar app needs it – https on the default port –
    /// in which case the key alone is all the app can offer.
    public let subscribeUrl: URL?

    /// Creates the pair.
    public init(key: String, subscribeUrl: URL?) {
        self.key = key
        self.subscribeUrl = subscribeUrl
    }
}

/// What asking the site for the person's calendar key came to.
public enum IcalKeyAnswer: Equatable, Sendable {
    /// The key, and the address where the site could build one.
    case key(IcalSubscription)
    /// The site already made as many new keys for the person as it allows
    /// for now (`429`); asking again within the hour does not help.
    case tooManyNewKeys
    /// The route is gone (`404`): the site switched the feature or the app
    /// connection off, or removed the plugin, after the discovery was
    /// cached. The manual way through the publish page still works.
    case switchedOff
    /// No answer, a refusal, or a body outside the contract.
    case unavailable
}

public extension JsonApiClient {
    /// The person's calendar key as an ``IcalKeyAnswer``: a `429` – the
    /// plugin's limit on new keys – becomes ``IcalKeyAnswer/tooManyNewKeys``,
    /// a route that is gone ``IcalKeyAnswer/switchedOff``, every other
    /// failure ``IcalKeyAnswer/unavailable``.
    func icalKeyAnswer() async -> IcalKeyAnswer {
        do {
            return try await .key(self.icalSubscription())
        } catch let error as JsonApiError where error.status == 429 {
            return .tooManyNewKeys
        } catch let error as JsonApiError where error.isAppConnectRouteSwitchedOff {
            return .switchedOff
        } catch {
            return .unavailable
        }
    }

    /// The person's calendar key, created by the plugin on the first ask.
    func icalSubscription() async throws -> IcalSubscription {
        let url = try Self.buildURL(
            base: self.baseURL,
            path: IcalKeyCapability.route,
            filters: [:],
            includes: [],
            pageSize: nil
        )
        return try await Self.decodeIcalSubscription(from: self.getRaw(url), site: self.baseURL)
    }

    /// Drops the key, which stops every subscription built on it. The next
    /// ``icalSubscription()`` makes a new one.
    func resetIcalKey() async throws {
        try await self.delete(at: IcalKeyCapability.route)
    }
}

extension JsonApiClient {
    /// `site` is the site the app is signed in to; a `subscribeUrl` on any
    /// other host or port is dropped, because it would send the calendar app –
    /// and the key with it – somewhere else.
    static func decodeIcalSubscription(from data: Data, site: URL) throws -> IcalSubscription {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let body = root["data"] as? [String: Any],
              let key = body["key"] as? String,
              key.isEmpty == false
        else {
            throw JsonApiError(status: -1, code: "decode", title: "Kalender-Schlüssel nicht lesbar")
        }
        // Only a webcal address is taken; anything else in that field would
        // send the calendar app somewhere the app never meant it to go.
        var subscribeUrl: URL?
        if let raw = body["subscribeUrl"] as? String,
           let candidate = URL(string: raw),
           OrganizationURLPolicy.isWebcalURL(candidate, of: site) {
            subscribeUrl = candidate
        }
        return IcalSubscription(key: key, subscribeUrl: subscribeUrl)
    }
}
