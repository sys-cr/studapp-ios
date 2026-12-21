//
//  JsonApiClientFactory.swift
//  StudIpPlatform / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Builds a JsonApiClient for a specific org and wires the
//  TokenProvider + 401-refresh hook to the AuthService.
//
//  Constraints:
//     Systemic tenant isolation (baseURL comes from the org)
//     Token comes from the Keychain via AuthService
//     Eager refresh + 401-refresh hook (race lock in the coordinator)
//

import Foundation
import StudIpCore

/// Errors when building a JsonApiClient.
public enum JsonApiClientFactoryError: Error, Sendable, Equatable {
    /// The given `orgId` is not known to the OrgDirectory.
    case organizationNotFound(orgId: String)
}

/// Builds a per-org `JsonApiClient` with a wired-up auth path.
///
/// One client per organisation, kept for the session: every build would
/// otherwise fetch the directory over HTTP again, and each fresh client
/// re-resolves the user id (`GET /users/me`) that the clients cache
/// internally – a refresh would spend a dozen of those. The clients share
/// the `AuthService` for token-refresh coalescing. ``invalidate(orgId:)``
/// drops them on sign-out, so the next account starts with an empty cache.
public actor JsonApiClientFactory {
    private let orgDirectory: any OrgDirectoryClient
    private let authService: any AuthService
    private let session: URLSession
    /// The app's own version, passed on to every client it builds so each
    /// request announces it as `X-App-Version`. Injected from the app layer
    /// (it reads the bundle); `nil` leaves the header off.
    private let appVersion: String?
    /// Forwarded to every client as its reportable-problem hook, so a failed
    /// call surfaces once to the app instead of failing silently.
    private let onProblem: (@Sendable (JsonApiServerProblem, SessionEpoch.Token) async -> Void)?
    private var clients: [String: JsonApiClient] = [:]
    /// Builds still waiting for the directory. `make` suspends while the
    /// directory answers; a second caller for the same org in that window
    /// joins the running build instead of creating a second client with
    /// its own user-id cache.
    private var inFlight: [String: Task<JsonApiClient, Error>] = [:]
    /// Bumped by `invalidate`; a build that started before it must not
    /// cache its client for the next account.
    private var generation = 0

    /// Creates a factory resolving organizations and tokens from the given services.
    public init(
        orgDirectory: any OrgDirectoryClient,
        authService: any AuthService,
        appVersion: String? = nil,
        onProblem: (@Sendable (JsonApiServerProblem, SessionEpoch.Token) async -> Void)? = nil,
        session: URLSession = .studAppHardened
    ) {
        self.orgDirectory = orgDirectory
        self.authService = authService
        self.appVersion = appVersion
        self.onProblem = onProblem
        self.session = session
    }

    /// Builds a client for the given org.
    ///
    /// - Throws: JsonApiClientFactoryError/organizationNotFound when
    ///   the `orgId` is not present in the directory.
    public func make(forOrgId orgId: String) async throws -> JsonApiClient {
        if let cached = self.clients[orgId] { return cached }
        if let running = self.inFlight[orgId] { return try await running.value }
        let generation = self.generation
        let task = Task { try await self.build(forOrgId: orgId) }
        self.inFlight[orgId] = task
        defer {
            if self.inFlight[orgId] == task { self.inFlight[orgId] = nil }
        }
        let client = try await task.value
        if self.generation == generation {
            self.clients[orgId] = client
        }
        return client
    }

    private func build(forOrgId orgId: String) async throws -> JsonApiClient {
        let orgs = try await orgDirectory.fetchOrganizations()
        guard let org = orgs.first(where: { $0.id == orgId }) else {
            throw JsonApiClientFactoryError.organizationNotFound(orgId: orgId)
        }

        let auth = self.authService

        return JsonApiClient(
            baseURL: org.jsonApiBaseUrl,
            tokenProvider: { try await auth.validAccessToken(for: orgId) },
            onUnauthorized: {
                _ = try await auth.refresh(for: orgId)
            },
            onAccessRefused: { reason, epoch in
                await auth.reportAccessRefused(orgId: orgId, reason: reason, epoch: epoch)
            },
            onProblem: self.onProblem,
            appVersion: self.appVersion,
            session: self.session
        )
    }

    /// Drops the cached client(s); `nil` clears every organisation. Called on
    /// sign-out so a later account never inherits the previous user id.
    public func invalidate(orgId: String? = nil) {
        self.generation += 1
        if let orgId {
            self.clients[orgId] = nil
            self.inFlight[orgId] = nil
        } else {
            self.clients.removeAll()
            self.inFlight.removeAll()
        }
    }
}
