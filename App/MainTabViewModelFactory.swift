// MainTabViewModelFactory.swift
// App
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Constructs the tab-shell view models from ``AppDependencies``. Extracted from
// ``MainTabView`` so the ~90 lines of repository/service wiring live outside the
// shell view – the view keeps lifecycle + presentation, not construction.

import StudIpCore
import StudIpPlatform

@MainActor
enum MainTabViewModelFactory {
    static func makeHome(_ deps: AppDependencies) -> HomeCoverViewModel {
        HomeCoverViewModel(
            eventRepository: deps.eventRepository,
            announcementRepository: deps.announcementRepository,
            announcementSyncService: deps.announcementSyncService,
            // Drives the events widget refresh on cold start +
            // pull-to-refresh – same role the announcement sync
            // service plays for the announcements widget.
            eventSyncService: deps.eventSyncService,
            messageRepository: deps.messageRepository,
            // Drives the "Letzte Nachrichten" widget refresh on
            // cold start + pull-to-refresh.
            messageSyncService: deps.messageSyncService,
            fileRefRepository: deps.fileRefRepository,
            userProfileRepository: deps.userProfileRepository,
            sessionStateRepository: deps.sessionStateRepository,
            // Pass the sync services so the "Latest files" and
            // "Announcements" widgets not only read the cache but
            // also freshen it.
            fileRefSyncService: deps.fileRefSyncService,
            semesterRepository: deps.semesterRepository,
            // Cold-start fallback: when the local semester cache
            // is empty (user has not visited the courses tab),
            // the home VM runs a direct `/semesters` sync via
            // this service so the file sync below can pick a
            // semester ID.
            semesterSyncService: deps.semesterSyncService,
            // Course repo fills the pinned-course title lookup +
            // the pin editor sheet's picker list.
            courseRepository: deps.courseRepository,
            // Drives the lecturer quick-action strip on pinned
            // cards: the home VM uses the factory to
            // hit `/users/<id>/course-memberships` and collect
            // every course where the current user is `dozent`.
            jsonApiClientFactory: deps.jsonApiClientFactory
        )
    }

    static func makeProfile(_ deps: AppDependencies) -> ProfileViewModel {
        ProfileViewModel(
            profileRepository: deps.userProfileRepository,
            jsonApiClientFactory: deps.jsonApiClientFactory,
            sessionStateRepository: deps.sessionStateRepository
        )
    }

    static func makeAnnouncements(_ deps: AppDependencies) -> AnnouncementsViewModel {
        AnnouncementsViewModel(
            repository: deps.announcementRepository,
            syncService: deps.announcementSyncService,
            sessionStateRepository: deps.sessionStateRepository,
            courseRepository: deps.courseRepository,
            syncOperationRepository: deps.syncOperationRepository
        )
    }

    static func makeCourses(_ deps: AppDependencies) -> CoursesViewModel {
        CoursesViewModel(
            courseRepository: deps.courseRepository,
            semesterRepository: deps.semesterRepository,
            jsonApiClientFactory: deps.jsonApiClientFactory,
            sessionStateRepository: deps.sessionStateRepository
        )
    }

    static func makeSchedule(_ deps: AppDependencies) -> ScheduleWeekViewModel {
        ScheduleWeekViewModel(
            scheduleSlotRepository: deps.scheduleSlotRepository,
            courseRepository: deps.courseRepository,
            semesterRepository: deps.semesterRepository,
            scheduleSync: deps.scheduleSyncService,
            // Without a stored profile the server names the user, so "try
            // again" works after the profile failed to load.
            resolveAccount: {
                guard
                    let orgId = await (try? deps.sessionStateRepository.loadCurrentSession())?.orgId,
                    let client = try? await deps.jsonApiClientFactory.make(forOrgId: orgId),
                    let userId = try? await client.currentUserId()
                else { return nil }
                return (orgId, userId)
            }
        )
    }
}
