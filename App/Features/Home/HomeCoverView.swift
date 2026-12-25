// HomeCoverView.swift
// App / Features / Home
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Overview view.
// The overview is the **first tab** in the ``MainTabView`` (see
// ``HomeTab``). The TabBar sits natively at the bottom directly on the
// Home page.
// Layout:
// - Top bar: app logo (left) + title "Home" (center) + avatar bubble
// (right -> Settings tab)
// - Vertical widget stacking, gap = `Spacing.l`
// - Padding: `Spacing.s` top, `Spacing.l` horizontal, `Spacing.xxl` bottom
// - Background: `StudAppColor.background` (Light: `#FFFFFF`, Dark: `#3C454E`)
// - Default widget order:
// 1. TodayWidget
// 2. AnnouncementsWidget
// 3. CurrentCourseWidget
// 4. RecentFilesWidget
// Tap behavior:
// - Tap on widget card -> tab switch via `onSelectTab` closure
// or sheet presentation (announcements / recent files overview
// see ``MainTabView/handleHomeTap(_:)``)
// - Avatar bubble -> Settings tab

import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

struct HomeCoverView: View {
    @Bindable var viewModel: HomeCoverViewModel

    /// Avatar initials for the top bar (fallback to org `shortTitle`).
    let avatarInitials: String

    /// Called when the user wants to select a tab (widget card tap).
    /// Caller (RootView) switches `selectedTab`.
    let onSelectTab: (HomeTabTarget) -> Void

    /// Tap on a message row in the widget. Caller switches
    /// to the messages tab and pushes the detail view.
    var onSelectMessage: ((Message) -> Void)?

    /// Tap on a session in the schedule widget. Caller switches to the
    /// schedule tab and opens that session.
    var onSelectEvent: ((Event) -> Void)?

    /// Where course pictures come from. `nil` in previews: monograms only.
    var coursePictures: CoursePictureSource?

    /// Mensa descriptor of the current org (from the session snapshot).
    /// `nil` / not presentable → the mensa widget renders nothing.
    var mensaProvider: MensaProvider?

    /// Live OpenMensa data source for the mensa widget. `nil` in previews.
    var mensaDataProvider: (any MensaDataProviding)?

    /// Scope key for the favourite canteen (per account / org).
    var mensaAccountScope: String = ""

    /// Pinned course IDs surfaced in the ``PinnedCoursesWidget``.
    /// Available for every role, stored in ``PinnedCoursesRepository``.
    /// Sourced at render time so the
    /// editor sheet's pin / unpin propagates without an explicit
    /// refresh signal.
    @State private var pinnedCourses: [String] = PinnedCoursesRepository.shared.pinned()

    /// Layout filter – which widget slots are visible. Read once at
    /// render time; mutations in the "Add widget" sheet
    /// trigger a re-render via the `.onAppear` reload path below.
    @State private var visibleSlots: Set<HomeWidgetSlot> = HomeLayoutRepository.shared.visibleSlots()

    /// User-chosen render order. Drag-and-drop reorder mutates this
    /// list. Read on appearance; written back via
    /// `setSlotOrder(_:)` on every successful drop.
    @State private var slotOrder: [HomeWidgetSlot] = HomeLayoutRepository.shared.slotOrder()

    // Drag-and-drop state went away with the `.draggable` /
    // `.dropDestination` removal; `List.onMove` carries the entire
    // gesture lifecycle and renders its own insertion bar.

    /// Reorder edit-mode toggle. Activated by the home action-menu's
    /// "Arrange overview" entry. While `true`, widget Buttons inside
    /// each card are disabled and a drag handle takes over the
    /// hit-target – SwiftUI cannot start a drag on a view whose tap
    /// target already belongs to a Button (`.draggable` is "eaten" by
    /// the button-style recogniser), so an explicit edit-mode
    /// surface is necessary for reliable reorder.
    @State private var isReorderingWidgets: Bool = false

    /// Tap on a pinned-course card → switch to courses tab and push
    /// the course detail.
    var onSelectPinnedCourse: ((String) -> Void)?

    /// Tap on the pinned-course upload-quick-action. Caller routes
    /// directly into the course's files root.
    ///
    /// Signature carries both the course id and its (resolved) title
    /// so the host can construct a `FilesNavTarget.courseRoot` without
    /// having to look the title up again.
    var onPinnedCourseUpload: ((_ courseId: String, _ courseTitle: String) -> Void)?

    /// Counter that the host (`MainTabView`) increments when the
    /// action-menu's "Arrange overview" entry fires. HomeCoverView
    /// observes the counter and toggles `isReorderingWidgets`
    /// accordingly so the menu can be the single source of truth for
    /// entering the reorder mode.
    var reorderTrigger: Int = 0

    /// Active lecturer composer (Rundmail / announcement). `nil` =
    /// closed. Set by the pinned-course quick-action handlers.
    @State private var lecturerComposerVM: LecturerComposerViewModel?

    /// Active participant-roster view (TN-Liste, lecturer read). `nil` = closed.
    @State private var participantsVM: ParticipantListViewModel?

    /// Active single-recipient message composer launched from the TN-Liste
    /// envelope affordance. `nil` = closed.
    @State private var contactComposerVM: MessageComposerViewModel?

    /// Course title cache for the lecturer composer launches.
    /// Updated whenever the host hands us new pinned-course titles
    /// – the composer needs the title at construction time.
    var lecturerCommunicationRepository: (any LecturerCommunicationRepository)?

    /// OrgId of the active session – required for the composer's
    /// repository call. `nil` in previews. Provided by the host
    /// (``MainTabView``) via the `\.studAppMainToolbar` style
    /// already used for other contextual wiring.
    var activeOrgId: String?

    /// Factory for the single-recipient message composer launched from the
    /// participant-list envelope button. Built upstream (``MainTabView``) where the JSON:API
    /// factory + session + user-search deps live, so this view stays free of
    /// platform imports. `nil` in previews → envelope affordance hidden.
    var makeContactComposer: ((CourseMember) -> MessageComposerViewModel)?
    /// The forums of all current courses; `nil` hides the widget (the app cannot read them here).
    var forumModel: ForumOverviewViewModel?
    /// Opens the forums of all current courses.
    var onOpenForums: (() -> Void)?
    /// Opens one discussion.
    var onSelectDiscussion: ((ForumDiscussion) -> Void)?
    /// Opens the Blubber chats; `nil` hides the widget (institution without Blubber).
    var onOpenBlubber: (() -> Void)?
    /// Local marker: at least one stored chat holds unread messages.
    var blubberHasUnread = false

    /// Post-send confirmation toast for the lecturer composer. Set
    /// from the composer's onClose path; auto-clears after a few
    /// seconds via `.task`.
    @State private var composerConfirmation: ComposerConfirmation?

    @Environment(\.studAppPrefersReducedMotion) private var reduceMotion

    var body: some View {
        Group {
            if self.isReorderingWidgets {
                // The reorder edit-mode bar lives *inside* the
                // conditional branch (attached only to the List, not
                // to the outer Group) so it doesn't reparent itself
                // under the hosting controller every time
                // `isReorderingWidgets` flips. Attaching the inset to
                // the Group caused UIKit to log
                // "_UIReparentingView added to UIHostingController"
                // because both the Group's body and the inset's
                // content swapped simultaneously.
                self.reorderingList
                    .safeAreaInset(edge: .bottom) {
                        self.reorderEditModeBar
                    }
            } else {
                self.displayScroll
                    // Room below the last card, so it can scroll clear of the
                    // soft edge the floating tab bar draws over content.
                    .contentMargins(.bottom, Spacing.xxxl, for: .scrollContent)
            }
        }
        // The trailing slot of the home nav-bar
        // carries the contextual action menu (add widget /
        // edit quick access / settings) instead of the
        // avatar bubble. MainTabView injects the menu through
        // `\.studAppMainToolbar`; `studAppMainNavBar(...)` reads it.
        .studAppMainNavBar(title: "home.title")
        // Toggle reorder mode whenever the action-menu fires its
        // counter. We do not bind the menu directly to a `Bool`
        // counter increments survive idempotent "menu re-tap"
        // gestures and stay decoupled from the host's other state.
        .onChange(of: self.reorderTrigger) { _, _ in
            self.isReorderingWidgets.toggle()
        }
        // Lecturer composer host (Rundmail + announcement). Opens
        // when the pinned-course lecturer quick-action fires.
        .sheet(item: self.$lecturerComposerVM) { vm in
            LecturerComposerView(viewModel: vm, onClose: { self.handleLecturerComposerClose(vm) })
        }
        // Participant roster host (TN-Liste, lecturer read + CSV export +
        // per-person message). The envelope affordance shows only when the message
        // composer can be wired (factory present).
        .sheet(item: self.$participantsVM) { vm in
            ParticipantListView(
                viewModel: vm,
                onClose: { self.participantsVM = nil },
                onMessageMember: self.memberMessageHandler
            )
        }
        // Single-recipient message composer launched from the TN-Liste.
        .sheet(item: self.$contactComposerVM) { vm in
            MessageComposerView(viewModel: vm, onClose: { self.contactComposerVM = nil })
        }
        // Auto-dismissing confirmation toast for the lecturer
        // composer. ~3 s on screen, then clears itself.
        .overlay(alignment: .bottom) {
            self.composerConfirmationOverlay
        }
        .task { await self.viewModel.load() }
        // Pull-to-refresh: forces a full re-sync of events,
        // announcements, files and messages by dropping the per-
        // session sync guard. The user can therefore always trigger
        // a fresh server pull from the home cover, not only from
        // inside the tabs.
        // Suppressed while the user is reordering widgets – pull-
        // down and the `.draggable` lift gesture both run through
        // UIKit's drag-session machinery, which reparents views
        // under the hood. Having both gestures live on the same
        // `ScrollView` makes UIKit log the
        // "_UIReparentingView added to UIHostingController" warning
        // and can race the drag preview off-screen. Refresh during
        // reorder is pointless anyway (the user is editing the
        // layout, not waiting for data), so the modifier is
        // attached conditionally via the `if` view-builder branch.
        .modifier(HomeCoverRefreshable(
            isEnabled: !self.isReorderingWidgets,
            refresh: { await self.viewModel.refresh() }
        ))
        // Reload on every tab switch so the `RecentFilesWidget` immediately
        // reflects the fresh `lastOpenedAt` stamp from
        // ``FileDownloadService.touchOpened`` – without app restart.
        // `load` is cache-first; the server sync runs once per
        // session per kind (events, announcements, files) so a tab
        // switch is cheap.
        .onAppear {
            // One-shot launch milestone: the cold-start journey is
            // "done" the moment Home is on screen. Every subsequent
            // appearance (tab switch, sheet dismiss) is a no-op.
            BootTimeline.shared.eventOnce(BootPhase.homeFirstRender)

            // Initial `viewModel.load()` is wired via `.task` above –
            // intentionally NOT re-fired here. The previous version
            // called both `.task` *and* `.onAppear { load() }`, which
            // on cold-start raced two concurrent `load()` calls
            // through the MainActor; with sequential awaits in
            // `load()` they slipped past the per-VM `syncedSemesters`
            // guard and triggered the file-ref sync twice. Subsequent
            // tab returns to Home are handled by
            // `MainTabView.onChange(of: selectedTab)`.
            //
            // Re-read layout + pin set on every appearance so changes
            // made in the "Add widget" / "Pin courses" sheets show up
            // immediately when the sheet dismisses.
            self.visibleSlots = HomeLayoutRepository.shared.visibleSlots()
            self.slotOrder = HomeLayoutRepository.shared.slotOrder()
            self.pinnedCourses = PinnedCoursesRepository.shared.pinned()
        }
        // Layout changes from the "Add widget" / reset sheet
        // (presented by MainTabView, not HomeCoverView) don't trigger
        // `.onAppear` because the home view stays in the view tree.
        // Observe the layout repository's change notification so the
        // edit becomes visible the moment the user dismisses the sheet.
        .onReceive(NotificationCenter.default.publisher(
            for: HomeLayoutRepository.didChangeNotification
        )) { _ in
            self.visibleSlots = HomeLayoutRepository.shared.visibleSlots()
            self.slotOrder = HomeLayoutRepository.shared.slotOrder()
        }
        // Pin / unpin from the lecturer-actions sheet or the course-
        // detail view writes to the singleton repository. Without an
        // observer the pinned strip on Home would stay stale until
        // the next `.onAppear`, i.e. only after a tab switch.
        .onReceive(NotificationCenter.default.publisher(
            for: PinnedCoursesRepository.didChangeNotification
        )) { _ in
            self.pinnedCourses = PinnedCoursesRepository.shared.pinned()
        }

        // MARK: - as-read (single or bulk) inside the Announcements tab

        // writes to `UserDefaults` via `AnnouncementsViewModel`. Without
        // an observer the home cover's unread counter would stay stale
        // until the user leaves and re-enters the Home tab – felt buggy
        // because pull-to-refresh on Home wouldn't fix it either (the
        // network sync had nothing new to bring).
        .onReceive(NotificationCenter.default.publisher(
            for: AnnouncementReadStateStore.readStateDidChangeNotification
        )) { _ in
            _Concurrency.Task { await self.viewModel.refreshAnnouncementReadStateFromCache() }
        }
    }

    // MARK: - Presented content (extracted from `body` to keep it flat)

    /// On lecturer-composer close: stage the confirmation toast on a
    /// successful send, then dismiss the sheet.
    private func handleLecturerComposerClose(_ vm: LecturerComposerViewModel) {
        if case let .sentSuccess(count) = vm.sendState {
            self.composerConfirmation = ComposerConfirmation(
                mode: vm.mode,
                recipientCount: count
            )
        }
        self.lecturerComposerVM = nil
    }

    /// Auto-dismissing confirmation toast for the lecturer composer.
    /// ~3 s on screen, then clears itself.
    @ViewBuilder
    private var composerConfirmationOverlay: some View {
        if let confirmation = self.composerConfirmation {
            ComposerConfirmationToast(confirmation: confirmation)
                .padding(.horizontal, Spacing.l)
                .padding(.bottom, Spacing.s)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .task {
                    try? await Task.sleep(nanoseconds: 3_000_000_000)
                    withAnimation(self.reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                        self.composerConfirmation = nil
                    }
                }
        }
    }

    // MARK: - Slot rendering

    /// Slots in the order the user has chosen, filtered down to the
    /// ones the layout filter shows. The current dragging slot stays
    /// in the list so it keeps the placeholder space – its opacity
    /// is faded in the loop above.
    private var renderedSlots: [HomeWidgetSlot] {
        self.slotOrder.filter { slot in
            guard self.visibleSlots.contains(slot) else { return false }
            // Drop slots whose widget renders nothing (`profile`; the
            // current course before any course is known). Without this
            // guard they leave empty stack gaps.
            if slot == .profile || (slot == .recentCourses && self.viewModel.state.currentCourse == nil) {
                return false
            }
            // A stored "on" for the mensa of an institution without one
            // (registry feature or `links.mensa` missing) stays harmless:
            // no gap, no empty row in the reorder list.
            if slot == .mensa, self.mensaProvider?.isPresentable != true {
                return false
            }
            if slot == .forum, self.forumModel == nil {
                return false
            }
            return true
        }
    }

    /// Resting display: the widget blocks in a scroll view. A plain
    /// stack, not a lazy one: the handful of blocks is always laid out
    /// whole, so text pushed below the fold at large sizes still exists
    /// and keeps its size.
    private var displayScroll: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                ForEach(self.renderedSlots, id: \.self) { slot in
                    self.widget(for: slot)
                }
            }
            .padding(.horizontal, Spacing.l)
            .padding(.top, Spacing.s)
            .padding(.bottom, Spacing.xxl)
        }
    }

    /// Edit-mode: `List` with `.onMove`. The list is permanently in
    /// `EditMode.active` while the user is reordering – that gives
    /// every row the system drag-handle on the trailing edge and the
    /// system-provided insertion bar between rows while a row is
    /// dragged. Far more reliable than a hand-rolled
    /// `.draggable`/`.dropDestination` pair on a LazyVStack: the
    /// system places the dragged row in the gap, not on a neighbour,
    /// and the user sees exactly where it will land.
    private var reorderingList: some View {
        List {
            ForEach(self.renderedSlots, id: \.self) { slot in
                self.reorderRow(for: slot)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(
                        top: Spacing.xs,
                        leading: Spacing.l,
                        bottom: Spacing.xs,
                        trailing: Spacing.l
                    ))
            }
            .onMove(perform: self.move(from:to:))
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        // Force the system into edit mode so the handle icon and the
        // insertion-feedback both render without the user having to
        // long-press first.
        .environment(\.editMode, .constant(.active))
    }

    /// Display-shape for a row inside the reorder list. Dashed chrome
    /// in the app's visual language; the drag handle sits in the system
    /// trailing slot rendered by `EditMode.active` rather than as a
    /// leading icon.
    private func reorderRow(for slot: HomeWidgetSlot) -> some View {
        self.widget(for: slot)
            .allowsHitTesting(false) // inner buttons mustn't fire while reordering
            .frame(maxWidth: .infinity)
            .padding(Spacing.s)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        StudAppColor.brand.opacity(0.5),
                        style: StrokeStyle(lineWidth: 1, dash: [4, 3])
                    )
            )
            .accessibilityLabel(Text(slot.titleKey))
            .accessibilityValue(Text("feat.home.reorder.draggable.a11y_value"))
    }

    /// `.onMove` handler. Reorders the **visible** slots, recomposes
    /// the full order (prepending the moved subset, appending the
    /// hidden slots that aren't part of the visible set), and writes
    /// through `HomeLayoutRepository.setSlotOrder`. Read the persisted result back so
    /// the local state stays in sync with the canonical truth.
    private func move(from source: IndexSet, to destination: Int) {
        var newRendered = self.renderedSlots
        newRendered.move(fromOffsets: source, toOffset: destination)
        let hidden = self.slotOrder.filter { !newRendered.contains($0) }
        let composed = newRendered + hidden
        HomeLayoutRepository.shared.setSlotOrder(composed)
        self.slotOrder = HomeLayoutRepository.shared.slotOrder()
    }

    /// Bottom bar shown while the user is rearranging widgets. One
    /// "Fertig"-button plus a one-line hint.
    private var reorderEditModeBar: some View {
        VStack(spacing: Spacing.xs) {
            Text("feat.home.reorder.hint")
                .font(StudAppFont.footnote)
                .foregroundStyle(StudAppColor.textSecondary)
            Button {
                self.isReorderingWidgets = false
            } label: {
                Text("feat.home.reorder.done")
                    .font(StudAppFont.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: HitTarget.minimum)
                    .background(StudAppColor.brand, in: RoundedRectangle(cornerRadius: Radius.button))
            }
            .accessibilityLabel(Text("feat.home.reorder.done"))
        }
        .padding(.horizontal, Spacing.l)
        .padding(.vertical, Spacing.s)
        .studAppMaterialBackground(.thin)
    }

    /// Widget factory. Switch on slot type → renders the matching
    /// SwiftUI subtree; the `ForEach` id (`\.self`) keeps each
    /// block's identity stable.
    @ViewBuilder
    private func widget(for slot: HomeWidgetSlot) -> some View {
        switch slot {
        case .pinnedCourses: self.pinnedCoursesWidget
        case .today: self.todayWidget
        case .announcements: self.announcementsWidget
        case .recentMessages: self.recentMessagesWidget
        case .recentCourses: self.recentCoursesWidget
        case .recentFiles: self.recentFilesWidget
        case .mensa: self.mensaWidget
        case .blubber: self.blubberWidget
        case .forum: self.forumWidget
        case .profile:
            // Profile card lives in Settings – currently no separate
            // home-cover widget, but the slot is reserved so the user
            // can keep their "include profile shortcut here" toggle
            // from previous releases.
            EmptyView()
        }
    }

    /// Entry tile. It never fetches: the "something new" marker comes from
    /// what the chats already stored locally, and it stays a marker rather
    /// than a number so no background polling is needed.
    @ViewBuilder
    private var blubberWidget: some View {
        if let onOpenBlubber {
            // A destination, so a tile: the dot says "something new" without
            // a count, since the tile never fetches on its own.
            // Headed like every other block on the cover; the whole block opens the chats.
            Button(action: onOpenBlubber) {
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    StudAppSectionHeader("feat.blubber.widget.heading", showsChevron: true)
                    StudAppTargetTile(
                        title: "feat.blubber.widget.title",
                        detail: self.blubberHasUnread ? "feat.blubber.widget.unread" : "feat.blubber.widget.body",
                        symbol: .studApp(.blubber),
                        marker: self.blubberHasUnread
                    )
                }
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home.widget.blubber")
        }
    }

    @ViewBuilder
    private var forumWidget: some View {
        if let forumModel {
            ForumHomeWidget(
                viewModel: forumModel,
                refreshCount: self.viewModel.refreshCount,
                onOpenForums: { self.onOpenForums?() },
                onSelectDiscussion: { self.onSelectDiscussion?($0) }
            )
        }
    }

    @ViewBuilder
    private var mensaWidget: some View {
        if let provider = self.mensaProvider, provider.isPresentable, let dataProvider = self.mensaDataProvider {
            MensaWidget(
                provider: provider,
                dataProvider: dataProvider,
                accountScope: self.mensaAccountScope,
                refreshCount: self.viewModel.refreshCount
            )
            // Rebuild the carousel when the canteen list changes (a background
            // org-snapshot refresh added locations); its `@State` model is
            // seeded from the ids at init and would otherwise keep the old set.
            .id(provider.canteenIds)
        }
    }

    private var pinnedCoursesWidget: some View {
        PinnedCoursesWidget(
            pinnedCourseIds: self.pinnedCourses,
            courseTitleResolver: { id in
                self.viewModel.state.pinnedCourseTitles[id]
            },
            colorGroups: self.viewModel.state.courseColorGroups,
            lecturerCourseIds: self.viewModel.state.lecturerCourseIds,
            onSelectCourse: { id in self.onSelectPinnedCourse?(id) },
            onUploadAction: { id in
                // Title for the FilesNavTarget – the resolver may
                // miss while the courses VM is still hydrating;
                // fall back to the id so the user still gets a
                // tappable destination (the folder tree will
                // overwrite the inline title once the metadata
                // catches up).
                let title = self.viewModel.state.pinnedCourseTitles[id] ?? id
                self.onPinnedCourseUpload?(id, title)
            },
            // Rundmail – opens the lecturer composer.
            onMassMailAction: { id in
                self.presentLecturerComposer(courseId: id, mode: .massMail)
            },
            // Announcement composer.
            onAnnounceAction: { id in
                self.presentLecturerComposer(courseId: id, mode: .announcement)
            },
            // TN-Liste – read-only roster + CSV export. Opens the
            // dedicated participants view; falls back to the course detail
            // only when the repository is not wired (preview / cold start).
            onParticipantsAction: { id in
                self.presentParticipantList(courseId: id)
            }
        )
    }

    private var todayWidget: some View {
        TodayWidget(
            events: self.viewModel.state.todayEvents,
            colorGroups: self.viewModel.state.courseColorGroups,
            onTap: { self.onSelectTab(.termine) },
            onSelectEvent: { event in self.onSelectEvent?(event) }
        )
    }

    private var announcementsWidget: some View {
        AnnouncementsWidget(
            items: self.viewModel.state.topAnnouncements,
            totalUnreadCount: self.viewModel.state.totalUnreadAnnouncementsCount,
            onTap: { self.onSelectTab(.announcements) }
        )
    }

    private var recentMessagesWidget: some View {
        RecentMessagesWidget(
            messages: self.viewModel.state.topUnreadMessages,
            totalUnreadCount: self.viewModel.state.totalUnreadMessagesCount,
            onTap: { self.onSelectTab(.nachrichten) },
            onSelectMessage: { msg in self.onSelectMessage?(msg) }
        )
    }

    @ViewBuilder
    private var recentCoursesWidget: some View {
        if let currentCourse = viewModel.state.currentCourse {
            CurrentCourseWidget(
                course: currentCourse,
                pictures: self.coursePictures,
                onTap: { self.onSelectTab(.kurse) }
            )
        }
    }

    private var recentFilesWidget: some View {
        RecentFilesWidget(
            files: self.viewModel.state.recentFiles,
            isLoading: self.viewModel.state.isLoadingFiles,
            onTap: { self.onSelectTab(.recentFilesOverview) }
        )
    }

    // MARK: - Lecturer composer presentation

    /// Opens the lecturer composer sheet.
    /// Title resolution is best-effort – the composer falls back to
    /// the course id if the title cache is empty, so the user still
    /// gets a working sheet.
    private func presentLecturerComposer(
        courseId: String,
        mode: LecturerComposerViewModel.Mode
    ) {
        guard
            let repository = self.lecturerCommunicationRepository,
            let orgId = self.activeOrgId
        else {
            // Repository not wired (preview / cold-start edge): fall back
            // to the course detail rather than a half-functional composer.
            self.onSelectPinnedCourse?(courseId)
            return
        }
        let title = self.viewModel.state.pinnedCourseTitles[courseId] ?? courseId
        self.lecturerComposerVM = LecturerComposerViewModel(
            mode: mode,
            courseId: courseId,
            courseTitle: title,
            orgId: orgId,
            repository: repository
        )
    }

    /// Opens the participant roster (TN-Liste). Falls
    /// back to the course detail when the repository / org is not wired.
    private func presentParticipantList(courseId: String) {
        guard
            let repository = self.lecturerCommunicationRepository,
            let orgId = self.activeOrgId
        else {
            self.onSelectPinnedCourse?(courseId)
            return
        }
        let title = self.viewModel.state.pinnedCourseTitles[courseId] ?? courseId
        self.participantsVM = ParticipantListViewModel(
            courseId: courseId,
            courseTitle: title,
            orgId: orgId,
            repository: repository
        )
    }

    /// The per-row envelope handler, or `nil` when no composer factory is wired
    /// (previews) so the affordance hides. A closure literal (not an unapplied
    /// method reference) keeps actor-isolation inference simple.
    private var memberMessageHandler: ((CourseMember) -> Void)? {
        guard self.makeContactComposer != nil else { return nil }
        return { member in self.handleMessageMember(member) }
    }

    /// Opens a single-recipient message composer for one roster member.
    /// Used by the participant-list envelope button.
    private func handleMessageMember(_ member: CourseMember) {
        self.contactComposerVM = self.makeContactComposer?(member)
    }
}

/// Post-send confirmation surface for the lecturer composer. The
/// host stages this for ~3 s so the user sees a recipient-count
/// summary without an extra confirmation tap.
struct ComposerConfirmation: Identifiable, Equatable {
    let id = UUID()
    let mode: LecturerComposerViewModel.Mode
    let recipientCount: Int
}

/// Compact bottom-toast with a checkmark + mode-specific
/// confirmation copy ("Rundmail sent to N participants" or
/// "Announcement published"). 3-channel signal: icon +
/// background tint + text – color is never the only cue.
private struct ComposerConfirmationToast: View {
    let confirmation: ComposerConfirmation

    var body: some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: "checkmark.circle.fill")
                .studAppSymbolFont(size: 18, weight: .semibold, relativeTo: .body)
                .foregroundStyle(StudAppColor.success)
                .accessibilityHidden(true)
            Text(self.message)
                .font(StudAppFont.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Spacing.m)
        .padding(.vertical, Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .studAppMaterialBackground(.thin, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(StudAppColor.success.opacity(0.35), lineWidth: 0.5)
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }

    private var message: LocalizedStringKey {
        switch self.confirmation.mode {
        case .massMail:
            "feat.courses.lecturer_composer.toast.massmail \(self.confirmation.recipientCount)"
        case .announcement:
            "feat.courses.lecturer_composer.toast.announce"
        case .editAnnouncement:
            "feat.courses.lecturer_composer.edit.success"
        }
    }
}

// MARK: - HomeTabTarget

/// Tab target for widget tap. `announcements` and `recentFilesOverview`
/// are virtual slots – the caller (RootView) opens a sheet
/// (``AnnouncementsRootView`` or ``RecentFilesScene``) instead of
/// switching to a tab.
enum HomeTabTarget: Hashable {
    case termine
    case dateien
    case nachrichten
    case kurse
    case einstellungen
    case announcements
    case recentFilesOverview
}

// MARK: - Previews

#if DEBUG

    #Preview("Home – Loaded") {
        let vm = HomeCoverViewModel(initialState: HomeCoverState(
            todayEvents: [
                .previewVorlesungHeute,
                .previewUebungHeute
            ],
            topAnnouncements: [
                .previewKlausurplan
            ],
            currentCourse: .previewInformatik1,
            recentFiles: [
                HomeRecentFile(
                    id: "f1",
                    title: "Vorlesung-Folien-04.pdf",
                    mimeType: "application/pdf",
                    openedAt: Date(timeIntervalSinceNow: -3_600)
                ),
                HomeRecentFile(
                    id: "f2",
                    title: "Übungsblatt-12.pdf",
                    mimeType: "application/pdf",
                    openedAt: Date(timeIntervalSinceNow: -7_200)
                ),
                HomeRecentFile(
                    id: "f3",
                    title: "Foto-Vorlesung.jpg",
                    mimeType: "image/jpeg",
                    openedAt: Date(timeIntervalSinceNow: -86_400)
                )
            ]
        ))
        HomeCoverView(
            viewModel: vm,
            avatarInitials: "MM",
            onSelectTab: { _ in }
        )
    }

    #Preview("Home – Empty") {
        let vm = HomeCoverViewModel(initialState: HomeCoverState())
        HomeCoverView(
            viewModel: vm,
            avatarInitials: "DEV",
            onSelectTab: { _ in }
        )
    }

    #Preview("Home – Dark") {
        let vm = HomeCoverViewModel(initialState: HomeCoverState(
            todayEvents: [.previewVorlesungHeute],
            topAnnouncements: [.previewKlausurplan]
        ))
        HomeCoverView(
            viewModel: vm,
            avatarInitials: "LU",
            onSelectTab: { _ in }
        )
        .preferredColorScheme(.dark)
    }

    #Preview("Home – Dynamic Type XXL") {
        let vm = HomeCoverViewModel(initialState: HomeCoverState(
            todayEvents: [.previewVorlesungHeute, .previewUebungHeute],
            topAnnouncements: [.previewKlausurplan]
        ))
        HomeCoverView(
            viewModel: vm,
            avatarInitials: "MM",
            onSelectTab: { _ in }
        )
        .environment(\.dynamicTypeSize, .accessibility5)
    }

#endif

// MARK: - Conditional `.refreshable`

/// Attaches `.refreshable` only when `isEnabled == true`. Used by the
/// home cover so pull-to-refresh stays off while the user is in
/// widget-reorder mode – `.refreshable` and `.draggable` both run
/// through UIKit's drag-session machinery and clash if mounted on the
/// same `ScrollView` at the same time (see comment at the call site).
/// Lives in this file (not in `StudIpUI`) because it is a narrow
/// home-feature concern; promoting it to the design system would
/// invite misuse on plain scroll views where the workaround does not
/// apply.
private struct HomeCoverRefreshable: ViewModifier {
    let isEnabled: Bool
    let refresh: @Sendable () async -> Void

    func body(content: Content) -> some View {
        if self.isEnabled {
            content.refreshable { await self.refresh() }
        } else {
            content
        }
    }
}
