//
//  ConnectLink.swift
//  StudIpCore / Connect
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  How a Stud.IP instance hands its address – and optionally a pairing
//  code – to the app, as defined by the connect-link contract of the
//  app-connect plugin:
//
//    landing page URL  https://<host><base path>/plugins.php/appconnect/get#p=<code>
//                      (the QR code on the profile page)
//    connect link      de.studapp2.open:/connect?host=<host>[&path=<base path>][&p=<code>]
//                      ("Open in the app" on the landing page)
//
//  The base path (`/studip`) is empty for an instance at the root of its
//  host.
//
//  A parsed link never connects on its own: it only names the instance
//  whose discovery the app then fetches and shows for confirmation.
//

import Foundation

/// What a link asks for: connect to `address`, redeeming `code` if given.
public struct ConnectRequest: Equatable, Sendable {
    /// The instance to connect to.
    public let address: InstanceAddress
    /// Pairing code from the profile page, if the link carried one.
    public let code: PairingCode?

    /// Creates a request.
    public init(address: InstanceAddress, code: PairingCode?) {
        self.address = address
        self.code = code
    }
}

/// The first rule a link breaks. Logged instead of the link, which may
/// carry a pairing code.
public enum ConnectLinkRejection: String, Error, Sendable, Equatable {
    case scheme, authority, path, hostMissing, hostDuplicate, host, port, loopback, code, codeDuplicate, query,
         basePath, basePathDuplicate
}

/// Parser for connect links and landing page URLs.
public enum ConnectLink {
    /// The app's private URL scheme.
    public static let scheme = "de.studapp2.open"
    /// Path of a connect link.
    public static let connectPath = "/connect"
    /// Path of the landing page on the instance.
    public static let landingPath = "/plugins.php/appconnect/get"

    /// Whether this build accepts the local test instance: `localhost` and
    /// `127.0.0.1`, over plain http, with a port. Debug builds only.
    public static var allowsLoopback: Bool {
        #if DEBUG
            true
        #else
            false
        #endif
    }

    /// Parses either form: a connect link when `input` starts with the app
    /// scheme, a landing page URL otherwise.
    public static func parse(
        _ input: String,
        allowLoopback: Bool = Self.allowsLoopback
    ) -> Result<ConnectRequest, ConnectLinkRejection> {
        input.hasPrefix(self.scheme + ":")
            ? self.parseConnectLink(input, allowLoopback: allowLoopback)
            : self.parseLandingURL(input, allowLoopback: allowLoopback)
    }

    /// Parses a URL the system handed to the app. iOS may deliver
    /// `de.studapp2.open:/connect?…` as `de.studapp2.open:///connect?…`; an
    /// empty authority is no authority, so the link is read in its written
    /// form. A non-empty authority is still rejected.
    public static func parse(
        _ url: URL,
        allowLoopback: Bool = Self.allowsLoopback
    ) -> Result<ConnectRequest, ConnectLinkRejection> {
        let text = url.absoluteString
        let emptyAuthority = self.scheme + ":///"
        guard text.lowercased().hasPrefix(emptyAuthority) else { return self.parse(text, allowLoopback: allowLoopback) }
        return self.parse(self.scheme + ":/" + text.dropFirst(emptyAuthority.count), allowLoopback: allowLoopback)
    }

    // MARK: - Connect link

    /// `de.studapp2.open:/connect?host=<host>[&path=<base path>][&p=<code>]`;
    /// `host` exactly once, `path` and `p` at most once, other parameters
    /// ignored.
    public static func parseConnectLink(
        _ input: String,
        allowLoopback: Bool = Self.allowsLoopback
    ) -> Result<ConnectRequest, ConnectLinkRejection> {
        let prefix = self.scheme + ":"
        guard input.hasPrefix(prefix) else { return .failure(.scheme) }
        let rest = input.dropFirst(prefix.count)
        guard rest.hasPrefix("//") == false else { return .failure(.authority) }
        let beforeFragment = rest.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0]
        let parts = beforeFragment.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts[0] == self.connectPath else { return .failure(.path) }
        let params = self.queryParameters(parts.count > 1 ? parts[1] : "")
        return Result {
            let address = try self.address(
                from: params["host"] ?? [],
                paths: params["path"] ?? [],
                allowLoopback: allowLoopback
            )
            return try ConnectRequest(address: address, code: self.code(from: params["p"] ?? []))
        }
        .mapError { $0 as? ConnectLinkRejection ?? .host }
    }

    /// The host rules come first, then the base path: `path` decoded once,
    /// and an empty value is no base path but a broken one.
    private static func address(from hosts: [String], paths: [String], allowLoopback: Bool) throws -> InstanceAddress {
        guard let host = hosts.first else { throw ConnectLinkRejection.hostMissing }
        guard hosts.count == 1 else { throw ConnectLinkRejection.hostDuplicate }
        let root = try InstanceAddress(authority: host, allowLoopback: allowLoopback)
        guard let basePath = paths.first else { return root }
        guard paths.count == 1 else { throw ConnectLinkRejection.basePathDuplicate }
        guard InstanceAddress.isBasePath(basePath) else { throw ConnectLinkRejection.basePath }
        return try InstanceAddress(host: root.host, port: root.port, basePath: basePath, allowLoopback: allowLoopback)
    }

    private static func code(from codes: [String]) throws -> PairingCode? {
        guard let raw = codes.first else { return nil }
        guard codes.count == 1 else { throw ConnectLinkRejection.codeDuplicate }
        guard let code = PairingCode(raw) else { throw ConnectLinkRejection.code }
        return code
    }

    /// Name → values in order; percent-decoded, `+` kept as it is.
    private static func queryParameters(_ query: Substring) -> [String: [String]] {
        var params: [String: [String]] = [:]
        for pair in query.split(separator: "&") {
            let nameValue = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let name = self.decode(nameValue[0])
            params[name, default: []].append(nameValue.count > 1 ? self.decode(nameValue[1]) : "")
        }
        return params
    }

    /// Malformed escapes stay as they are and then fail the value rules.
    private static func decode(_ value: Substring) -> String {
        String(value).removingPercentEncoding ?? String(value)
    }

    // MARK: - Landing page URL

    /// `https://<host><base path>/plugins.php/appconnect/get[#p=<code>]`, no
    /// query, no user info. The base path is taken as it stands in the URL,
    /// without decoding. Debug builds also accept `http://localhost` and
    /// `http://127.0.0.1` with a port.
    public static func parseLandingURL(
        _ input: String,
        allowLoopback: Bool = Self.allowsLoopback
    ) -> Result<ConnectRequest, ConnectLinkRejection> {
        guard let components = URLComponents(string: input),
              let scheme = components.scheme?.lowercased(),
              let host = components.host, host.isEmpty == false
        else { return .failure(.scheme) }
        let loopback = OrganizationURLPolicy.isLoopbackHost(host)
        guard scheme == "https" || (allowLoopback && loopback && scheme == "http") else { return .failure(.scheme) }
        guard components.user == nil, components.password == nil else { return .failure(.host) }
        let path = components.percentEncodedPath
        guard path.hasSuffix(self.landingPath) else { return .failure(.path) }
        let basePath = String(path.dropLast(self.landingPath.count))
        guard basePath.isEmpty || InstanceAddress.isBasePath(basePath) else { return .failure(.basePath) }
        guard components.query == nil else { return .failure(.query) }
        return Result {
            let address = try InstanceAddress(
                host: host,
                port: components.port,
                basePath: basePath,
                allowLoopback: allowLoopback
            )
            return try ConnectRequest(address: address, code: self.fragmentCode(components.fragment))
        }
        .mapError { $0 as? ConnectLinkRejection ?? .host }
    }

    /// A fragment must carry a well-formed `p`; no fragment means no code.
    private static func fragmentCode(_ fragment: String?) throws -> PairingCode? {
        guard let fragment else { return nil }
        guard let raw = self.queryParameters(Substring(fragment))["p"]?.last,
              let code = PairingCode(raw)
        else { throw ConnectLinkRejection.code }
        return code
    }
}
