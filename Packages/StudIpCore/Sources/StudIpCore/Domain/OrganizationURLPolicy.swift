//
//  OrganizationURLPolicy.swift
//  StudIpCore / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Scheme rule for the security-sensitive URLs of an organization
//  (OAuth authorize / token / revocation, JSON:API base): `https` only;
//  `http` is accepted for `localhost` / `127.0.0.1` in debug builds, so the
//  local Stud.IP keeps working in development.
//

import Foundation

/// Decides whether an organization endpoint URL may be used.
public enum OrganizationURLPolicy {
    /// `https`, or – in debug builds only – `http` on a local host.
    public static func isAllowedURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(),
              let host = url.host, !host.isEmpty else { return false }
        switch scheme {
        case "https": return true
        case "http": return self.isLocalHost(host)
        default: return false
        }
    }

    /// `localhost` or `127.0.0.1` – the only hosts allowed over http.
    /// Debug builds only: in a release build no host qualifies. Other
    /// private addresses (LAN, `*.local`) stay https-only, so a debug build
    /// never talks plain http across a network.
    public static func isLocalHost(_ host: String) -> Bool {
        #if DEBUG
            return self.isLoopbackHost(host)
        #else
            return false
        #endif
    }

    /// Whether `host` is `localhost` or `127.0.0.1`, independent of the
    /// build configuration.
    public static func isLoopbackHost(_ host: String) -> Bool {
        let h = host.lowercased()
        return h == "localhost" || h == "127.0.0.1"
    }

    /// Whether the endpoints the sign-in trusts belong together: the
    /// authorize, token and JSON:API URLs pass ``isAllowedURL(_:)`` and share
    /// one origin (scheme, host, port), and the redirect URI parses.
    ///
    /// Every organisation uses the same redirect URI, so the app cannot tell
    /// from the callback which server issued a code. A record whose token
    /// endpoint lives elsewhere than its authorize page could send the code
    /// and the PKCE verifier of a real sign-in to a foreign host; with one
    /// origin per record, the code only ever goes back to the server that
    /// issued it.
    public static func hasConsistentEndpoints(_ organization: Organization) -> Bool {
        let endpoints = [organization.oauth2AuthorizeUrl, organization.oauth2TokenUrl, organization.jsonApiBaseUrl]
        guard endpoints.allSatisfy(self.isAllowedURL),
              URL(string: organization.oauth2RedirectUri)?.scheme != nil
        else { return false }
        return Set(endpoints.map(self.origin)).count == 1
    }

    /// Whether `issuer` – the `iss` of an authorization response (RFC 9207) –
    /// names a server other than the one behind `authorizeUrl`.
    ///
    /// Stud.IP does not send the parameter today, and a client that holds no
    /// issuer metadata may not refuse a response for leaving it out, so an
    /// absent `iss` is not foreign. When one is there it has to name the server
    /// the request went to: a site keeps authorize, token and JSON:API on one
    /// origin (``hasConsistentEndpoints(_:)``), so an `iss` from anywhere else
    /// means the answer did not come from the server the app asked.
    ///
    /// Anything that is not a usable absolute URL counts as foreign.
    public static func isForeignIssuer(_ issuer: String?, for authorizeUrl: URL) -> Bool {
        guard let named = issuer?.trimmingCharacters(in: .whitespacesAndNewlines), named.isNotEmpty
        else { return false }
        guard let url = URL(string: named),
              url.user == nil,
              let scheme = url.scheme, scheme.isNotEmpty,
              let host = url.host, host.isNotEmpty
        else { return true }
        return self.origin(url) != self.origin(authorizeUrl)
    }

    /// Whether `url` lies on the origin of `site`: same scheme, same host
    /// (ignoring case) and same effective port, where a scheme's default port
    /// equals no port. A URL with user info or without a host never does.
    public static func isSameOrigin(_ url: URL, as site: URL) -> Bool {
        guard url.user == nil,
              let host = url.host, host.isNotEmpty
        else { return false }
        return self.origin(url) == self.origin(site)
    }

    /// Whether `url` is a `webcal` address of the server behind `site`, the
    /// JSON:API base URL: same host (ignoring case), the https default port,
    /// given or left out, and a path inside the site's installation root
    /// (``SiteURLs/isWebcal(_:of:)``). Calendar apps fetch `webcal` over https
    /// on that port, so any other port or host would hand the address to a
    /// different server.
    public static func isWebcalURL(_ url: URL, of site: URL) -> Bool {
        guard let root = SiteURLs.root(ofJsonApiBase: site) else { return false }
        return SiteURLs.isWebcal(url, of: root)
    }

    /// Scheme, host and effective port of `url`, lowercased.
    private static func origin(_ url: URL) -> String {
        self.origin(scheme: url.scheme ?? "", host: url.host ?? "", port: url.port)
    }

    /// `scheme://host:port`, lowercased, with the default port of `http` and
    /// `https` filled in when `port` is `nil`.
    private static func origin(scheme: String, host: String, port: Int?) -> String {
        let scheme = scheme.lowercased()
        let port = port ?? (scheme == "https" ? 443 : scheme == "http" ? 80 : -1)
        return "\(scheme)://\(host.lowercased()):\(port)"
    }
}
