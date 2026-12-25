//
//  EventsViewModel.swift
//  App / Features / Events
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  State holder for the event list, with repository and
//  JsonApiClient wiring.
//
//  Load path analogous to AnnouncementsViewModel: active org from
//  SessionStateRepository → cache via repository (`all` or `forCourse`)
//  → API sync via JsonApiClient.paginate(EventResource.self, …) →
//  mapping via Event.from(resource:orgId:courseId:) (sanitizes HTML in
//  `description`) → `repository.upsertAll(...)` → reload from repository.
//

import Foundation
import Observation
import OSLog
import StudIpCore
import StudIpPlatform

/// State of the events list.
enum EventsViewState: Equatable {
    case loading
    case loaded([Event])
    case error(String)

    var isEmpty: Bool {
        if case let .loaded(items) = self { return items.isEmpty }
        return false
    }
}

/// View model for EventsView.
@Observable
@MainActor
final class EventsViewModel {
    // MARK: - State

    var viewState: EventsViewState = .loading

    /// `nil` = all events of the university; `some` = this course only.
    let courseId: String?

    // MARK: - Dependencies

    private let repository: (any EventRepository)?
    private let eventSyncService: EventSyncService?
    private let sessionRepository: (any SessionStateRepository)?
    /// Source of the course colours the widget shows.
    private let courseRepository: (any CourseRepository)?

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "feat.events"
    )

    // MARK: - Inits

    /// Production init with dependency injection.
    init(
        repository: any EventRepository,
        eventSyncService: EventSyncService,
        sessionStateRepository: any SessionStateRepository,
        courseRepository: any CourseRepository,
        courseId: String? = nil
    ) {
        self.repository = repository
        self.eventSyncService = eventSyncService
        self.sessionRepository = sessionStateRepository
        self.courseRepository = courseRepository
        self.courseId = courseId
    }

    /// Preview init for previews. `load` is a no-op.
    init(
        initialState: EventsViewState = .loading,
        courseId: String? = nil
    ) {
        self.viewState = initialState
        self.courseId = courseId
        self.repository = nil
        self.eventSyncService = nil
        self.sessionRepository = nil
        self.courseRepository = nil
    }

    // MARK: - Load path

    func load(force: Bool = false) async {
        guard
            let repository,
            let eventSyncService,
            let sessionRepository
        else {
            return
        }
        // The session this load belongs to; the widget publish below is
        // dropped when the user signs out while the sync runs.
        let epoch = SessionEpoch.shared.current

        guard let orgId = await self.currentOrgId(sessionRepository) else { return }

        // Cache-first: only switch to `.loading` when the cache is
        // empty, so re-opening the tab shows existing events instantly.
        if let cached = try? await loadFromCache(orgId: orgId, repository: repository),
           cached.isEmpty == false {
            self.viewState = .loaded(cached)
        } else {
            self.viewState = .loading
        }

        // Sync runs through the central `EventSyncService`, which
        // aggregates `users/{me}/events` (personal calendar) +
        // `courses/{id}/events` of all enrolled courses, or reads the
        // app-connect calendar route where the institution announces it.
        // Errors are handled best-effort inside the service; here we reload
        // from the cache and ask the service only when that stays empty.
        guard await self.sync(with: eventSyncService, orgId: orgId, force: force) else { return }
        // Keep the home-screen widget and the reminders in step with what
        // the tab now shows.
        await WidgetAppGroupWriter.publishUpcomingEvents(
            orgId: orgId,
            repository: repository,
            courseRepository: self.courseRepository,
            syncedAt: eventSyncService.lastSuccessfulSync(orgId: orgId),
            epoch: epoch
        )
        // Not awaited: the notification centre may never answer, and the list
        // must not wait for it.
        Task { await SessionReminders.refresh(orgId: orgId, repository: repository, epoch: epoch) }

        await self.showSynced(orgId: orgId, repository: repository, eventSyncService: eventSyncService)
    }

    // MARK: - Private helpers

    /// The signed-in org; without one it shows the reason and returns `nil`.
    private func currentOrgId(_ sessionRepository: any SessionStateRepository) async -> String? {
        do {
            if let session = try await sessionRepository.loadCurrentSession() { return session.orgId }
            self.viewState = .error("feat.events.error.no_session")
        } catch {
            Self.logger.error("loadCurrentSession failed: \(error.localizedDescription, privacy: .public)")
            self.viewState = .error("feat.events.error.network")
        }
        return nil
    }

    /// Fetches the events of the course or of the whole account. Returns
    /// `false` when the load ends here.
    private func sync(with service: EventSyncService, orgId: String, force: Bool) async -> Bool {
        guard let courseId else {
            await service.syncAggregated(orgId: orgId, force: force)
            return true
        }
        do {
            try await service.syncSingleCourse(courseId: courseId, orgId: orgId)
            return true
        } catch is CancellationError {
            // The person left; that is no failure to show.
            return false
        } catch {
            Self.logger.error("Events single-course sync failed: \(error.localizedDescription, privacy: .public)")
            self.showErrorUnlessLoaded()
            return false
        }
    }

    /// Shows what the cache holds after the sync.
    private func showSynced(
        orgId: String,
        repository: any EventRepository,
        eventSyncService: EventSyncService
    ) async {
        do {
            let synced = try await loadFromCache(orgId: orgId, repository: repository)
            if synced.isEmpty, self.courseId == nil, await eventSyncService.lastRunFailed(orgId: orgId) {
                self.viewState = .error("feat.events.error.network")
                return
            }
            self.viewState = .loaded(synced)
        } catch {
            Self.logger.error("Events cache reload failed: \(error.localizedDescription, privacy: .public)")
            self.showErrorUnlessLoaded()
        }
    }

    private func showErrorUnlessLoaded() {
        if case .loaded = self.viewState { return }
        self.viewState = .error("feat.events.error.network")
    }

    private func loadFromCache(
        orgId: String,
        repository: any EventRepository
    ) async throws -> [Event] {
        if let courseId {
            try await repository.forCourse(courseId, orgId: orgId)
        } else {
            try await repository.all(forOrgId: orgId)
        }
    }
}

// MARK: - Timeline grouping

// `EventsDaySection` lives in `StudIpCore` so the
// grouping + time-split rules are testable without an iOS host.
