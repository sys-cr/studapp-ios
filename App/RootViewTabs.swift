//
//  RootViewTabs.swift
//  App
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Lazy-init wrappers for the 6-tab shell. Hangs the per-tab feature
//  views into ``MainTabView`` and owns the per-tab view-model
//  bootstrap (`Task { ... }` on first appearance).
//
//  Why split:
//   - ``RootView`` is the router + scene-phase coordinator; mixing the
//     tab content makes that file harder to read and pushed it over
//     the file-size budget.
//   - Each Tab struct is a pure adapter – repository wiring + lazy VM
//     init + empty placeholder while the bootstrap is in flight. Pure
//     adapters live well in a sibling file so the router stays focused.
//
//  Ownership stays in ``RootView`` (which holds the `@State` VM slots);
//  these structs receive `@Binding` slots so the lazy init writes back
//  into the router's state.
//

import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

// MARK: - Home tab (overview)

/// Lazy wrapper around ``HomeCoverView`` that hangs it into the
/// ``MainTabView`` as the 1st tab. Before the repository VMs
/// (see ``MainTabBootstrapModel/ensureViewModels(shell:)``) are available, the tab shows
/// a neutral background – same convention as ``ScheduleTab`` /
/// ``MessagesTab``. This keeps the bootstrap path lazy + idempotent.
struct HomeTab: View {
    let viewModel: HomeCoverViewModel?
    let avatarInitials: String
    let onSelectTab: (HomeTabTarget) -> Void
    let onSelectMessage: (Message) -> Void
    let onSelectEvent: (Event) -> Void

    /// Where the course pictures on the overview come from.
    var coursePictures: CoursePictureSource?

    /// Mensa descriptor + data source for the optional mensa home widget.
    var mensaProvider: MensaProvider?
    var mensaDataProvider: (any MensaDataProviding)?
    var mensaAccountScope: String = ""

    /// Tap on a pinned-course card on the home cover → courses-tab
    /// jump + push to the course detail.
    var onSelectPinnedCourse: ((String) -> Void)?
    /// Tap on the Upload quick-action on a pinned-course card. The
    /// host (MainTabView) routes directly into the course's files
    /// root folder. Passes both the course id and a (resolved) title
    /// so the host can build a `FilesNavTarget.courseRoot` without
    /// a second lookup.
    var onPinnedCourseUpload: ((_ courseId: String, _ courseTitle: String) -> Void)?
    /// Counter the host increments when the home menu's "Arrange
    /// overview" entry fires. HomeCoverView toggles its edit mode
    /// on each increment.
    var reorderTrigger: Int = 0

    /// Lecturer-broadcast repository – passed through so the
    /// pinned-course Rundmail / announcement quick actions can open
    /// the composer sheet.
    var lecturerCommunicationRepository: (any LecturerCommunicationRepository)?

    /// Active orgId – required by the composer's repository call.
    /// `nil` while the session bootstrap is still resolving.
    var activeOrgId: String?

    /// Builds the single-recipient message composer for a TN-Liste member.
    /// Constructed upstream where the JSON:API/session/user-search deps live.
    /// `nil` in previews → the envelope affordance is hidden.
    var makeContactComposer: ((CourseMember) -> MessageComposerViewModel)?
    var forumModel: ForumOverviewViewModel?
    var onOpenForums: (() -> Void)?
    var onSelectDiscussion: ((ForumDiscussion) -> Void)?
    var onOpenBlubber: (() -> Void)?
    var blubberHasUnread = false

    var body: some View {
        Group {
            if let viewModel {
                HomeCoverView(
                    viewModel: viewModel,
                    avatarInitials: self.avatarInitials,
                    onSelectTab: self.onSelectTab,
                    onSelectMessage: self.onSelectMessage,
                    onSelectEvent: self.onSelectEvent,
                    coursePictures: self.coursePictures,
                    mensaProvider: self.mensaProvider,
                    mensaDataProvider: self.mensaDataProvider,
                    mensaAccountScope: self.mensaAccountScope,
                    onSelectPinnedCourse: self.onSelectPinnedCourse,
                    onPinnedCourseUpload: self.onPinnedCourseUpload,
                    reorderTrigger: self.reorderTrigger,
                    lecturerCommunicationRepository: self.lecturerCommunicationRepository,
                    activeOrgId: self.activeOrgId,
                    makeContactComposer: self.makeContactComposer,
                    forumModel: self.forumModel,
                    onOpenForums: self.onOpenForums,
                    onSelectDiscussion: self.onSelectDiscussion,
                    onOpenBlubber: self.onOpenBlubber,
                    blubberHasUnread: self.blubberHasUnread
                )
                .onAppear {
                    // First moment SwiftUI considers the live
                    // `HomeCoverView` ready to render – comes after
                    // MainTabView committed the body with `homeVM`
                    // non-nil. Distinct from `home.first_render`
                    // (fired inside HomeCoverView.onAppear) because
                    // there's typically a SwiftUI render gap between
                    // body-commit and view-appearance.
                    BootTimeline.shared.eventOnce(BootPhase.mainTabHomeVMReady)
                }
            } else {
                Color(UIColor.systemBackground).ignoresSafeArea()
            }
        }
    }
}

// MARK: - Schedule tab

/// Schedule tab. Hosts ``EventsRootView`` and takes care of the lazy init
/// of ``EventsViewModel`` with production-grade repository wiring.
///
/// News are shown in the home cover as `AnnouncementsWidget`, not in the
/// NavBar. The app-wide announcements
/// sheet remains reachable from the home cover via
/// `MainTabView/handleHomeTap(_:)` with ``HomeTabTarget/announcements``.
struct ScheduleTab: View {
    let dependencies: AppDependencies
    @Binding var eventsVM: EventsViewModel?
    @Binding var scheduleWeekVM: ScheduleWeekViewModel?
    @Binding var calendarSubscribeVM: CalendarSubscribeViewModel?
    /// A session the overview asked to open; the events view consumes it.
    @Binding var pendingEvent: Event?

    /// Active org ID – bound to the ScheduleWeekVM as soon as the tab
    /// open is triggered. `nil` while `loadAvatarInitials()` has not
    /// yet run.
    let currentOrgId: String?

    /// Stud.IP user id of the signed-in account, shared with the shell so
    /// the profile lookup lives in one place.
    let resolveCurrentUserId: () async -> String?

    /// Passed through to ``EventsRootView``: tap on a course title in
    /// the ``EventDetailView`` → open course detail in the **courses
    /// tab** (cross-tab jump, coordinated by
    /// `MainTabView/handleCrossTabCourseJump(_:)`).
    let onSelectCourseFromEvent: (String) -> Void

    /// Counter the header menu increments when the user picks
    /// "Kalender abonnieren".
    let subscribeTrigger: Int
    /// Counter for "Stundenplan als PDF speichern".
    let savePDFTrigger: Int
    /// Counter for "Stundenplan drucken" in the header menu.
    let printTrigger: Int
    /// Counter for "Heute anspringen" in the header menu.
    let jumpTodayTrigger: Int
    /// Shared state behind the header menu's "show past events" entry.
    let showPast: Binding<Bool>
    /// Counter for "Termine exportieren" in the header menu.
    let exportTrigger: Int

    var body: some View {
        Group {
            if let eventsVM {
                EventsRootView(
                    viewModel: eventsVM,
                    scheduleWeek: self.scheduleWeekVM.map { Self.embedding(for: $0) },
                    calendarSubscribe: self.calendarSubscribeVM.map { Self.embedding(for: $0) },
                    currentOrgId: self.currentOrgId,
                    pendingEvent: self.$pendingEvent,
                    onSelectCourseFromEvent: self.onSelectCourseFromEvent,
                    subscribeTrigger: self.subscribeTrigger,
                    savePDFTrigger: self.savePDFTrigger,
                    printTrigger: self.printTrigger,
                    jumpTodayTrigger: self.jumpTodayTrigger,
                    showPastBinding: self.showPast,
                    exportTrigger: self.exportTrigger
                )
            } else {
                Color(UIColor.systemBackground).ignoresSafeArea()
            }
        }
        .task {
            if self.eventsVM == nil {
                self.eventsVM = EventsViewModel(
                    repository: self.dependencies.eventRepository,
                    eventSyncService: self.dependencies.eventSyncService,
                    sessionStateRepository: self.dependencies.sessionStateRepository,
                    courseRepository: self.dependencies.courseRepository
                )
            }
            if self.scheduleWeekVM == nil {
                self.scheduleWeekVM = MainTabViewModelFactory.makeSchedule(self.dependencies)
            }
            if self.calendarSubscribeVM == nil {
                let factory = self.dependencies.jsonApiClientFactory
                self.calendarSubscribeVM = CalendarSubscribeViewModel(
                    icalKeyStore: self.dependencies.icalKeyStore,
                    sessionStateRepository: self.dependencies.sessionStateRepository,
                    fetchSubscription: { orgId in
                        guard let client = try? await factory.make(forOrgId: orgId) else { return .unavailable }
                        return await client.icalKeyAnswer()
                    },
                    resetKey: { orgId in
                        guard let client = try? await factory.make(forOrgId: orgId) else { return false }
                        do {
                            try await client.resetIcalKey()
                            return true
                        } catch {
                            return false
                        }
                    }
                )
            }
            // Pull the org / user binding – the schedule endpoint needs both.
            if let orgId = currentOrgId, let userId = await self.resolveCurrentUserId() {
                self.scheduleWeekVM?.bind(orgId: orgId, userId: userId)
            }
        }
    }

    private static func embedding(for viewModel: ScheduleWeekViewModel) -> ScheduleWeekEmbedding {
        ScheduleWeekEmbedding(
            refresh: { await viewModel.refresh() },
            makeScene: { onSelectCourse, pendingOutput in
                AnyView(ScheduleScene(
                    viewModel: viewModel,
                    onSelectCourse: onSelectCourse,
                    pendingOutput: pendingOutput
                ))
            }
        )
    }

    private static func embedding(for viewModel: CalendarSubscribeViewModel) -> CalendarSubscribeEmbedding {
        CalendarSubscribeEmbedding(
            bind: { orgId in await viewModel.bind(orgId: orgId) },
            makeSheet: { onClose in
                AnyView(CalendarSubscribeSheet(viewModel: viewModel, onClose: onClose))
            }
        )
    }
}

// MARK: - Messages tab

/// Lazy-init wrapper for the inbox. Pattern analogous to ``ScheduleTab``
/// – the VM is built once on first tab display; before that an empty
/// background is shown so the app does not wait during bootstrap for
/// repository calls the user never sees.
struct MessagesTab: View {
    let dependencies: AppDependencies
    @Binding var messagesVM: MessagesViewModel?
    /// Cross-tab hook: the home cover "Latest messages" widget can push
    /// a message directly into the detail view. RootView holds the
    /// state, MessagesRootView consumes the binding.
    @Binding var selectedMessage: Message?

    /// Message to push once the inbox stack is on screen (cross-tab jump).
    @Binding var pendingMessage: Message?

    /// Multi-select mode toggle – driven by the action menu's
    /// "Select" entry on `MainTabView`. Inbox owns the per-row
    /// selection state; the binding only carries the on/off bit.
    @Binding var editMode: Bool

    /// Counter that increments every time the user picks "Mark all
    /// as read" from the action menu. `MessagesRootView`
    /// observes this counter via `.onChange` and triggers the bulk
    /// path on its view-model.
    let markAllReadTrigger: Int

    /// Counter that increments when the user picks "Write new message"
    /// from the action menu.
    let composeTrigger: Int

    var body: some View {
        Group {
            if let messagesVM {
                MessagesRootView(
                    viewModel: messagesVM,
                    selectedMessage: self.$selectedMessage,
                    editMode: self.$editMode,
                    markAllReadTrigger: self.markAllReadTrigger,
                    composeTrigger: self.composeTrigger,
                    composerFactory: { intent in
                        switch intent {
                        case .new:
                            MessageComposerViewModel(
                                factory: self.dependencies.jsonApiClientFactory,
                                sessionRepository: self.dependencies.sessionStateRepository,
                                userSearchRepository: self.dependencies.userSearchRepository
                            )
                        case let .reply(ctx):
                            MessageComposerViewModel(
                                factory: self.dependencies.jsonApiClientFactory,
                                sessionRepository: self.dependencies.sessionStateRepository,
                                userSearchRepository: self.dependencies.userSearchRepository,
                                replyContext: ctx
                            )
                        case let .forward(ctx):
                            MessageComposerViewModel(
                                factory: self.dependencies.jsonApiClientFactory,
                                sessionRepository: self.dependencies.sessionStateRepository,
                                userSearchRepository: self.dependencies.userSearchRepository,
                                forwardContext: ctx
                            )
                        }
                    }
                )
                // Runs after the stack has appeared, so the push lands on
                // a mounted navigation destination.
                .task(id: self.pendingMessage?.id) {
                    guard let message = self.pendingMessage else { return }
                    self.pendingMessage = nil
                    self.selectedMessage = message
                }
            } else {
                Color(UIColor.systemBackground).ignoresSafeArea()
            }
        }
        .task {
            if self.messagesVM == nil {
                self.messagesVM = MessagesViewModel(
                    repository: self.dependencies.messageRepository,
                    jsonApiClientFactory: self.dependencies.jsonApiClientFactory,
                    sessionStateRepository: self.dependencies.sessionStateRepository,
                    // Shared aggregation path – same one the home
                    // cover widget uses.
                    messageSyncService: self.dependencies.messageSyncService,
                    userProfileRepository: self.dependencies.userProfileRepository
                )
            }
        }
    }
}
