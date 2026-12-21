//
//  SpotlightReindexCoordinator.swift
//  App / Spotlight
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Pulls the top-100 courses / announcements / file refs out of the
//  repositories and hands them to ``SpotlightIndexer``. Called at the
//  three strategic points where the local cache is known to be
//  current:
//
//    1. Post-login bootstrap (`RootView.bootstrapPostLogin()`).
//    2. End of a successful background-sync round
//       (`BackgroundSyncService` completion hook).
//    3. Manual pull-to-refresh on one of the tabs – fire-and-forget
//       so the user does not wait on the index update.
//
//  Why a coordinator and not a per-VM hook:
//   - Three different VMs (`CoursesViewModel`, `AnnouncementsViewModel`,
//     `FolderTreeViewModel`) drive the same data; indexing from each
//     would duplicate the call site and double-index every item.
//   - The reindex needs the **whole** cached set, not just the
//     currently-visible filter slice – putting the wiring next to a
//     VM would have to bypass the VM's filter logic. A standalone
//     coordinator reads straight from the repositories.
//

import Foundation
import OSLog
import StudIpCore
import StudIpPlatform

/// Pulls top-100 items per category from the repositories and hands
/// them to the indexer. Idempotent – safe to call from any of the
/// three trigger points listed in the file header.
public actor SpotlightReindexCoordinator {
    private let courseRepository: any CourseRepository
    private let announcementRepository: any AnnouncementRepository
    private let fileRefRepository: any FileRefRepository
    private let indexer: SpotlightIndexer
    private let sessionEpoch: SessionEpoch

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "app.spotlight"
    )

    public init(
        courseRepository: any CourseRepository,
        announcementRepository: any AnnouncementRepository,
        fileRefRepository: any FileRefRepository,
        indexer: SpotlightIndexer,
        sessionEpoch: SessionEpoch = .shared
    ) {
        self.courseRepository = courseRepository
        self.announcementRepository = announcementRepository
        self.fileRefRepository = fileRefRepository
        self.indexer = indexer
        self.sessionEpoch = sessionEpoch
    }

    /// Top-level entry point. Reindexes all three categories for the
    /// supplied org. Errors per category are logged but not thrown –
    /// a single failure must not abort the rest of the reindex.
    ///
    /// `epoch` is the session the caller started in: after a sign-out the
    /// previous account's items must not go back into system search, so
    /// each category is checked right before it is handed to the indexer.
    /// Does nothing while the iPhone search is switched off.
    public func reindex(orgId: String, epoch: SessionEpoch.Token) async {
        guard SpotlightPreference.isEnabled else { return }
        await self.reindexCourses(orgId: orgId, epoch: epoch)
        await self.reindexAnnouncements(orgId: orgId, epoch: epoch)
        await self.reindexFiles(orgId: orgId, epoch: epoch)
    }

    // MARK: - Per-category implementations

    private func reindexCourses(orgId: String, epoch: SessionEpoch.Token) async {
        do {
            let courses = try await self.courseRepository.all(forOrgId: orgId)
            guard self.sessionEpoch.isCurrent(epoch) else { return }
            await self.indexer.indexCourses(courses)
        } catch {
            Self.logger.error(
                "Spotlight reindex (courses) failed: \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    private func reindexAnnouncements(orgId: String, epoch: SessionEpoch.Token) async {
        do {
            let announcements = try await self.announcementRepository.all(forOrgId: orgId)
            guard self.sessionEpoch.isCurrent(epoch) else { return }
            await self.indexer.indexAnnouncements(announcements)
        } catch {
            Self.logger.error(
                "Spotlight reindex (announcements) failed: \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    private func reindexFiles(orgId: String, epoch: SessionEpoch.Token) async {
        do {
            // `recentlyProvided` returns the top-N by `lastOpenedAt` /
            // `chdate` – exactly the "recently relevant" set Spotlight
            // wants. We cap at `maxItemsPerCategory` so the indexer
            // does not have to trim again.
            let files = try await self.fileRefRepository.recentlyProvided(
                orgId: orgId,
                limit: SpotlightIndexer.maxItemsPerCategory
            )
            guard self.sessionEpoch.isCurrent(epoch) else { return }
            await self.indexer.indexFileRefs(files, contextProvider: { _ in nil })
        } catch {
            Self.logger.error(
                "Spotlight reindex (files) failed: \(error.localizedDescription, privacy: .public)"
            )
        }
    }
}
