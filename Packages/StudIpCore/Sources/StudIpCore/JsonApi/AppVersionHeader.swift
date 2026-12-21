//
//  AppVersionHeader.swift
//  StudIpCore / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The header that names the app's own version to the person's Stud.IP:
//  on JSON:API, discovery, token and download requests. Set per request and
//  never on a session, so no other server (canteen, images) receives it, and
//  dropped by a redirect to another origin.
//

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// The version header of requests to the person's Stud.IP.
public enum AppVersionHeader {
    /// Header field name. The value is the marketing version, nothing about
    /// the build, the device or the person.
    public static let name = "X-App-Version"
}

public extension URLRequest {
    /// Announces `version`; `nil` or empty leaves the header off.
    mutating func announceAppVersion(_ version: String?) {
        guard let version, version.isEmpty == false else { return }
        self.setValue(version, forHTTPHeaderField: AppVersionHeader.name)
    }
}
