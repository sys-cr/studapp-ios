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

        let orgId: String
        do {
            guard let session = try await sessionRepository.loadCurrentSession() else {
                self.viewState = .error("feat.events.error.no_session")
                return
            }
            orgId = session.orgId
        } catch {
            Self.logger.error("loadCurrentSession failed: \(error.localizedDescription, privacy: .public)")
            self.viewState = .error("feat.events.error.network")
            return
        }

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
        if let courseId {
            do {
                try await eventSyncService.syncSingleCourse(
                    courseId: courseId,
                    orgId: orgId
                )
            } catch is CancellationError {
                // The person left; that is no failure to show.
                return
            } catch {
                Self.logger.error(
                    "Events single-course sync failed: \(error.localizedDescription, privacy: .public)"
                )
                if case .loaded = self.viewState { return }
                self.viewState = .error("feat.events.error.network")
                return
            }
        } else {
            await eventSyncService.syncAggregated(orgId: orgId, force: force)
        }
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

        do {
            let synced = try await loadFromCache(orgId: orgId, repository: repository)
            if synced.isEmpty, self.courseId == nil, await eventSyncService.lastRunFailed(orgId: orgId) {
                self.viewState = .error("feat.events.error.network")
                return
            }
            self.viewState = .loaded(synced)
        } catch {
            Self.logger.error("Events cache reload failed: \(error.localizedDescription, privacy: .public)")
            if case .loaded = self.viewState { return }
            self.viewState = .error("feat.events.error.network")
        }
    }

    // MARK: - Private helpers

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
