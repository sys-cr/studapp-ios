//
// HardenedURLSession.swift
// StudIpCore / JsonApi
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// A shared `URLSession` with the app's transport-security policy
// (``StudAppTLSPolicy``): TLS 1.2 is the minimum, TLS 1.3 the preferred
// and highest version – the handshake negotiates 1.3 wherever the
// Stud.IP host offers it. No certificate pinning: the Stud.IP hosts are
// operated by the institutions and are validated against the system
// trust store.
//
// Plain-HTTP connections (e.g. a local Stud.IP on
// `http://localhost` during development) are unaffected – the TLS
// version range applies to TLS handshakes only.
//

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#else
    import Security
#endif

/// Transport-security policy of every app session: TLS 1.2 minimum,
/// TLS 1.3 preferred (highest version offered, negotiated whenever the
/// server supports it).
public enum StudAppTLSPolicy {
    #if !canImport(FoundationNetworking)
        /// Lowest accepted TLS version.
        public static let minimumVersion: tls_protocol_version_t = .TLSv12

        /// Highest offered TLS version; the handshake prefers it.
        public static let maximumVersion: tls_protocol_version_t = .TLSv13

        /// Applies the version range to `configuration`.
        public static func apply(to configuration: URLSessionConfiguration) {
            configuration.tlsMinimumSupportedProtocolVersion = self.minimumVersion
            configuration.tlsMaximumSupportedProtocolVersion = self.maximumVersion
        }

        /// Whether a negotiated version is below TLS 1.3 (i.e. the
        /// connection fell back to TLS 1.2). `nil` (no TLS, e.g. plain
        /// HTTP to a local dev host) is not counted as a fallback.
        public static func isBelowPreferred(_ negotiated: tls_protocol_version_t?) -> Bool {
            guard let negotiated else { return false }
            return negotiated.rawValue < self.maximumVersion.rawValue
        }

        /// TLS version the last transaction of a finished task negotiated,
        /// from the task's metrics (`urlSession(_:task:didFinishCollecting:)`).
        public static func negotiatedVersion(in metrics: URLSessionTaskMetrics) -> tls_protocol_version_t? {
            metrics.transactionMetrics.last?.negotiatedTLSProtocolVersion
        }
    #else
        /// Linux Foundation (CI only) cannot express a TLS version range.
        public static func apply(to configuration: URLSessionConfiguration) {}
    #endif
}

public extension URLSession {
    /// Shared session with the app's TLS policy (``StudAppTLSPolicy``:
    /// TLS 1.2 minimum, TLS 1.3 preferred) on all HTTPS traffic.
    /// Use this instead of `URLSession.shared` for every network client
    /// so the transport-security policy is uniform across the app.
    ///
    /// The session keeps no disk cache and no cookies – every client talks
    /// with bearer tokens, and responses must not outlive a sign-out – and it
    /// never carries credentials or a request body to another origin (see
    /// `CrossOriginRedirectGuard`).
    static let studAppHardened: URLSession = {
        let configuration = URLSessionConfiguration.default
        StudAppTLSPolicy.apply(to: configuration)
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        return URLSession(configuration: configuration, delegate: CrossOriginRedirectGuard(), delegateQueue: nil)
    }()
}

/// Follows redirects within the site (``SiteURLs/isSameSite(_:as:)``): a
/// request that carried a bearer or a body goes nowhere else, neither to
/// another origin nor to another installation on the same host. A redirect
/// to another origin is refused when the request carried a bearer or a body, and otherwise
/// followed without credentials.
///
/// Stripping the `Authorization` header alone is not enough: a 307/308 keeps
/// method and body, so the token endpoint's `refresh_token` (or any other
/// POST body) would be posted to the foreign host. A refused redirect
/// completes the task with the 3xx response, which every client treats as a
/// failure.
final class CrossOriginRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(Self.redirect(request, from: task.originalRequest))
    }

    /// The request to follow: unchanged on the same site, `nil` (refused)
    /// for a credentialed or body-carrying request leaving it, and without
    /// the `Authorization` and version headers for a plain GET/HEAD leaving
    /// the origin.
    static func redirect(_ request: URLRequest, from original: URLRequest?) -> URLRequest? {
        if let original, let origin = original.url, let target = request.url, isSameOrigin(origin, target) {
            guard self.carriesSecrets(original) || self.carriesSecrets(request) else { return request }
            return SiteURLs.isSameSite(target, as: origin) ? request : nil
        }
        guard let original, self.carriesSecrets(original) == false, self.carriesSecrets(request) == false else {
            return nil
        }
        var stripped = request
        stripped.setValue(nil, forHTTPHeaderField: "Authorization")
        stripped.setValue(nil, forHTTPHeaderField: AppVersionHeader.name)
        return stripped
    }

    /// A bearer, a body or a method other than GET/HEAD – anything a foreign
    /// host must not receive.
    private static func carriesSecrets(_ request: URLRequest) -> Bool {
        let method = (request.httpMethod ?? "GET").uppercased()
        return request.value(forHTTPHeaderField: "Authorization") != nil
            || request.httpBody != nil
            || request.httpBodyStream != nil
            || (method != "GET" && method != "HEAD")
    }

    /// Scheme, host (case-insensitive) and effective port all match.
    static func isSameOrigin(_ lhs: URL, _ rhs: URL) -> Bool {
        lhs.scheme?.lowercased() == rhs.scheme?.lowercased()
            && lhs.host?.lowercased() == rhs.host?.lowercased()
            && self.effectivePort(lhs) == self.effectivePort(rhs)
    }

    private static func effectivePort(_ url: URL) -> Int? {
        if let port = url.port { return port }
        switch url.scheme?.lowercased() {
        case "https": return 443
        case "http": return 80
        default: return nil
        }
    }
}
