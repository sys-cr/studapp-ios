//
//  MainTabBootstrapModel.swift
//  App / Shell
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Owns the per-tab view models of the tab shell and the cold-start
//  orchestration that creates and warms them, plus the notification
//  permission flow of the settings toggle. ``MainTabView`` keeps only
//  navigation and presentation state.
//

import Foundation
import StudIpCore
import StudIpPlatform

@Observable
@MainActor
final class MainTabBootstrapModel {
    var homeVM: HomeCoverViewModel?
    var profileVM: ProfileViewModel?
    var announcementsVM: AnnouncementsViewModel?
    var coursesVM: CoursesViewModel?
    var eventsVM: EventsViewModel?
    var scheduleWeekVM: ScheduleWeekViewModel?
    var calendarSubscribeVM: CalendarSubscribeViewModel?
    var messagesVM: MessagesViewModel?
    /// Feeds the forum widget on the home tab; it asks the server only once the widget shows.
    let homeForumVM: ForumOverviewViewModel

    private let dependencies: AppDependencies

    init(dependencies: AppDependencies) {
        self.dependencies = dependencies
        self.homeForumVM = ForumOverviewViewModel(source: ForumOverviewSource(dependencies: dependencies))
    }

    // MARK: - Cold start

    /// First appearance of the tab shell: loads the session state, creates
    /// the view models, fans out the cold-start sync and stamps the home
    /// visit.
    func coldStart(shell: MainTabShellModel) async {
        let timelineToken = BootTimeline.shared.beginInterval(
            BootPhase.mainTabOnAppear,
            info: "cold_start=\(self.homeVM == nil)"
        )
        defer { BootTimeline.shared.endInterval(timelineToken) }

        await shell.loadSessionState(self.dependencies)
        BootTimeline.shared.event(
            BootPhase.mainTabAvatarLoaded,
            info: "initials=\(shell.avatarInitials.isEmpty ? "empty" : "set") orgId=\(shell.currentOrgId ?? "nil")"
        )
        await self.ensureViewModels(shell: shell)
        BootTimeline.shared.event(
            BootPhase.mainTabVMsEnsured,
            info: "homeVM=\(self.homeVM == nil ? "nil" : "set")"
        )
        // Warm the caches so widgets and details never start empty. The
        // sync calls are idempotent and guarded per session; the full
        // per-course aggregation runs lazily when a tab opens.
        shell.runColdStartFeedSync(self.dependencies)
        if shell.currentOrgId != nil {
            if let coursesVM {
                let courses = Task { await coursesVM.loadCourses() }
                if let homeVM {
                    // The overview reads the cache before the courses arrive.
                    Task {
                        await courses.value
                        await homeVM.reloadCourseCatalogue()
                    }
                    Task { await homeVM.loadFilesAfterSignIn(courses: courses) }
                }
            }
            if let scheduleWeekVM {
                Task { await self.warmSchedule(scheduleWeekVM, shell: shell) }
            }
        }
        try? await self.dependencies.sessionStateRepository
            .updateLastSessionDidShowHomeAt(Date())
    }

    /// Creates missing view models (idempotent). Courses and schedule are
    /// created eagerly so the cold-start refresh can warm their caches
    /// before the tab is first opened.
    func ensureViewModels(shell: MainTabShellModel) async {
        if self.homeVM == nil {
            self.homeVM = MainTabViewModelFactory.makeHome(self.dependencies)
        }
        if self.profileVM == nil {
            let profileVM = MainTabViewModelFactory.makeProfile(self.dependencies)
            self.profileVM = profileVM
            // Early profile sync so the avatar initials are right during
            // start-up, then re-read the session-derived state.
            Task { [weak profileVM, dependencies] in
                guard let profileVM else { return }
                await profileVM.load()
                await shell.loadSessionState(dependencies)
            }
        }
        if self.announcementsVM == nil {
            self.announcementsVM = MainTabViewModelFactory.makeAnnouncements(self.dependencies)
        }
        if self.coursesVM == nil {
            self.coursesVM = MainTabViewModelFactory.makeCourses(self.dependencies)
        }
        if self.scheduleWeekVM == nil {
            self.scheduleWeekVM = MainTabViewModelFactory.makeSchedule(self.dependencies)
        }
    }

    /// Loads the timetable. Right after a sign-in the user id is only known
    /// once the profile has arrived, so this waits for the profile first.
    func warmSchedule(_ schedule: ScheduleWeekViewModel, shell: MainTabShellModel) async {
        if await shell.resolveCurrentUserId(self.dependencies) == nil {
            await self.profileVM?.load()
        }
        if let orgId = shell.currentOrgId,
           let userId = await shell.resolveCurrentUserId(self.dependencies) {
            schedule.bind(orgId: orgId, userId: userId)
        }
        await schedule.refresh()
    }

    // MARK: - Notifications

    /// Settings notifications toggle: enabling runs the OS permission flow for
    /// the local notifications the sync posts. Returns the effective state.
    func setNotificationsEnabled(_ desired: Bool) async -> Bool {
        guard desired else { return false }
        return await self.dependencies.notificationDispatcher.requestAuthorizationIfNeeded()
    }
}
