//
//  AddressInput.swift
//  StudIpCore / Connect
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The address a person types or pastes on the connect screen. People
//  write hosts in many ways – with `https://`, a trailing slash, in capital
//  letters – so this is more forgiving than a link, but ends in the same
//  host and base path rules. An instance below a path is written with it
//  (`example.org/studip`); the path keeps its case. An address copied from
//  the browser (`https://example.org/studip/dispatch.php/start?x=1`) counts
//  up to the first `*.php`, where the pages of Stud.IP begin. The app adds
//  `https://` and the discovery path itself and never guesses a host or a
//  path.
//

import Foundation

/// Reads a typed or pasted instance address.
public enum AddressInput {
    /// Parses `text`: a pasted landing page URL or connect link goes through
    /// ``ConnectLink`` (and keeps its code); anything else is taken as a host,
    /// optionally with `https://`, a base path and a trailing `/`, or the
    /// address of a page below it.
    public static func parse(
        _ text: String,
        allowLoopback: Bool = ConnectLink.allowsLoopback
    ) -> Result<ConnectRequest, ConnectLinkRejection> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix(ConnectLink.scheme + ":") || trimmed.contains(ConnectLink.landingPath) {
            return ConnectLink.parse(trimmed, allowLoopback: allowLoopback)
        }
        var rest = Substring(trimmed)
        var plainHttp = false
        if trimmed.lowercased().hasPrefix("https://") {
            rest = rest.dropFirst("https://".count)
        } else if trimmed.lowercased().hasPrefix("http://") {
            rest = rest.dropFirst("http://".count)
            plainHttp = true
        }
        // Host names are case-insensitive, paths are not.
        let slash = rest.firstIndex(of: "/") ?? rest.endIndex
        let authority = rest[..<slash].lowercased()
        var basePath = self.withoutPage(String(rest[slash...]))
        if basePath.hasSuffix("/") { basePath.removeLast() }
        return Result {
            let address = try InstanceAddress(authority: authority, basePath: basePath, allowLoopback: allowLoopback)
            // Plain http is only ever the local test instance.
            guard plainHttp == false || address.isLoopback else { throw ConnectLinkRejection.scheme }
            return ConnectRequest(address: address, code: nil)
        }
        .mapError { $0 as? ConnectLinkRejection ?? .host }
    }

    /// `path` without the Stud.IP page it leads to: everything from the
    /// first `*.php` segment on, query and fragment included. A path without
    /// such a segment stays as it is.
    private static func withoutPage(_ path: String) -> String {
        let end = path.firstIndex { $0 == "?" || $0 == "#" } ?? path.endIndex
        return SiteURLs.pathBeforeScript(String(path[..<end])) ?? path
    }
}
