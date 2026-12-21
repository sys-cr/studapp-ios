//
//  InstanceAddress.swift
//  StudIpCore / Connect
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The address of a Stud.IP instance: a DNS host name and, for an
//  instance installed below a path of its host, that base path
//  (`example.org/studip`). Together they are the identity of a site in the
//  app and locate the discovery at `<base path>/jsonapi.php/v1/…`; the
//  discovery names the site's base URL and endpoints, which stay below the
//  base path.
//

import Foundation

/// Host (and, for a local test instance in debug builds, port) and base
/// path of a Stud.IP instance.
public struct InstanceAddress: Hashable, Sendable {
    /// Lower-case DNS name, or `localhost` / `127.0.0.1` in debug builds.
    public let host: String
    /// Only for `localhost` / `127.0.0.1` in debug builds.
    public let port: Int?
    /// The path Stud.IP is installed below (`/studip`), `""` for the root
    /// of the host. Starts with `/`, never ends with one.
    public let basePath: String

    /// Longest base path in characters.
    public static let maxBasePathLength = 200

    /// The path of the app-connect discovery below the instance root.
    public static let discoveryPath = "/jsonapi.php/v1/app-connect/discovery"

    /// Checks `host`, `port` and `basePath` against the address rules.
    ///
    /// - Parameters:
    ///   - host: the host of the instance, without scheme or path.
    ///   - port: the port, or `nil` for the default of the scheme.
    ///   - basePath: the path the instance is installed below, `""` for
    ///     the root of the host.
    ///   - allowLoopback: whether `localhost` and `127.0.0.1`
    ///     (with an optional port) are acceptable – debug builds only.
    public init(host: String, port: Int?, basePath: String = "", allowLoopback: Bool) throws {
        if let reason = Self.rejection(host: host, port: port, allowLoopback: allowLoopback) {
            throw reason
        }
        guard basePath.isEmpty || Self.isBasePath(basePath) else { throw ConnectLinkRejection.basePath }
        self.host = host
        self.port = port
        self.basePath = basePath
    }

    /// Parses `host` or `host:port` (the `host` parameter of a connect link).
    public init(authority: String, basePath: String = "", allowLoopback: Bool) throws {
        let (host, port) = Self.split(authority)
        try self.init(host: host, port: port, basePath: basePath, allowLoopback: allowLoopback)
    }

    /// Parses a site id as ``id`` writes it: `host[:port][<base path>]`.
    public init(id: String, allowLoopback: Bool) throws {
        guard let slash = id.firstIndex(of: "/") else {
            try self.init(authority: id, allowLoopback: allowLoopback)
            return
        }
        // An id never carries the empty base path as a lone `/`; the
        // base path rules reject it.
        try self.init(
            authority: String(id[..<slash]),
            basePath: String(id[slash...]),
            allowLoopback: allowLoopback
        )
    }

    /// Whether this is the local test instance.
    public var isLoopback: Bool {
        OrganizationURLPolicy.isLoopbackHost(self.host)
    }

    /// `host` or `host:port`.
    public var authority: String {
        self.port.map { "\(self.host):\($0)" } ?? self.host
    }

    /// Authority and base path (`example.org/studip`): the site id of the
    /// organisation, and how the app names the instance to people. For
    /// the root of a host it is the authority alone, as it always was, so
    /// stored sessions keep their identity.
    public var id: String {
        self.authority + self.basePath
    }

    /// Plain http only for the local test instance, https otherwise.
    public var scheme: String {
        self.isLoopback ? "http" : "https"
    }

    /// Root of the instance, e.g. `https://studip.example.org` or
    /// `https://example.org/studip`; never ends in a slash.
    public var baseURL: URL {
        self.url(path: "")
    }

    /// `GET` target of the discovery, below the base path.
    public var discoveryURL: URL {
        self.url(path: Self.discoveryPath)
    }

    /// `<scheme>://<authority><base path><path>`.
    private func url(path: String) -> URL {
        // Built from validated parts; a failure is a programming error.
        guard let url = URL(string: "\(self.scheme)://\(self.authority)\(self.basePath)\(path)") else {
            preconditionFailure("InstanceAddress: unusable authority or base path")
        }
        return url
    }

    // MARK: - Rules

    /// Splits `host:port` when the part after the last colon is a port of up
    /// to five digits; everything else stays the host (and fails the host
    /// rules if it contains a colon).
    static func split(_ authority: String) -> (host: String, port: Int?) {
        guard let colon = authority.lastIndex(of: ":") else { return (authority, nil) }
        let host = authority[..<colon]
        let digits = authority[authority.index(after: colon)...]
        guard host.isEmpty == false,
              host.contains(where: { $0 == ":" || $0 == "[" || $0 == "]" }) == false,
              (1 ... 5).contains(digits.count),
              digits.allSatisfy({ $0.isASCII && $0.isNumber }),
              let port = Int(digits)
        else { return (authority, nil) }
        return (String(host), port)
    }

    /// The first rule `host` / `port` break, or `nil`.
    static func rejection(host: String, port: Int?, allowLoopback: Bool) -> ConnectLinkRejection? {
        if host == "localhost" || host == "127.0.0.1" {
            guard allowLoopback else { return .loopback }
            guard let port else { return nil }
            return (1 ... 65_535).contains(port) ? nil : .port
        }
        guard self.isDnsName(host) else { return .host }
        return port == nil ? nil : .port
    }

    /// Lower-case ASCII labels of 1–63 characters (`a–z`, `0–9`, `-`, not
    /// starting or ending with `-`), at least two of them, at most 253
    /// characters, and not an IPv4 literal.
    static func isDnsName(_ host: String) -> Bool {
        guard host.utf8.count <= 253,
              host.allSatisfy({ $0 == "." || ($0.isASCII && $0.isNumber) }) == false
        else { return false }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        return labels.count >= 2 && labels.allSatisfy(self.isLabel)
    }

    /// One to eight segments of 1–63 characters from `A–Z`, `a–z`, `0–9`,
    /// `-`, `.`, `_`, `~`, each led by `/` and none of them `.` or `..`; at
    /// most 200 characters. The empty base path (the root) is not one.
    static func isBasePath(_ path: String) -> Bool {
        guard path.utf8.count <= self.maxBasePathLength, path.hasPrefix("/") else { return false }
        let segments = path.dropFirst().split(separator: "/", omittingEmptySubsequences: false)
        return (1 ... 8).contains(segments.count) && segments.allSatisfy(self.isBasePathSegment)
    }

    private static func isBasePathSegment(_ segment: Substring) -> Bool {
        guard (1 ... 63).contains(segment.utf8.count), segment != ".", segment != ".." else { return false }
        return segment.utf8.allSatisfy { byte in
            (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A) || (byte >= 0x30 && byte <= 0x39)
                || byte == 0x2D || byte == 0x2E || byte == 0x5F || byte == 0x7E
        }
    }

    private static func isLabel(_ label: Substring) -> Bool {
        guard (1 ... 63).contains(label.utf8.count), label.first != "-", label.last != "-" else { return false }
        return label.utf8.allSatisfy { byte in
            (byte >= 0x61 && byte <= 0x7A) || (byte >= 0x30 && byte <= 0x39) || byte == 0x2D
        }
    }
}
