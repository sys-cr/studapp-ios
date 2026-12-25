//
//  CourseSchedulePlanViewModel.swift
//  App / Features / Courses
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  State holder for the per-course Ablaufplan (full schedule plan).
//
//  Loads every event of a single course from the local cache and
//  refreshes via the shared `EventSyncService`. Mirrors the
//  cache-first-then-sync pattern of ``CourseDetailViewModel``.
//

import Foundation
import Observation
import OSLog
import StudIpCore

/// State of ``CourseSchedulePlanView``.
enum CourseSchedulePlanViewState: Equatable {
    case loading
    case loaded([Event])
    case error(String)
}

/// View model for ``CourseSchedulePlanView``.
@Observable
@MainActor
final class CourseSchedulePlanViewModel {
    var viewState: CourseSchedulePlanViewState = .loading

    let courseId: String

    private let eventRepository: (any EventRepository)?
    private let eventSyncService: EventSyncService?
    private let sessionRepository: (any SessionStateRepository)?

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "feat.courses.schedule_plan"
    )

    /// Production init with dependency injection.
    init(
        courseId: String,
        eventRepository: any EventRepository,
        eventSyncService: EventSyncService,
        sessionStateRepository: any SessionStateRepository
    ) {
        self.courseId = courseId
        self.eventRepository = eventRepository
        self.eventSyncService = eventSyncService
        self.sessionRepository = sessionStateRepository
    }

    /// Preview init. ``load()`` is a no-op.
    init(courseId: String, initialState: CourseSchedulePlanViewState) {
        self.courseId = courseId
        self.viewState = initialState
        self.eventRepository = nil
        self.eventSyncService = nil
        self.sessionRepository = nil
    }

    // MARK: - Load path

    private var activeLoadTask: Task<Void, Never>?

    func load() async {
        if let activeLoadTask {
            await activeLoadTask.value
            return
        }
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performLoad()
        }
        activeLoadTask = task
        await task.value
        activeLoadTask = nil
    }

    private func performLoad() async {
        guard let eventRepository, let sessionRepository else { return }

        guard let orgId = await self.currentOrgId(sessionRepository) else { return }

        // Cache-first: render whatever we have so the user sees the
        // plan immediately on push (post-login eager sync filled the
        // cache in most cases). An empty cache says nothing about the
        // plan until the sync below has answered.
        if let cached = try? await eventRepository.forCourse(self.courseId, orgId: orgId),
           cached.isEmpty == false {
            self.viewState = .loaded(Self.sortAscending(cached))
        }

        await self.refresh(orgId: orgId, eventRepository: eventRepository)
    }

    /// The signed-in org; without one it shows the reason and returns `nil`.
    private func currentOrgId(_ sessionRepository: any SessionStateRepository) async -> String? {
        do {
            if let session = try await sessionRepository.loadCurrentSession() { return session.orgId }
            self.viewState = .error("feat.courses.schedule_plan.error.no_session")
        } catch {
            Self.logger.error(
                "loadCurrentSession failed: \(error.localizedDescription, privacy: .public)"
            )
            self.viewState = .error("feat.courses.schedule_plan.error.network")
        }
        return nil
    }

    /// Refresh via the shared sync service. Best-effort – errors here just
    /// keep the cache snapshot on screen.
    private func refresh(orgId: String, eventRepository: any EventRepository) async {
        guard let eventSyncService else { return }
        do {
            try await eventSyncService.syncSingleCourse(
                courseId: self.courseId,
                orgId: orgId
            )
            let fresh = try await eventRepository.forCourse(self.courseId, orgId: orgId)
            self.viewState = .loaded(Self.sortAscending(fresh))
        } catch is CancellationError {
            return
        } catch {
            Self.logger.debug(
                "schedule-plan sync skipped: \(error.localizedDescription, privacy: .public)"
            )
            if case .loading = self.viewState {
                self.viewState = .error("feat.courses.schedule_plan.error.network")
            }
        }
    }

    /// Sorts ascending by `start`. `nonisolated static` so tests can
    /// drive the rule without a MainActor hop.
    nonisolated static func sortAscending(_ events: [Event]) -> [Event] {
        events.sorted { $0.start < $1.start }
    }
}
