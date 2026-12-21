//
//  FileProviderSupport.swift
//  StudIpPlatform / FileProvider
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Small pure pieces of the Files-app integration: enumeration paging,
//  sync anchors, the token gate and the mapping of errors onto the codes
//  the Files app understands.
//

import FileProvider
import Foundation
import StudIpCore

// MARK: - Paging

/// Splits an already loaded listing into the pages the system asks for.
public enum FileProviderPaging {
    private static let prefix = "offset:"

    /// The slice starting at `page` and the page to continue with, `nil` at
    /// the end. The system's own initial pages (and anything unreadable)
    /// start at the beginning.
    public static func page<Element>(
        _ items: [Element],
        startingAt page: Data,
        size: Int
    ) -> (items: [Element], next: Data?) {
        let offset = Self.offset(of: page)
        guard offset < items.count, size > 0 else { return ([], nil) }
        let end = min(items.count, offset + size)
        let next = end < items.count ? Data((Self.prefix + String(end)).utf8) : nil
        return (Array(items[offset ..< end]), next)
    }

    private static func offset(of page: Data) -> Int {
        guard let text = String(data: page, encoding: .utf8), text.hasPrefix(Self.prefix),
              let value = Int(text.dropFirst(prefix.count)), value >= 0
        else { return 0 }
        return value
    }
}

// MARK: - Sync anchor

/// The extension tracks no server changes. An anchor therefore only records
/// when a listing was taken: within a short window a revisit reports "no
/// changes", afterwards the anchor expires and the system lists again –
/// which also removes items that disappeared on the server.
public enum FileProviderSyncAnchor {
    /// How long a listing counts as current.
    public static let freshness: TimeInterval = 60

    /// An anchor for a listing taken at `now`.
    public static func make(now: Date) -> Data {
        Data(String(Int64(now.timeIntervalSince1970)).utf8)
    }

    /// Whether a listing taken at the anchor's time is still current.
    public static func isFresh(_ anchor: Data, now: Date) -> Bool {
        guard let text = String(data: anchor, encoding: .utf8), let seconds = Int64(text) else { return false }
        let age = now.timeIntervalSince1970 - TimeInterval(seconds)
        return age >= 0 && age < Self.freshness
    }
}

// MARK: - Access

/// Hands the stored access token to the extension's requests.
///
/// The extension deliberately never refreshes a token: the refresh token
/// rotates on use, and two processes refreshing concurrently could each
/// invalidate the other's result and sign the user out. An expired token
/// instead surfaces as "not authenticated"; the Files app then offers to
/// open the app, which refreshes the session on its next start.
public enum FileProviderAccess {
    /// Tokens this close to expiry are treated as expired, so a request
    /// does not start with a token that lapses on its way.
    static let expiryMargin: TimeInterval = 15

    /// The access token, or `NSFileProviderError(.notAuthenticated)`.
    public static func accessToken(from tokens: OAuth2Tokens?, now: Date) throws -> String {
        guard let tokens, tokens.expiresAt.timeIntervalSince(now) > Self.expiryMargin else {
            throw NSFileProviderError(.notAuthenticated)
        }
        return tokens.accessToken
    }

    /// A catalog for the session the app published, or
    /// `NSFileProviderError(.notAuthenticated)` when there is none. Tokens
    /// are read from the Keychain on every request.
    public static func makeCatalog(
        store: FileProviderContextStore,
        tokenStorage: any TokenStorage,
        appVersion: String? = nil
    ) throws -> FileProviderCatalog {
        guard let context = store.load() else {
            throw NSFileProviderError(.notAuthenticated)
        }
        let orgId = context.orgId
        return FileProviderCatalog(
            context: context,
            tokenProvider: {
                let tokens = try await tokenStorage.loadTokens(for: orgId)
                return try Self.accessToken(from: tokens, now: Date())
            },
            appVersion: appVersion
        )
    }
}

// MARK: - Errors

/// Translates JSON:API and transport errors into the errors the Files app
/// knows how to present.
public enum FileProviderErrorMapping {
    /// The error to hand to a File Provider completion handler.
    public static func map(_ error: Error) -> Error {
        if error is NSFileProviderError || error is CocoaError { return error }
        if error is CancellationError { return CocoaError(.userCancelled) }
        if let urlError = error as? URLError, urlError.code == .cancelled { return CocoaError(.userCancelled) }
        guard let apiError = error as? JsonApiError else {
            return NSFileProviderError(.serverUnreachable)
        }
        switch apiError.status {
        case 401: return NSFileProviderError(.notAuthenticated)
        case 403, 404, 410: return NSFileProviderError(.noSuchItem)
        default: return NSFileProviderError(.serverUnreachable)
        }
    }
}

// MARK: - Content transport

public extension URLSession {
    /// Session for file content: app TLS policy (TLS 1.2 minimum, TLS 1.3
    /// preferred), no disk cache or cookies, and redirects are only
    /// followed within the organisation's origin.
    static let studAppFileProviderContent: URLSession = {
        let configuration = URLSessionConfiguration.default
        StudAppTLSPolicy.apply(to: configuration)
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        return URLSession(configuration: configuration, delegate: SameOriginRedirectPolicy(), delegateQueue: nil)
    }()
}

/// Refuses every redirect that leaves the request's site – its origin and
/// the base path Stud.IP is installed below; the refused redirect then
/// fails the download as a non-success response.
final class SameOriginRedirectPolicy: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard let origin = task.originalRequest?.url, let target = request.url,
              Self.follows(target, from: origin)
        else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }

    static func follows(_ target: URL, from origin: URL) -> Bool {
        self.isSameOrigin(origin, target) && SiteURLs.isSameSite(target, as: origin)
    }

    /// Scheme, host (case-insensitive) and port all match.
    static func isSameOrigin(_ lhs: URL, _ rhs: URL) -> Bool {
        lhs.scheme?.lowercased() == rhs.scheme?.lowercased()
            && lhs.host?.lowercased() == rhs.host?.lowercased()
            && lhs.port == rhs.port
    }
}
