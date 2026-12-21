//
//  JsonApiClient+WebLogin.swift
//  StudIpCore / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  One-time URL that signs the browser in on the Stud.IP web, from the
//  app-connect plugin (`app-connect/web-login`). Stud.IP's core has no such
//  route; a web deeplink would otherwise open signed out. Plain JSON, not
//  JSON:API: `{ "data": { "url": "https://…#<ticket>", "expiresIn": 60 } }`.
//

import Foundation

/// Whether an institution exchanges the app's OAuth token for a short-lived
/// web-login URL.
public enum WebLoginCapability {
    /// Feature id in the app-connect discovery.
    public static let featureKey = "webLogin"

    /// The route, relative to the JSON:API base. The discovery must announce
    /// exactly this route in version 1.
    public static let route = "app-connect/web-login"

    /// `true` when the discovery announced the web-login route for the institution.
    public static func isEnabled(for organization: Organization) -> Bool {
        organization.hasFeature(self.featureKey)
    }

    /// Entry points the plugin accepts as `return_to`.
    static let returnPrefixes = ["dispatch.php/", "plugins.php/", "index.php", "seminar_main.php"]

    /// `target` as the plugin's `return_to`: path and query relative to
    /// `webRoot`, without a leading slash; `""` for the web root itself (the
    /// start page). `nil` when `target` lies outside the site's web root or is
    /// no page the plugin returns to; the caller then opens `target` without a
    /// ticket.
    public static func returnPath(for target: URL, webRoot: URL) -> String? {
        guard SiteURLs.isPage(target, of: webRoot),
              let targetParts = URLComponents(url: target, resolvingAgainstBaseURL: true),
              let rootParts = URLComponents(url: webRoot, resolvingAgainstBaseURL: true),
              targetParts.scheme?.lowercased() == "https",
              rootParts.scheme?.lowercased() == "https",
              let targetHost = targetParts.host?.lowercased(),
              targetHost == rootParts.host?.lowercased(),
              targetParts.port == rootParts.port
        else { return nil }
        let rootPath = rootParts.percentEncodedPath.hasSuffix("/")
            ? rootParts.percentEncodedPath
            : rootParts.percentEncodedPath + "/"
        let targetPath = targetParts.percentEncodedPath
        guard targetPath.hasPrefix(rootPath) else { return nil }
        let relative = String(targetPath.dropFirst(rootPath.count))
        let query = targetParts.percentEncodedQuery ?? ""
        if relative.isEmpty, query.isEmpty { return "" }
        guard self.returnPrefixes.contains(where: { relative.hasPrefix($0) }),
              relative.contains("..") == false
        else { return nil }
        return query.isEmpty ? relative : relative + "?" + query
    }
}

public extension JsonApiClient {
    /// A one-time URL that signs the browser in and redirects to `returnTo`.
    ///
    /// - Parameter returnTo: Path relative to the Stud.IP base URL, without a
    ///   leading slash (e.g. `dispatch.php/course/details/index?cid=…`), or
    ///   `nil` / `""` for the start page. The plugin refuses a leading slash
    ///   with `400`.
    /// - Returns: An `https` URL that opens signed in and redirects, or `nil`
    ///   when the site did not answer the contract (404, refusal, a `401`
    ///   that outlasts one token refresh, bad body, non-https url). The
    ///   caller falls back to the plain deeplink.
    func webLoginUrl(returnTo: String?) async -> URL? {
        let url: URL
        do {
            url = try Self.buildURL(
                base: self.baseURL,
                path: WebLoginCapability.route,
                filters: [:],
                includes: [],
                pageSize: nil
            )
        } catch {
            return nil
        }
        let payload: Data
        do {
            payload = try JSONSerialization.data(
                withJSONObject: returnTo.flatMap { $0.isEmpty ? nil : ["return_to": $0] } ?? [:],
                options: []
            )
        } catch {
            return nil
        }
        // A `401` refreshes the token once and asks again, as every other
        // request does; an expired access token must not cost the ticket.
        // Without a ticket the plain page opens, so a failure is no problem
        // the person has to hear about.
        let answer = try? await ServerProblemHold.silently {
            try await self.sendRefreshingOnce(
                method: "POST",
                url: url,
                body: payload,
                extraHeaders: ["Content-Type": "application/json"]
            )
        }
        guard let answer, (200 ..< 300).contains(answer.status) else { return nil }
        return Self.decodeWebLoginUrl(from: answer.body, site: self.baseURL)
    }
}

extension JsonApiClient {
    /// The `data.url` of the plugin's answer, only when it is `https`, on
    /// the origin of `site` – the JSON:API base of the site the app is signed
    /// in to – and inside the site's installation root. The answer decides
    /// where the browser goes, so a site that names somebody else's address,
    /// another port of its own host, or a page outside its own installation
    /// gets none.
    static func decodeWebLoginUrl(from data: Data, site: URL) -> URL? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let body = root["data"] as? [String: Any],
              let urlString = body["url"] as? String,
              let url = URL(string: urlString),
              url.scheme?.lowercased() == "https",
              let siteRoot = SiteURLs.root(ofJsonApiBase: site),
              SiteURLs.isPage(url, of: siteRoot)
        else { return nil }
        return url
    }
}
