//
//  SiteMigration.swift
//  StudIpCore / Connect
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Sessions from before sites were connected through their discovery carry
//  a slug as site id (`campus`, `nord`, `dev`) and sign-in data
//  from a list that no longer exists. Such a session is not restored: its
//  tokens and data go, and the person connects the same host again – now
//  through the discovery, with confirmation.
//

import Foundation

/// Recognises and moves sessions with a pre-discovery site id.
public enum SiteMigration {
    /// Whether `orgId` is not a host (with an optional base path): a site
    /// id from before the discovery.
    public static func isLegacy(_ orgId: String) -> Bool {
        (try? InstanceAddress(id: orgId, allowLoopback: true)) == nil
    }

    /// The host and base path the session's stored organisation pointed
    /// at, to connect it again; `nil` when the snapshot is unreadable or the
    /// address breaks the rules of this build. The base path is the part of
    /// the JSON:API URL before `/jsonapi.php/v1`, the root when it has none.
    public static func address(
        of session: SessionState,
        allowLoopback: Bool = ConnectLink.allowsLoopback
    ) -> InstanceAddress? {
        guard let url = session.decodeOrgSnapshot()?.jsonApiBaseUrl,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: true),
              let host = components.host?.lowercased()
        else { return nil }
        let path = components.percentEncodedPath
        let basePath = path.range(of: self.jsonApiMarker).map { String(path[..<$0.lowerBound]) } ?? ""
        return try? InstanceAddress(host: host, port: url.port, basePath: basePath, allowLoopback: allowLoopback)
    }

    /// Where the JSON:API starts below the base path.
    static let jsonApiMarker = "/jsonapi.php/v1"
}
