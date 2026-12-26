//
// UserSearchRepository.swift
// StudIpCore / Users
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// User full-text search for the recipient picker (composer + replies).
//
// Stud.IP 6.2 endpoint: `GET /users?filter[search]=<query>`.
//
// Intentionally NO local cache:
// - Search results are transient (input-triggered).
// - User records are PII; a persistent list of organization members in
//   the client would be a privacy risk and against data minimization
//   (`Privacy by Design`).
// - Performance gain would be minimal: each input triggers a fresh
//   server roundtrip anyway (debounce in the view model).
//

import Foundation
#if canImport(OSLog)
    import OSLog
#endif

/// Full-text search for Stud.IP users, filtered via `filter[search]`.
public protocol UserSearchRepository: Sendable {
    /// Server-side search for users with a substring match in username,
    /// first name, last name, or email.
    ///
    /// - Parameters:
    ///   - query: Search term. The caller ensures it is ≥ 3 characters
    ///     and debounced (typically 300 ms in the UI).
    ///   - orgId: Organization tenant – token + base URL come per
    ///     `JsonApiClient` instance from JsonApiClientFactory.
    ///   - limit: Maximum number of hits in the answer. Default 30
    ///     (one JSON:API page).
    ///
    /// - Returns: List of UserSummary records (in server order).
    ///
    /// - Throws: JsonApiError (server error), `URLError` (transport),
    ///   `CancellationError` on task cancel.
    func search(
        query: String,
        orgId: String,
        limit: Int
    ) async throws -> [UserSummary]

    /// One-shot lookup of a single user by ID. Used by the composer
    /// for the "Reply" prefill: turn Message.senderId (just an ID,
    /// no display name) into a complete UserSummary for the recipient
    /// chip.
    ///
    /// `nil` if the server returns `404` (user no longer exists).
    /// Other errors are propagated.
    func findById(_ id: String, orgId: String) async throws -> UserSummary?
}

/// Default implementation: one server roundtrip per call, no cache.
public actor JsonApiUserSearchRepository: UserSearchRepository {
    private let clientProvider: @Sendable (_ orgId: String) async throws -> JsonApiClient
    private let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "users.search"
    )

    /// - Parameter clientProvider: Returns an authenticated JsonApiClient
    ///   per `orgId`. Production wraps
    ///   JsonApiClientFactory.make(forOrgId:) in a closure
    ///   (StudIpCore doesn't import StudIpPlatform).
    public init(
        clientProvider: @escaping @Sendable (_ orgId: String) async throws -> JsonApiClient
    ) {
        self.clientProvider = clientProvider
    }

    /// Searches users by the trimmed query and returns up to `limit` unique matches.
    public func search(
        query: String,
        orgId: String,
        limit: Int = 30
    ) async throws -> [UserSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isNotEmpty else { return [] }

        let client = try await clientProvider(orgId)
        let stream = client.paginate(
            UserMeResource.self,
            at: "users",
            filters: ["search": trimmed],
            pageSize: max(1, limit)
        )

        var collected: [UserSummary] = []
        var domainSeen: Set<String> = []
        do {
            for try await resource in stream {
                if Task.isCancelled { throw CancellationError() }
                if domainSeen.insert(resource.id).inserted {
                    collected.append(UserSummary.from(resource: resource, orgId: orgId))
                }
                if collected.count >= limit { break }
            }
            // A cancelled consumer sees the stream end without an error.
            try Task.checkCancellation()
        } catch JsonApiError.incompletePaging {
            // A search shows what it found.
        }
        // No PII in logs – we only log the hit count.
        self.logger.debug("user-search hits=\(collected.count, privacy: .public)")
        return collected
    }

    /// Loads one user by ID; returns `nil` for a blank ID or when the server answers 404.
    public func findById(_ id: String, orgId: String) async throws -> UserSummary? {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isNotEmpty else { return nil }

        let client = try await clientProvider(orgId)
        do {
            let doc = try await client.fetch(UserMeResource.self, at: "users/\(trimmed)")
            switch doc.data {
            case let .single(resource):
                return UserSummary.from(resource: resource, orgId: orgId)
            case let .collection(resources):
                // Defensive – `/users/{id}` should return single, but if an
                // older server patch returns a list, we take the first hit.
                guard let first = resources.first else { return nil }
                return UserSummary.from(resource: first, orgId: orgId)
            }
        } catch let error as JsonApiError where error.status == 404 {
            return nil
        }
    }
}
