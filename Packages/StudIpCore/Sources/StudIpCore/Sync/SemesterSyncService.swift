//
//  SemesterSyncService.swift
//  StudIpCore / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Shared sync path for the Stud.IP `/semesters` resource.
//
//  Background: before this service existed, the semester list was
//  only pulled from the courses tab's view model. That left the home
//  cover stuck on a cold start: without a populated semester cache,
//  `FileRefSyncService.syncSemester(orgId:semesterId:)` cannot run
//  (it needs a semester ID), so the "Neuste Dateien" widget stayed
//  empty until the user visited the courses tab once and triggered
//  the inline `/semesters` fetch there.
//
//  Responsibilities:
//
//    - `sync(orgId:)` pulls every semester for the org and upserts
//      into the `SemesterRepository`. No aggregation, no parallel
//      branches – the resource is small (one record per term) and
//      the route is stable.
//
//  Architecture: closure-wrap pattern like the other sync services
//  (`AnnouncementSyncService`, `EventSyncService`,
//  `MessageSyncService`). Knows `JsonApiClient` only; the platform
//  client factory plumbing stays in `StudIpPlatform`.
//

import Foundation
#if canImport(OSLog)
    import OSLog
#endif

/// Fetches the organization's semesters and upserts them into the local cache.
public actor SemesterSyncService {
    // MARK: - Dependencies

    private let clientProvider: @Sendable (String) async throws -> JsonApiClient
    private let repository: any SemesterRepository
    /// Session generation; a sync started before a logout persists nothing.
    private let sessionEpoch: SessionEpoch

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "core.sync.semesters"
    )

    // MARK: - Init

    /// Creates the service with a per-organization client provider and the semester cache.
    public init(
        clientProvider: @Sendable @escaping (String) async throws -> JsonApiClient,
        repository: any SemesterRepository,
        sessionEpoch: SessionEpoch = .shared
    ) {
        self.clientProvider = clientProvider
        self.repository = repository
        self.sessionEpoch = sessionEpoch
    }

    // MARK: - Public sync entry point

    /// Pulls every semester for the org from `/semesters` and upserts
    /// the result. Best-effort: errors are logged but not thrown – the
    /// callers (home cover, files browser) fall back to the cache.
    ///
    /// Returns the count of semesters that came back, so the caller
    /// can log / decide whether the call was useful. Returns 0 on any
    /// error.
    @discardableResult
    public func sync(orgId: String) async -> Int {
        let timelineToken = BootTimeline.shared.beginInterval(BootPhase.syncSemester)
        defer { BootTimeline.shared.endInterval(timelineToken) }
        let epoch = self.sessionEpoch.current

        let client: JsonApiClient
        do {
            client = try await self.clientProvider(orgId)
        } catch {
            Self.logger.error(
                """
                Semester sync failed (client): orgId=\(orgId, privacy: .private(mask: .hash)) \
                error=\(String(describing: error), privacy: .private(mask: .hash))
                """
            )
            return 0
        }

        var resources: [SemesterResource] = []
        do {
            for resource in try await client.collectPages(SemesterResource.self, at: "semesters") {
                resources.append(resource)
            }
        } catch {
            Self.logger.error(
                """
                Semester sync failed (paginate): orgId=\(orgId, privacy: .private(mask: .hash)) \
                error=\(String(describing: error), privacy: .private(mask: .hash))
                """
            )
            return 0
        }

        let domain = resources.map { Semester.from(resource: $0, orgId: orgId) }
        do {
            // Signed out while the request ran: nothing of it may be stored.
            try self.sessionEpoch.check(epoch)
            try await self.repository.upsertAll(domain)
        } catch {
            Self.logger.error(
                "Semester sync upsert failed: orgId=\(orgId, privacy: .private(mask: .hash)) error=\(String(describing: error), privacy: .private(mask: .hash))"
            )
            return 0
        }

        Self.logger.info(
            "Semester sync done: orgId=\(orgId, privacy: .private(mask: .hash)) count=\(domain.count, privacy: .public)"
        )
        return domain.count
    }
}
