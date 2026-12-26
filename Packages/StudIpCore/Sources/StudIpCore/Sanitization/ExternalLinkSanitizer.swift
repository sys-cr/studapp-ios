//
//  ExternalLinkSanitizer.swift
//  StudIpCore / Sanitization
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Edge validation for maintainer-curated external URLs (campus links + mensa).
//
//  Although org records are maintainer-curated (small injection surface), the
//  org directory is a remote source – so every URL crosses a trust boundary
//  and is validated before it is opened:
//
//    - https-only (no http, no custom schemes, no javascript:/data:).
//    - Domain allowlist: the link host must share the registrable domain
//      (eTLD+1, multi-label suffixes like `ac.at` respected) of the
//      institution itself. Campus management often lives on
//      a sibling host (`qis.uni-x.de` vs `studip.uni-x.de`) – same
//      registrable domain, allowed; a foreign phishing host is rejected.
//    - No credentials in the URL (`user:pass@host`) – would leak / mislead.
//
//  Pure functions, no state. Linux-CI safe (Foundation only).
//

import Foundation

/// Validates and filters external URLs from the org record before they are
/// surfaced or opened. Rejects anything that is not https, off the
/// institution's registrable domain, or carries embedded credentials.
public enum ExternalLinkSanitizer {
    // MARK: - Base safety (scheme + credentials)

    /// Transport-level safety, independent of any institution: the URL must be
    /// https and must not embed credentials. Used for the mensa `link`
    /// fallback, whose target is a maintainer-curated, org-bound
    /// *Studierendenwerk* page that legitimately lives on a foreign domain
    /// (e.g. `studierendenwerk.example.org`) and therefore cannot be pinned to the
    /// institution's own registrable domain.
    public static func isSafe(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https" else { return false }
        guard url.user == nil, url.password == nil else { return false }
        guard let host = url.host, !host.isEmpty else { return false }
        return true
    }

    // MARK: - Org-domain allowlist

    /// Whether `url` may be opened for an institution rooted at `orgHost`.
    ///
    /// - Parameters:
    ///   - url: Candidate target URL from the org record.
    ///   - orgHost: The institution's own host (e.g. `studip.uni-x.de`),
    ///     typically `Organization.webHomeUrl?.host` or the JSON:API host.
    /// - Returns: `true` only if `url` is https, credential-free and shares
    ///   `orgHost`'s registrable domain.
    public static func isAllowed(_ url: URL, forOrgHost orgHost: String) -> Bool {
        guard self.isSafe(url), let host = url.host?.lowercased() else { return false }
        let orgDomain = self.registrableDomain(of: orgHost.lowercased())
        guard !orgDomain.isEmpty else { return false }
        return self.registrableDomain(of: host) == orgDomain
    }

    /// Returns `url` if it passes ``isAllowed(_:forOrgHost:)``, else `nil`.
    public static func sanitize(_ url: URL, forOrgHost orgHost: String) -> URL? {
        self.isAllowed(url, forOrgHost: orgHost) ? url : nil
    }

    /// Filters the org record's links: drops any whose URL fails validation
    /// against `orgHost`. Preserves order. Suppresses the `mensa` type when
    /// `suppressMensa` is set (a structured ``MensaProvider`` takes precedence).
    public static func allowedLinks(
        _ links: [ExternalLink],
        forOrgHost orgHost: String,
        suppressMensa: Bool
    ) -> [ExternalLink] {
        links.filter { link in
            if suppressMensa, link.type == .mensa { return false }
            return self.isAllowed(link.url, forOrgHost: orgHost)
        }
    }

    // MARK: - Registrable domain

    /// Second-level labels that country registries hand out as public
    /// suffixes: `ac.at`, `co.uk`, `edu.au`, `gv.at`, … Under a two-letter
    /// country TLD such a label is part of the suffix, not the owner.
    static let publicSecondLevelLabels: Set<String> = [
        "ac", "co", "com", "edu", "gov", "govt", "gv", "mil", "net", "or", "org", "sch", "ltd", "plc", "nhs"
    ]

    /// Registrable domain (eTLD+1) of `host`, without bundling the Public
    /// Suffix List.
    ///
    /// Normally the last two labels (`uni-x.de`). Under a two-letter country
    /// TLD whose second label is a known public second level
    /// (``publicSecondLevelLabels``) it is the last three: taking two labels
    /// of `studip.tuwien.ac.at` gave `ac.at` and allowed every Austrian
    /// university and anyone else under `ac.at`. The rule errs
    /// on the strict side – treating a label as a suffix only narrows what
    /// counts as the same institution.
    ///
    /// A host with too few labels for that, and any IP literal, returns
    /// unchanged and so only matches itself; without the IP check the "last
    /// two labels" of `10.0.0.1` and `192.168.0.1` were both `0.1`.
    static func registrableDomain(of host: String) -> String {
        let trimmed = host.hasSuffix(".") ? String(host.dropLast()) : host
        guard self.isIPLiteral(trimmed) == false else { return trimmed }
        let labels = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        let suffixLength = if labels.count >= 2,
                              labels[labels.count - 1].count == 2,
                              self.publicSecondLevelLabels.contains(String(labels[labels.count - 2])) {
            2
        } else {
            1
        }
        guard labels.count > suffixLength else { return trimmed }
        return labels.suffix(suffixLength + 1).joined(separator: ".")
    }

    /// `true` for dotted-decimal IPv4 and for IPv6 (which always has `:`).
    private static func isIPLiteral(_ host: String) -> Bool {
        if host.contains(":") { return true }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        return labels.count == 4 && labels.allSatisfy { label in
            label.isEmpty == false && label.allSatisfy(\.isASCII) && label.allSatisfy(\.isNumber)
        }
    }
}
