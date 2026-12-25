// AnnouncementsViewModel.swift
// App / Features / Announcements
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// state holder for the news list, with repository and
// JsonApiClient wiring.
// Load path (`load`):
// 1. Read current org from SessionStateRepository
// 2. Cache-first: `repository.all(...)` / `repository.forSeminar(...)`
// – if not empty, set `viewState = .loaded(...)` immediately
// 3. API sync via JsonApiClient.paginate(NewsResource.self, …), mapping
// via Announcement.from(resource:orgId:seminarId:) (sanitizes HTML
// body), `repository.upsertAll(...)`
// 4. Reload from the repository – sorted by `chdate desc`
// Preview init (`init(initialState:seminarId:)`) remains for previews
// without DI; `load` is then a no-op.
// `@Observable` (iOS 17), `@MainActor`.

import Foundation
import Observation
import OSLog
import StudIpCore
import StudIpPlatform

/// State of the announcements list.
enum AnnouncementsViewState: Equatable {
    case loading
    case loaded([Announcement])
    case error(String)

    var isEmpty: Bool {
        if case let .loaded(items) = self { return items.isEmpty }
        return false
    }
}

/// View model for AnnouncementsView.
@Observable
@MainActor
final class AnnouncementsViewModel {
    // MARK: - State

    var viewState: AnnouncementsViewState = .loading
    var searchText: String = ""

    /// `nil` = global university news; `some` = news of this course only.
    let seminarId: String?

    /// `courseId → human-readable title` lookup populated from the
    /// CourseRepository on load. Used by the list to (1) cluster
    /// course-bound announcements under their course title and (2)
    /// surface the course title as searchable context.
    private(set) var courseTitles: [String: String] = [:]

    /// IDs of announcements the user has opened in the detail view at
    /// least once. Persisted in `UserDefaults` keyed per org so the
    /// "unread first" sort survives an app restart. UserDefaults is
    /// the right home here: per-user device-local data, no PII, no
    /// cross-device sync needed.
    private(set) var readIds: Set<String> = []

    // MARK: - Dependencies (optional – preview init omits them)

    private let repository: (any AnnouncementRepository)?
    private let syncService: AnnouncementSyncService?
    private let sessionRepository: (any SessionStateRepository)?
    private let courseRepository: (any CourseRepository)?
    private let syncOperationRepository: (any SyncOperationRepository)?

    /// Active org ID – cached after the first successful load so
    /// ``markAsRead(_:)`` can persist without re-reading the session.
    private var cachedOrgId: String?

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "feat.announcements"
    )

    // MARK: - Inits

    /// Production init with dependency injection.
    init(
        repository: any AnnouncementRepository,
        syncService: AnnouncementSyncService,
        sessionStateRepository: any SessionStateRepository,
        courseRepository: (any CourseRepository)? = nil,
        syncOperationRepository: (any SyncOperationRepository)? = nil,
        seminarId: String? = nil
    ) {
        self.repository = repository
        self.syncService = syncService
        self.sessionRepository = sessionStateRepository
        self.courseRepository = courseRepository
        self.syncOperationRepository = syncOperationRepository
        self.seminarId = seminarId
    }

    /// Preview init for previews / snapshot tests. `load` is a no-op;
    /// `viewState` stays on the passed `initialState`.
    init(
        initialState: AnnouncementsViewState = .loading,
        seminarId: String? = nil,
        courseTitles: [String: String] = [:]
    ) {
        self.viewState = initialState
        self.seminarId = seminarId
        self.repository = nil
        self.syncService = nil
        self.sessionRepository = nil
        self.courseRepository = nil
        self.syncOperationRepository = nil
        self.courseTitles = courseTitles
    }

    // MARK: - Load path

    /// Triggers the load cycle: cache-first, then API sync. In preview
    /// mode (no DI) a no-op.
    ///
    /// - Parameter force: `true` bypasses the per-`(orgId, resource)`
    ///   sync cooldown – pass it from pull-to-refresh, leave it
    ///   `false` for ambient triggers (`.task`, `.onChange`).
    func load(force: Bool = false) async {
        guard
            let repository,
            let syncService,
            let sessionRepository
        else {
            return
        }

        self.viewState = .loading

        guard let orgId = await self.currentOrgId(sessionRepository) else { return }
        self.cachedOrgId = orgId
        self.readIds = AnnouncementReadStateStore.loadReadIds(forOrgId: orgId)
        await self.refreshCourseTitles(orgId: orgId)

        // Cache-first: show the existing state immediately.
        if let cached = try? await loadFromCache(orgId: orgId, repository: repository),
           !cached.isEmpty { // reason: logical NOT on Bool
            self.viewState = .loaded(cached)
        }

        await self.syncAndShow(orgId: orgId, force: force, syncService: syncService, repository: repository)
    }

    /// The signed-in org; without one it shows the reason and returns `nil`.
    private func currentOrgId(_ sessionRepository: any SessionStateRepository) async -> String? {
        do {
            if let session = try await sessionRepository.loadCurrentSession() { return session.orgId }
            self.viewState = .error("feat.announcements.error.no_session")
        } catch {
            Self.logger.error("loadCurrentSession failed: \(error.localizedDescription, privacy: .public)")
            self.viewState = .error("feat.announcements.error.network")
        }
        return nil
    }

    /// API sync (best-effort), delegated to the shared service, then the
    /// cache it filled.
    private func syncAndShow(
        orgId: String,
        force: Bool,
        syncService: AnnouncementSyncService,
        repository: any AnnouncementRepository
    ) async {
        do {
            if let seminarId {
                try await syncService.syncSingleCourse(seminarId: seminarId, orgId: orgId)
            } else {
                await syncService.syncAggregated(orgId: orgId, force: force)
            }
            let synced = try await loadFromCache(orgId: orgId, repository: repository)
            if synced.isEmpty, await self.hasNeverSynced(orgId: orgId) {
                self.viewState = .error("feat.announcements.error.network")
            } else {
                self.viewState = .loaded(synced)
            }
        } catch is CancellationError {
            // The person left; that is no failure to show.
            return
        } catch {
            Self.logger.error("News sync failed: \(error.localizedDescription, privacy: .public)")
            // If we're already showing cache, keep it – otherwise show error.
            if case .loaded = self.viewState { return }
            self.viewState = .error("feat.announcements.error.network")
        }
    }

    // MARK: - Read state

    /// `true` when the user has opened this announcement at least
    /// once in the detail view (and we therefore consider it "read").
    /// Cluster sorting puts unread items at the top of each section.
    func isRead(_ announcement: Announcement) -> Bool {
        self.readIds.contains(announcement.id)
    }

    /// Marks an announcement as read – updates in-memory state and
    /// persists to `UserDefaults`. Idempotent; safe to call on every
    /// detail-view open.
    func markAsRead(_ announcement: Announcement) {
        guard self.readIds.contains(announcement.id) == false else { return }
        self.readIds.insert(announcement.id)
        guard let orgId = self.cachedOrgId else { return }
        AnnouncementReadStateStore.persistReadIds(self.readIds, forOrgId: orgId)
    }

    /// Bulk variant of ``markAsRead(_:)``. Marks every passed announcement
    /// as read in a single UserDefaults write – a 100-item bulk costs
    /// one store roundtrip, not 100. Idempotent: items already in
    /// `readIds` are skipped silently.
    /// Stud.IP-side state is **not** modified for announcements (the
    /// JSON:API has no `is-read` attribute on `news`). The local cache
    /// is therefore the single source of truth for the app-side
    /// "unread" badge until a Stud.IP upstream patch lands.
    func bulkMarkAsRead(_ announcements: [Announcement]) {
        let newIds = announcements.lazy.map(\.id).filter { self.readIds.contains($0) == false }
        var didChange = false
        for id in newIds {
            self.readIds.insert(id)
            didChange = true
        }
        guard didChange, let orgId = self.cachedOrgId else { return }
        AnnouncementReadStateStore.persistReadIds(self.readIds, forOrgId: orgId)
    }

    /// Returns every unread announcement currently visible – used by the
    /// edit-mode "Mark all unread" footer button. Honors the
    /// `seminarId`-scoped view: if the view model represents a single
    /// course, only that course's unread items are returned.
    var unreadVisible: [Announcement] {
        guard case let .loaded(items) = self.viewState else { return [] }
        return items.filter { self.isRead($0) == false }
    }

    /// Convenience: count of unread visible items. Drives the
    /// edit-mode footer's "primary enabled" flag and the
    /// "Mark all as read" menu entry.
    var unreadVisibleCount: Int {
        self.unreadVisible.count
    }

    /// Looks the announcements up by ID and runs the bulk mark – used
    /// by the edit-mode footer where the selection lives as a
    /// `Set<String>` on the view.
    func bulkMarkAsRead(ids: Set<String>) {
        guard case let .loaded(items) = self.viewState else { return }
        let picks = items.filter { ids.contains($0.id) }
        self.bulkMarkAsRead(picks)
    }

    /// Convenience for the menu entry: marks every visible-unread
    /// announcement as read in one UserDefaults write.
    func bulkMarkAllUnreadInFilter() {
        self.bulkMarkAsRead(self.unreadVisible)
    }

    // MARK: - Course title resolution

    /// Populates ``courseTitles`` from the local course cache. Best-
    /// effort: a missing repository or fetch error leaves the map
    /// empty, which downgrades to "Veranstaltung"-named clusters in
    /// the list (still functional, just less informative).
    private func refreshCourseTitles(orgId: String) async {
        guard let courseRepository else { return }
        do {
            let courses = try await courseRepository.all(forOrgId: orgId)
            self.courseTitles = Dictionary(uniqueKeysWithValues:
                courses.map { ($0.id, $0.displayTitle) }
            )
        } catch {
            Self.logger.error(
                "Course title load failed: \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    // MARK: - Private helpers

    /// Whether the aggregated sync has not completed once for this org. The
    /// service keeps its errors to itself, so this tells "nothing there"
    /// from "could not be loaded".
    private func hasNeverSynced(orgId: String) async -> Bool {
        guard self.seminarId == nil, let syncOperationRepository else { return false }
        guard let operation = try? await syncOperationRepository.find(orgId: orgId, resource: .news)
        else { return true }
        return operation.lastSuccessAt == nil
    }

    /// Cached announcements that are still valid. Stud.IP keeps handing out
    /// news whose publication end has passed – some of them years ago – so
    /// the list drops them rather than showing them next to current ones.
    private func loadFromCache(
        orgId: String,
        repository: any AnnouncementRepository
    ) async throws -> [Announcement] {
        let cached = if let seminarId {
            try await repository.forSeminar(seminarId, orgId: orgId)
        } else {
            try await repository.all(forOrgId: orgId)
        }
        return cached.filter { $0.isExpired == false }
    }

    // The previous per-view-model `syncFromApi` / `syncSingleCourse` /
    // `syncAggregated` / `pullAnnouncements` / `pullCourseAnnouncements`
    // helpers moved into `StudIpCore/Sync/AnnouncementSyncService` so
    // `HomeCoverViewModel` can share the same aggregation path
    // (otherwise the home widget never sees any news).
}
