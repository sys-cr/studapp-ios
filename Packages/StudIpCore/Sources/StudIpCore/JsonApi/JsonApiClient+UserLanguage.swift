//
//  JsonApiClient+UserLanguage.swift
//  StudIpCore / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The language the person uses Stud.IP in, from the app-connect plugin
//  (`app-connect/user-language`). Stud.IP's JSON:API does not carry it.
//  Plain JSON: `{ "data": { "language": "en_GB", "source": "profile" } }`.
//

import Foundation

/// Whether an institution tells the app the person's Stud.IP language.
public enum UserLanguageCapability {
    /// Feature id in the app-connect discovery.
    public static let featureKey = "userLanguage"

    /// The route, relative to the JSON:API base. The discovery must announce
    /// exactly this route in version 1.
    public static let route = "app-connect/user-language"

    /// `true` when the discovery announced the language route for the institution.
    public static func isEnabled(for organization: Organization) -> Bool {
        organization.hasFeature(self.featureKey)
    }
}

public extension JsonApiClient {
    /// The Stud.IP locale the person uses (`de_DE`, `en_GB`, …): the profile
    /// language, or the site's default when the profile has none.
    func userLanguage() async throws -> String {
        let url = try Self.buildURL(
            base: self.baseURL,
            path: UserLanguageCapability.route,
            filters: [:],
            includes: [],
            pageSize: nil
        )
        return try await Self.decodeUserLanguage(from: self.getRaw(url))
    }
}

extension JsonApiClient {
    static func decodeUserLanguage(from data: Data) throws -> String {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let body = root["data"] as? [String: Any],
              let language = body["language"] as? String,
              language.isEmpty == false
        else {
            throw JsonApiError(status: -1, code: "decode", title: "Language not readable")
        }
        return language
    }
}
