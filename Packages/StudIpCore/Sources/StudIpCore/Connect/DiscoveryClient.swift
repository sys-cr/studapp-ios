//
//  DiscoveryClient.swift
//  StudIpCore / Connect
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Fetches the app-connect discovery of an instance: over the hardened
//  session (no cookies, no disk cache, no credentials across origins), with
//  a time and a size limit, and conditionally with the ETag of the last
//  valid answer.
//

import Foundation
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Loads and validates discovery answers.
public actor DiscoveryClient {
    /// Longest a discovery may take, from request to last byte.
    public static let timeout: Duration = .seconds(15)
    /// Largest accepted answer. A real one is about 2 KB.
    public static let maxBytes = 256 * 1_024

    private struct CachedAnswer {
        let etag: String
        let body: Data
    }

    private let session: URLSession
    private let timeout: Duration
    private let appVersion: String?
    private var cache: [InstanceAddress: CachedAnswer] = [:]

    /// Creates a client on `session` (the hardened app session by default)
    /// that announces `appVersion`, if given.
    public init(
        session: URLSession = .studAppHardened,
        timeout: Duration = DiscoveryClient.timeout,
        appVersion: String? = nil
    ) {
        self.session = session
        self.timeout = timeout
        self.appVersion = appVersion
    }

    /// The validated discovery of `address`.
    ///
    /// - Throws: ``DiscoveryError``.
    public func discover(_ address: InstanceAddress) async throws -> InstanceDiscovery {
        var request = URLRequest(url: address.discoveryURL, cachePolicy: .reloadIgnoringLocalCacheData)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.announceAppVersion(self.appVersion)
        let cached = self.cache[address]
        if let cached {
            request.setValue(cached.etag, forHTTPHeaderField: "If-None-Match")
        }
        let (data, status, etag) = try await self.load(request)
        let body: Data
        switch status {
        case 200:
            body = data
        case 304:
            guard let cached else { throw DiscoveryError.unreachable }
            body = cached.body
        case 404, 410:
            throw DiscoveryError.notAvailable
        default:
            throw DiscoveryError.unreachable
        }
        let discovery = try DiscoveryValidator.validate(body, for: address).get()
        if status == 200 {
            self.cache[address] = etag.map { CachedAnswer(etag: $0, body: body) }
        }
        return discovery
    }

    /// Body, status and ETag of `request`, within the time and size limits.
    private func load(_ request: URLRequest) async throws -> (Data, Int, String?) {
        let session = self.session
        let timeout = self.timeout
        do {
            let (data, response) = try await withThrowingTaskGroup(of: (Data, URLResponse).self) { group in
                group.addTask { try await session.loadData(for: request, limit: Self.maxBytes) }
                group.addTask {
                    try await Task.sleep(for: timeout)
                    throw URLError(.timedOut)
                }
                defer { group.cancelAll() }
                guard let first = try await group.next() else { throw URLError(.unknown) }
                return first
            }
            guard let http = response as? HTTPURLResponse else { throw DiscoveryError.unreachable }
            return (data, http.statusCode, http.value(forHTTPHeaderField: "ETag"))
        } catch is ResponseTooLarge {
            throw DiscoveryError.invalid(.tooLarge)
        } catch let error as DiscoveryError {
            throw error
        } catch {
            throw DiscoveryError.unreachable
        }
    }
}

/// Source of validated discovery answers; ``DiscoveryClient`` in the app.
public protocol InstanceDiscovering: Sendable {
    /// The validated discovery of `address`; throws ``DiscoveryError``.
    func discover(_ address: InstanceAddress) async throws -> InstanceDiscovery
}

extension DiscoveryClient: InstanceDiscovering {}
