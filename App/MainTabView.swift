// MainTabView.swift
// App
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Tab shell of the app, instantiated by ``RootView`` once the user
// is authenticated: the system `TabView` with Overview · Schedule ·
// Files · Messages · Courses. It floats on iOS 26 and sits at the
// bottom on earlier versions. Settings are not a tab; the header menu
// opens them full-screen.
// Every tab gets the app's own top bar via
// ``View/studAppMainNavBar(title:leading:trailing:)``; the per-tab action
// menu comes through the ``StudAppMainToolbarConfig`` environment.

import OSLog
import StudIpCore
import StudIpPlatform
import StudIpUI
import SwiftUI

/// The two ways the settings open: full-screen where the window is narrow,
/// as a centered form sheet where it is wide.
enum SettingsPresentation {
    case cover
    case sheet
}

struct MainTabView: View {
    let dependencies: AppDependencies

    /// Incremented by the root when a background refresh has replaced the
    /// stored org snapshot. On change the shell re-reads the snapshot-derived
    /// state (campus links, mensa canteens, org id) so an existing session
    /// reflects backend changes without a re-login.
    let orgSnapshotRefreshToken: Int

    /// Spotlight result or Handoff activity to open; the root keeps it until
    /// `onContinuedActivityHandled`.
    let continuedActivity: ContinuedActivity?
    let onContinuedActivityHandled: () -> Void

    /// Async logout closure from the root: clears tokens + SessionState and
    /// switches the bootstrap state back to `.needsLogin`.
    let onLogout: () async -> Void
    /// Async hard-reset closure from the root: invokes `onLogout` plus all
    /// tenant caches (Core Data + local file cache).
    /// DSGVO Art. 17.
    let onHardReset: () async -> Void

    init(
        dependencies: AppDependencies,
        orgSnapshotRefreshToken: Int,
        continuedActivity: ContinuedActivity?,
        onContinuedActivityHandled: @escaping () -> Void,
        onLogout: @escaping () async -> Void,
        onHardReset: @escaping () async -> Void
    ) {
        self.dependencies = dependencies
        self.orgSnapshotRefreshToken = orgSnapshotRefreshToken
        self.continuedActivity = continuedActivity
        self.onContinuedActivityHandled = onContinuedActivityHandled
        self.onLogout = onLogout
        self.onHardReset = onHardReset
        self._tabModels = State(initialValue: MainTabBootstrapModel(dependencies: dependencies))
    }

    @State private var selectedTab: AppTab = .home
    /// How the settings were opened, `nil` while they are closed. Fixed at
    /// that moment: a window that changes its size class while they are open
    /// keeps the presentation, and with it the page and the export in them.
    @State private var settingsPresentation: SettingsPresentation?
    @State private var showingAnnouncementsSheet = false
    @State private var showingRecentFilesSheet = false

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.openURL) private var openURL

    /// Drives the shell layout: `.regular` (iPad, unfolded iPhone Duo,
    /// iPad landscape) shows the sidebar; everything else (iPhone, folded
    /// Duo, narrow iPad window) the tab bar.
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    /// Which columns of the split view are open; the header's sidebar button
    /// opens the collapsed one again. Starts out open instead of leaving the
    /// first choice to the system, so this value always tells what is shown.
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    /// Width of the open sidebar, as the split view lays it out.
    @State private var sidebarWidth: CGFloat = 0

    /// Per-tab view models and the cold-start orchestration that creates
    /// and warms them.
    @State private var tabModels: MainTabBootstrapModel

    /// Currently selected message in the messages tab – held externally
    /// so that the home cover widget can push a message directly into the
    /// detail view across tabs.
    @State private var selectedMessageInMessagesTab: Message?

    /// Message handed over from the home tab; the messages tab pushes it
    /// once its navigation stack is on screen.
    @State private var pendingMessageForMessagesTab: Message?
    @State private var pendingEventForScheduleTab: Event?

    /// Session-derived presentation state (org id, avatar initials, my-institution
    /// links, mensa provider) + its resolution. Extracted from the view
    /// so the shell stays thin; the pure sub-logic is unit-tested in StudIpCore.
    @State private var shell = MainTabShellModel()

    // MARK: - Action-menu state (header action menu pattern)

    /// Triggered by the home menu's "Add widget" entry.
    /// Presented as a sheet from this view so the user finds the
    /// widget catalog regardless of which tab is active.
    @State private var showingWidgetAddSheet = false
    @State private var showingBlubber = false

    /// Triggered by the home menu's "Schnellzugriff bearbeiten" entry.
    @State private var showingEditQuickActionsSheet = false

    /// Triggered by the files menu's "Dokument scannen" entry. Same
    /// scanner sheet the FolderTreeView FAB opens – kept globally
    /// reachable so the action also works from the file-list root.
    @State private var showingDocumentScannerSheet = false

    /// Toggle counter for "Heute anspringen" – the schedule tab
    /// observes this via `.onChange` and scrolls / snaps to today.
    /// Using a counter instead of a `Bool` avoids the "already true"
    /// edge case when the user picks the same entry twice.
    @State private var scheduleJumpTodayTrigger = 0

    /// Toggle for "Vergangene Termine einblenden" in the schedule tab.
    @State private var scheduleShowPast = false

    /// Counter for "Termine exportieren" – hands the listed events to a
    /// calendar app as a one-off file, next to the live subscription.
    @State private var scheduleExportTrigger = 0

    /// Action-menu trigger: "Kalender abonnieren".
    /// Same counter pattern as `scheduleJumpTodayTrigger` – the
    /// menu's monotonic-increment defeats the "already-true" edge
    /// case when the user picks the entry twice in a row.
    @State private var scheduleSubscribeTrigger = 0

    /// Action-menu trigger: "Stundenplan als PDF speichern".
    @State private var scheduleSavePDFTrigger = 0

    /// Action-menu trigger: "Stundenplan drucken".
    @State private var schedulePrintTrigger = 0

    /// Toggle counter for "Mark all as read" in the messages
    /// tab. Same counter pattern as `scheduleJumpTodayTrigger`.
    @State private var messagesMarkAllReadTrigger = 0

    /// Multi-select edit mode for the messages tab – set by the
    /// menu's "Select" entry, observed by the tab view.
    @State private var messagesEditMode = false

    /// Action-menu trigger: "Neue Nachricht verfassen".
    @State private var messagesComposeTrigger = 0

    /// Toggle counter for the home tab's "Arrange overview" entry.
    /// `HomeCoverView` flips its `isReorderingWidgets` state on every
    /// increment.
    @State private var homeReorderTrigger = 0

    /// Currently surfaced contextual help topic. `nil` = sheet closed.
    /// Each per-tab menu offers a "Hilfe"-entry that flips this to
    /// the matching `HelpTopic`; the sheet is hosted once on the
    /// outer `body` via `.helpSheet(topic:)`.
    @State private var activeHelpTopic: HelpTopic?

    /// Current navigation path of the courses tab. Lives here in the
    /// parent view (instead of locally in ``CoursesRootView``) so that
    /// the events tab can inject a course detail entry from the outside
    /// on tap on a course title (cross-tab jump).
    @State private var coursesPath: [CoursesNavTarget] = []

    /// Navigation path of the files tab.
    @State private var filesPath: [FilesNavTarget] = []

    /// Top-bar config (home button + avatar bubble), passed via the
    /// environment to all tab root views. Root views apply it **inside**
    /// their NavigationStack via `.studAppMainNavBar(title:)`, which
    /// hides the system navigation bar and overlays the
    /// custom NavBar via `safeAreaInset` on top of the content view.
    /// The leading slot carries the profile avatar (settings), the trailing
    /// slot a per-tab action menu (add widget / select / jump to today / …).
    private var toolbarConfig: StudAppMainToolbarConfig {
        // Every header leads with the user's profile picture, which opens
        // the settings, and ends with the tab's action menu.
        let sidebarButton: (@MainActor () -> AnyView)? = if self.showsSidebarButton {
            {
                AnyView(MainSidebarButton {
                    withAnimation { self.columnVisibility = .all }
                })
            }
        } else {
            nil
        }
        return StudAppMainToolbarConfig(
            sidebarButton: sidebarButton,
            leading: { AnyView(self.profileAvatar) },
            trailingMenu: self.makeTrailingMenu(for: self.selectedTab)
        )
    }

    /// The system's own sidebar button lives in the navigation bar, which
    /// every page hides in favour of the app's header.
    private var showsSidebarButton: Bool {
        self.horizontalSizeClass == .regular && self.columnVisibility == .detailOnly
    }

    private func openSettings() {
        self.settingsPresentation = self.horizontalSizeClass == .regular ? .sheet : .cover
    }

    /// Header config for the surfaces presented over the tabs (chats,
    /// announcements, recent files): the avatar closes the surface and
    /// then opens the settings, since one cover cannot present another.
    /// The menu stays with each surface.
    private func coverToolbarConfig(closing close: @escaping () -> Void) -> StudAppMainToolbarConfig {
        StudAppMainToolbarConfig(
            leading: {
                AnyView(
                    ProfileAvatarButton(
                        viewModel: self.tabModels.profileVM,
                        loader: self.dependencies.remoteImageLoader,
                        allowedHost: self.shell.blubberMediaHost,
                        action: {
                            close()
                            Task {
                                try? await Task.sleep(for: .milliseconds(500))
                                self.openSettings()
                            }
                        }
                    )
                )
            },
            trailingMenu: nil
        )
    }

    /// Asks for the notification permission when reminders are on and
    /// renews them; returns whether reminders are active.
    private func updateSessionReminders() async -> Bool {
        let deps = self.dependencies
        let epoch = SessionEpoch.shared.current
        guard SessionReminders.isEnabled else {
            await SessionReminders.clear()
            return false
        }
        guard await deps.notificationDispatcher.requestAuthorizationIfNeeded() else { return false }
        if let orgId = self.shell.currentOrgId {
            await SessionReminders.refresh(orgId: orgId, repository: deps.eventRepository, epoch: epoch)
        }
        return true
    }

    /// Empties the app's Spotlight index, or rebuilds it for the current
    /// institution.
    private func setSpotlight(enabled: Bool) {
        let deps = self.dependencies
        let orgId = self.shell.currentOrgId
        // Captured now: a sign-out while the rebuild runs must keep this
        // account's items out of the index.
        let epoch = SessionEpoch.shared.current
        Task.detached {
            guard enabled else { return await deps.spotlightIndexer.deleteAll() }
            guard let orgId else { return }
            await SpotlightReindexCoordinator(
                courseRepository: deps.courseRepository,
                announcementRepository: deps.announcementRepository,
                fileRefRepository: deps.fileRefRepository,
                indexer: deps.spotlightIndexer
            )
            .reindex(orgId: orgId, epoch: epoch)
        }
    }

    /// Rooms with coordinates and room-finder links; fixed sample places
    /// in the seeded UI-test session, which has no server.
    private var eventPlaceLookup: EventPlaceLookup {
        #if DEBUG
            if UITestMode.isSeededSession { return UITestSeed.eventPlaces }
        #endif
        return .live(dependencies: self.dependencies)
    }

    private var profileAvatar: some View {
        ProfileAvatarButton(
            viewModel: self.tabModels.profileVM,
            loader: self.dependencies.remoteImageLoader,
            allowedHost: self.shell.blubberMediaHost,
            action: { self.openSettings() }
        )
    }

    /// Per-tab action menu builder. Wraps the per-tab menu content in `StudAppHeaderActionMenu`, which
    /// renders the trailing-slot bubble + opens the SwiftUI Menu.
    private func makeTrailingMenu(for tab: AppTab) -> (@MainActor () -> AnyView)? {
        switch tab {
        case .home:
            { AnyView(StudAppHeaderActionMenu { self.homeMenuContent }) }
        case .termine:
            { AnyView(StudAppHeaderActionMenu { self.scheduleMenuContent }) }
        case .dateien:
            { AnyView(StudAppHeaderActionMenu { self.filesMenuContent }) }
        case .nachrichten:
            { AnyView(StudAppHeaderActionMenu { self.messagesMenuContent }) }
        case .kurse:
            { AnyView(StudAppHeaderActionMenu { self.coursesMenuContent }) }
        }
    }

    // MARK: - Per-tab menu contents

    @ViewBuilder
    private var homeMenuContent: some View {
        Button {
            self.showingWidgetAddSheet = true
        } label: {
            Label("navbar.action_menu.add_widget", systemImage: "plus.square.on.square")
        }
        Button {
            self.showingEditQuickActionsSheet = true
        } label: {
            Label("navbar.action_menu.edit_quick_actions", systemImage: "rectangle.stack.badge.plus")
        }
        Button {
            self.homeReorderTrigger += 1
        } label: {
            Label("navbar.action_menu.reorder_widgets", systemImage: "arrow.up.arrow.down.square")
        }
        Divider()
        self.helpMenuEntry(for: .home)
    }

    @ViewBuilder
    private var scheduleMenuContent: some View {
        self.helpMenuEntry(for: .termine)
        Divider()
        Button {
            self.scheduleJumpTodayTrigger += 1
        } label: {
            Label("navbar.action_menu.jump_today", systemImage: "calendar.badge.clock")
        }
        Button {
            self.scheduleShowPast.toggle()
        } label: {
            Label(
                "navbar.action_menu.show_past",
                systemImage: self.scheduleShowPast ? "eye.slash" : "eye"
            )
        }
        Divider()
        Button {
            self.scheduleSubscribeTrigger += 1
        } label: {
            Label("navbar.action_menu.subscribe_calendar", systemImage: "calendar.badge.plus")
        }
        Button {
            self.scheduleExportTrigger += 1
        } label: {
            Label("navbar.action_menu.export_events", systemImage: "square.and.arrow.up.on.square")
        }
        Button {
            self.scheduleSavePDFTrigger += 1
        } label: {
            Label("navbar.action_menu.schedule_save_pdf", systemImage: "doc.richtext")
        }
        Button {
            self.schedulePrintTrigger += 1
        } label: {
            Label("navbar.action_menu.schedule_print", systemImage: "printer")
        }
    }

    @ViewBuilder
    private var filesMenuContent: some View {
        Button {
            self.showingDocumentScannerSheet = true
        } label: {
            Label("navbar.action_menu.scan_document", systemImage: "doc.viewfinder")
        }
        Divider()
        self.helpMenuEntry(for: .dateien)
    }

    @ViewBuilder
    private var messagesMenuContent: some View {
        Button {
            self.messagesComposeTrigger += 1
        } label: {
            Label("navbar.action_menu.compose_message", systemImage: "square.and.pencil")
        }
        Divider()
        Button {
            self.messagesMarkAllReadTrigger += 1
        } label: {
            Label("navbar.action_menu.mark_all_read", systemImage: "checkmark.message")
        }
        Button {
            self.messagesEditMode.toggle()
        } label: {
            Label("navbar.action_menu.select", systemImage: "checklist")
        }
        Divider()
        self.helpMenuEntry(for: .nachrichten)
    }

    private var coursesMenuContent: some View {
        // Courses tab currently has no contextual actions beyond
        // the contextual help; the settings are one tap away on the
        // profile avatar, so they have no menu entry.
        self.helpMenuEntry(for: .kurse)
    }

    /// Contextual help-entry for the current tab.
    private func helpMenuEntry(for tab: AppTab) -> some View {
        Button {
            self.activeHelpTopic = Self.helpTopic(for: tab)
        } label: {
            Label("help.menu.title", systemImage: "questionmark.circle")
        }
    }

    /// Maps a tab to its help topic. Lives as a `static` helper so it
    /// can be referenced without capturing `self` (handy for previews).
    private static func helpTopic(for tab: AppTab) -> HelpTopic {
        switch tab {
        case .home: .home
        case .termine: .schedule
        case .dateien: .files
        case .nachrichten: .messages
        case .kurse: .coursesAndSemester
        }
    }

    // MARK: - Per-tab content

    // Each tab's content lives in its own builder so `body` stays a
    // flat list of tabs – keeps the body's complexity low and the wiring
    // for any single tab readable in isolation.

    private var homeTab: some View {
        HomeTab(
            viewModel: self.tabModels.homeVM,
            avatarInitials: self.shell.avatarInitials,
            onSelectTab: self.handleHomeTap(_:),
            onSelectMessage: { msg in self.handleHomeMessageTap(msg) },
            onSelectEvent: { event in
                self.pendingEventForScheduleTab = event
                self.selectedTab = .termine
            },
            coursePictures: CoursePictureSource(
                loader: self.dependencies.remoteImageLoader,
                allowedHost: self.shell.blubberMediaHost
            ),
            mensaProvider: self.shell.mensaProvider,
            mensaDataProvider: self.dependencies.mensaDataProvider.provider(orgScope: self.shell.currentOrgId ?? ""),
            mensaAccountScope: self.shell.currentOrgId ?? "",
            onSelectPinnedCourse: { id in self.handleCrossTabCourseJump(id) },
            onPinnedCourseUpload: { id, title in
                self.handlePinnedCourseUploadJump(courseId: id, courseTitle: title)
            },
            reorderTrigger: self.homeReorderTrigger,
            lecturerCommunicationRepository: self.dependencies.lecturerCommunicationRepository,
            activeOrgId: self.shell.currentOrgId,
            makeContactComposer: { member in
                MessageComposerViewModel(
                    factory: self.dependencies.jsonApiClientFactory,
                    sessionRepository: self.dependencies.sessionStateRepository,
                    userSearchRepository: self.dependencies.userSearchRepository,
                    presetRecipient: UserSummary(member: member, orgId: self.shell.currentOrgId ?? "")
                )
            },
            forumModel: self.shell.forumSite == nil ? nil : self.tabModels.homeForumVM,
            onOpenForums: { self.openForums() },
            onSelectDiscussion: { self.openForums(at: $0) },
            onOpenBlubber: self.shell.isBlubberAvailable ? { self.showingBlubber = true } : nil,
            blubberHasUnread: self.shell.blubberHasUnread
        )
    }

    private var scheduleTab: some View {
        ScheduleTab(
            dependencies: self.dependencies,
            eventsVM: self.$tabModels.eventsVM,
            scheduleWeekVM: self.$tabModels.scheduleWeekVM,
            calendarSubscribeVM: self.$tabModels.calendarSubscribeVM,
            pendingEvent: self.$pendingEventForScheduleTab,
            currentOrgId: self.shell.currentOrgId,
            resolveCurrentUserId: { await self.shell.resolveCurrentUserId(self.dependencies) },
            onSelectCourseFromEvent: self.handleCrossTabCourseJump(_:),
            subscribeTrigger: self.scheduleSubscribeTrigger,
            savePDFTrigger: self.scheduleSavePDFTrigger,
            printTrigger: self.schedulePrintTrigger,
            jumpTodayTrigger: self.scheduleJumpTodayTrigger,
            showPast: self.$scheduleShowPast,
            exportTrigger: self.scheduleExportTrigger
        )
    }

    private var filesTab: some View {
        FilesTab(
            dependencies: self.dependencies,
            path: self.$filesPath
        )
    }

    private var messagesTab: some View {
        MessagesTab(
            dependencies: self.dependencies,
            messagesVM: self.$tabModels.messagesVM,
            selectedMessage: self.$selectedMessageInMessagesTab,
            pendingMessage: self.$pendingMessageForMessagesTab,
            editMode: self.$messagesEditMode,
            markAllReadTrigger: self.messagesMarkAllReadTrigger,
            composeTrigger: self.messagesComposeTrigger
        )
    }

    private var coursesTab: some View {
        CoursesTab(
            dependencies: self.dependencies,
            coursesVM: self.$tabModels.coursesVM,
            path: self.$coursesPath,
            pictureHost: self.shell.blubberMediaHost
        )
    }

    /// Settings open full-screen with their own navigation, like the other
    /// modal surfaces, and close with the back button in the header.
    private var settingsCover: some View {
        NavigationStack {
            SettingsView(
                onLogoutCompleted: {},
                performLogout: { await self.onLogout() },
                performHardReset: { await self.onHardReset() },
                onAnalyticsToggleChange: { enabled in
                    Task { await self.dependencies.matomoClient.setEnabled(enabled) }
                },
                onSpotlightToggleChange: self.setSpotlight(enabled:),
                profileCard: self.tabModels.profileVM.map {
                    AnyView(ProfileCardView(
                        viewModel: $0,
                        loader: self.dependencies.remoteImageLoader,
                        allowedHost: self.shell.blubberMediaHost
                    ))
                },
                dsgvoExporter: self.dependencies.dsgvoDataExporter,
                currentOrgId: self.shell.currentOrgId,
                hochschulLinks: self.shell.hochschulLinks,
                orgSupportEmail: self.shell.supportEmail,
                institutionPrivacyURL: self.shell.privacyPolicyURL,
                // Notifications toggle. `desired == true` runs the OS
                // permission flow for local notifications. The closure
                // returns the effective new state, which the toggle UI
                // mirrors back on a denied permission.
                onRequestNotificationPermission: self.tabModels.setNotificationsEnabled(_:),
                onSessionRemindersChange: self.updateSessionReminders,
                pendingEnrolmentStore: self.dependencies.pendingEnrolmentStore,
                institutionLogo: self.shell.institutionLogo,
                logoLoader: self.dependencies.remoteImageLoader
            )
            .studAppMainNavBar(
                title: "tab.settings.title",
                leading: {
                    StudAppBackButton(
                        title: "feat.settings.close",
                        a11yLabel: "feat.settings.close.a11y",
                        action: { self.settingsPresentation = nil }
                    )
                }
            )
        }
        // The tab menus belong to the tabs, not to the settings.
        .environment(\.studAppMainToolbar, nil)
    }

    /// Drives the operator-notice cover. Presented while a notice is
    /// pending; `confirmPendingDisclaimer()` clears the pending state, which
    /// closes the cover. A direct dismiss (set to `false`) is a no-op so the
    /// cover cannot be closed without confirming.
    private var disclaimerGateBinding: Binding<Bool> {
        Binding(
            get: { self.shell.pendingDisclaimer != nil },
            set: { _ in }
        )
    }

    // MARK: - Settings presentation (full-screen on iPhone, form sheet on iPad)

    /// Presents the settings while they are open in `style`.
    private func settingsBinding(_ style: SettingsPresentation) -> Binding<Bool> {
        Binding(
            get: { self.settingsPresentation == style },
            set: { if $0 == false { self.settingsPresentation = nil } }
        )
    }

    /// The settings cover sized as a form sheet on the iPad. `presentationSizing`
    /// needs iOS 18; on iOS 17 the sheet falls back to the default page sheet,
    /// still a centered card rather than a full-screen cover.
    @ViewBuilder
    private var settingsFormSheet: some View {
        if #available(iOS 18.0, *) {
            self.settingsCover.presentationSizing(.form)
        } else {
            self.settingsCover
        }
    }

    private func tabLabel(for tab: AppTab) -> some View {
        tab.label(accessibilitySize: self.dynamicTypeSize.isAccessibilitySize)
            .accessibilityLabel(Text(tab.accessibilityTitle))
    }

    // MARK: - Adaptive shell (tab bar on compact, sidebar on regular)

    /// The five sections. One `TabView` in every layout: it keeps each
    /// visited section alive with everything in it – a half-written message,
    /// an open sheet, a selected event – across a section switch and across
    /// a change of the size class. With the sidebar beside it, its own bar
    /// is hidden.
    private func sections(schemeRevision: Int) -> some View {
        TabView(selection: self.$selectedTab) {
            ForEach(AppTab.allCases, id: \.self) { tab in
                self.sectionContent(for: tab)
                    .id(schemeRevision)
                    .tint(StudAppColor.brand)
                    .toolbar(self.horizontalSizeClass == .regular ? .hidden : .visible, for: .tabBar)
                    .tabItem { self.tabLabel(for: tab) }
                    .tag(tab)
            }
        }
        .tint(StudAppColor.accentOnSoft)
    }

    /// The sidebar in its split view. The detail column stays empty, the
    /// sections lie on top of it.
    private var sidebar: some View {
        NavigationSplitView(columnVisibility: self.$columnVisibility) {
            MainSidebarView(selection: self.$selectedTab)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.frame(in: .global).maxX
                } action: { maxX in
                    // A closing sidebar reports positions left of the window.
                    if maxX > 0 { self.sidebarWidth = maxX }
                }
        } detail: {
            StudAppColor.background
                .ignoresSafeArea()
                .toolbar(.hidden, for: .navigationBar)
                .accessibilityHidden(true)
        }
    }

    /// Room the sections leave for the open sidebar.
    private var sectionsInset: CGFloat {
        guard self.horizontalSizeClass == .regular, self.columnVisibility != .detailOnly else { return 0 }
        return self.sidebarWidth
    }

    /// Content of one section. The per-tab view models and the navigation
    /// paths live on this view, so other sections can jump into it.
    @ViewBuilder
    private func sectionContent(for tab: AppTab) -> some View {
        switch tab {
        case .home: self.homeTab
        case .termine: self.scheduleTab
        case .dateien: self.filesTab
        case .nachrichten: self.messagesTab
        case .kurse: self.coursesTab
        }
    }

    var body: some View {
        // The selected tab takes the accent's text shade, which stays
        // readable on the bar in dark mode; content keeps the fill shade
        // for its controls.
        // A new identity per scheme change redraws every tab in the new
        // colours; the navigation paths live in this view and survive.
        let schemeRevision = self.dependencies.colorSchemeProvider.revision
        ZStack {
            if self.horizontalSizeClass == .regular {
                self.sidebar
            }
            // Beside the split view, not in its detail column: there a
            // section switch pops the pages of the other sections, and the
            // sections would not outlive a change of the size class.
            self.sections(schemeRevision: schemeRevision)
                .padding(.leading, self.sectionsInset)
                .animation(.default, value: self.sectionsInset)
        }
        .environment(\.studAppMainToolbar, self.toolbarConfig)
        .environment(\.eventPlaces, self.eventPlaceLookup)
        .environment(\.studIpWebLogin, .live(dependencies: self.dependencies))
        .helpSheet(topic: self.$activeHelpTopic)
        .fullScreenCover(isPresented: self.settingsBinding(.cover)) {
            self.settingsCover
        }
        .sheet(isPresented: self.settingsBinding(.sheet)) {
            self.settingsFormSheet
        }
        // Operator notice: a blocking, non-dismissable cover shown
        // once per site after connecting, until its version is confirmed.
        .fullScreenCover(isPresented: self.disclaimerGateBinding) {
            if let disclaimer = self.shell.pendingDisclaimer {
                DisclaimerGateView(
                    text: disclaimer.text,
                    onConfirm: { await self.shell.confirmPendingDisclaimer() }
                )
            }
        }
        // A failed app call the app would otherwise swallow, with what the
        // person needs to report it. Not session-ending.
        .serverProblemNotice(.shared, supportEmail: self.shell.supportEmail)
        .task {
            await self.tabModels.coldStart(shell: self.shell)
            await self.shell.refreshBlubberUnread(self.dependencies)
            await self.shell.sendWaitingChatMessages(with: self.dependencies.blubberOutboxWorker)
        }
        // A background org-snapshot refresh landed → re-read the
        // snapshot-derived state (campus links, mensa canteens, support
        // address, org id) so the running session reflects backend changes
        // without a re-login.
        .onChange(of: self.orgSnapshotRefreshToken) { _, _ in
            Task {
                await self.shell.loadSessionState(self.dependencies)
                await self.shell.refreshBlubberUnread(self.dependencies)
            }
        }
        // Announcements – invoked from the home tab widget. Presented as
        // a `.fullScreenCover` (not `.sheet`) so the user closes it via
        // the explicit back button in the header, matching the other
        // push-detail views (Files, Messages-detail, …).
        // The provisional cover remains until course detail provides the
        // natural "course → news" push-navigation.
        .onChange(of: self.showingBlubber) { _, isOpen in
            // The marker follows what the chats stored locally: refresh when
            // the chats close, and once when the shell comes up.
            guard isOpen == false else { return }
            Task { await self.shell.refreshBlubberUnread(self.dependencies) }
        }
        // Blubber chats – opt-in entry via the home widget; own NavigationStack.
        .fullScreenCover(isPresented: self.$showingBlubber) {
            if let orgId = self.shell.currentOrgId {
                BlubberRootView(
                    dependencies: self.dependencies,
                    orgId: orgId,
                    currentUserId: self.shell.currentUserId ?? "",
                    pollIntervals: self.shell.blubberPollIntervals,
                    mediaHost: self.shell.blubberMediaHost
                )
                .environment(\.studAppMainToolbar, self.coverToolbarConfig { self.showingBlubber = false })
            }
        }
        .fullScreenCover(isPresented: self.$showingAnnouncementsSheet) {
            if let announcementsVM = self.tabModels.announcementsVM {
                AnnouncementsRootView(viewModel: announcementsVM)
                    .environment(
                        \.studAppMainToolbar,
                        self.coverToolbarConfig { self.showingAnnouncementsSheet = false }
                    )
            }
        }
        // Recent files overview – invoked from the home cover widget.
        // Own sheet hierarchy with its own NavigationStack + QuickLook
        // preview, so the tab stack stays untouched.
        // `onDismiss` reloads the home VM so that the `RecentFilesWidget`
        // on the overview reflects the `lastOpenedAt` timestamps updated
        // in the sheet immediately. `HomeCoverView.onAppear` does not
        // trigger here because the sheet sits above Home without Home
        // ever leaving the view hierarchy.
        .sheet(
            isPresented: self.$showingRecentFilesSheet,
            onDismiss: {
                Task { await self.tabModels.homeVM?.load() }
            }
        ) {
            RecentFilesScene(
                dependencies: self.dependencies,
                onDismiss: { self.showingRecentFilesSheet = false }
            )
            .environment(\.studAppMainToolbar, self.coverToolbarConfig { self.showingRecentFilesSheet = false })
        }
        // Cross-tab refresh: the user opens a file in another tab (Files,
        // Courses) and switches back to Home – `.onAppear` of the
        // `HomeCoverView` is not reliable enough in the switch-based tab
        // rendering, so trigger a cache re-load explicitly here on tab
        // change to `.home`. Pure Core Data read operation, no API call.
        .onChange(of: self.selectedTab) { _, newTab in
            if newTab == .home {
                Task { await self.tabModels.homeVM?.load() }
            }
        }
        // App returns from background → re-run the event aggregation so
        // the home "Today" widget and the course-detail upcoming-events
        // widget are fresh even when the user isn't on the events tab.
        // The events tab has its own scenePhase handler (see
        // `EventsRootView`); this one fires independently and warms the cache.
        .onChange(of: self.scenePhase) { oldPhase, newPhase in
            guard newPhase == .active, oldPhase != .active else { return }
            guard let orgId = self.shell.currentOrgId else { return }
            Task { await self.shell.sendWaitingChatMessages(with: self.dependencies.blubberOutboxWorker) }
            let eventSyncService = self.dependencies.eventSyncService
            let eventRepository = self.dependencies.eventRepository
            let courseRepository = self.dependencies.courseRepository
            // Captured before the sync: a sign-out while it runs must keep
            // the previous account's events out of the widget.
            let epoch = SessionEpoch.shared.current
            Task.detached {
                await eventSyncService.syncAggregated(orgId: orgId)
                await WidgetAppGroupWriter.publishUpcomingEvents(
                    orgId: orgId,
                    repository: eventRepository,
                    courseRepository: courseRepository,
                    syncedAt: eventSyncService.lastSuccessfulSync(orgId: orgId),
                    epoch: epoch
                )
                await SessionReminders.refresh(orgId: orgId, repository: eventRepository, epoch: epoch)
            }
        }
        // A Spotlight result (`course:<id>` / `announcement:<id>` /
        // `file:<id>`) or a Handoff from another device opens the matching
        // tab; `initial` covers the one that launched the app.
        .onChange(of: self.continuedActivity, initial: true) { _, activity in
            guard let activity else { return }
            switch activity {
            case let .spotlight(link): self.handleSpotlightDeepLink(link)
            case let .handoff(category, id): self.continueHandoff(category, id: id)
            }
            self.onContinuedActivityHandled()
        }
        // Header action-menu sheet hosts. Sit on the
        // root so they survive a tab switch – picking "Dokument
        // scannen" from the files menu, switching to another tab,
        // and returning still presents the scanner.
        .sheet(isPresented: self.$showingDocumentScannerSheet) {
            DocumentScannerSheet(onDismiss: { self.showingDocumentScannerSheet = false })
        }
        .sheet(isPresented: self.$showingWidgetAddSheet) {
            HomeWidgetAddSheet(
                onDismiss: { self.showingWidgetAddSheet = false },
                isBlubberAvailable: self.shell.isBlubberAvailable,
                isMensaAvailable: self.shell.isMensaAvailable,
                isForumAvailable: self.shell.forumSite != nil,
                onBlubberRemoved: { self.deleteLocalBlubberData() }
            )
        }
        .sheet(isPresented: self.$showingEditQuickActionsSheet) {
            // Source the picker list from the home view-model's
            // course cache. `allCourseRows` is sorted alphabetically
            // and contains every course the user is enrolled in
            // (read by `CourseRepository.all(forOrgId:)` during the
            // home-cover load).
            LecturerQuickActionsEditorSheet(
                courses: self.tabModels.homeVM?.state.allCourseRows ?? [],
                onDismiss: { self.showingEditQuickActionsSheet = false }
            )
            .task { await self.tabModels.homeVM?.reloadCourseCatalogue() }
        }
    }

    /// Tap on a message row in the home tab widget. The messages tab is
    /// built by the tab switch, so the detail push is handed over as a
    /// pending message that the tab consumes once its stack has appeared.
    @MainActor
    private func handleHomeMessageTap(_ message: Message) {
        self.pendingMessageForMessagesTab = message
        self.selectedTab = .nachrichten
    }

    /// Cross-tab jump events → courses: the user tapped a course title
    /// in the EventDetailView. We set the courses tab path **completely
    /// fresh** (instead of appending) – the jump should lead from the
    /// courses list root directly to the course detail, independent of
    /// what the user was looking at before in the courses tab. The
    /// schedule stack stays untouched (the user can switch back to it
    /// via a tab switch).
    private func handleCrossTabCourseJump(_ courseId: String) {
        self.coursesPath = [.detail(courseId: courseId)]
        self.selectedTab = .kurse
    }

    /// Home forum widget → courses tab with the forums of all courses, and
    /// `discussion` on top of them when one was tapped.
    private func openForums(at discussion: ForumDiscussion? = nil) {
        var path: [CoursesNavTarget] = [.forumOverview]
        if let discussion {
            let webForumURL = self.shell.forumSite.flatMap {
                ForumWebPage.url(courseId: discussion.courseId, of: $0)
            }
            path.append(.courseForumDiscussion(discussion: discussion, webForumURL: webForumURL))
        }
        self.coursesPath = path
        self.selectedTab = .kurse
    }

    /// Cross-tab jump from the pinned-course "Dateien hochladen"
    /// quick-action → files tab, files root folder of that course.
    /// The user's intent is to upload a file (or browse the existing
    /// ones), not to land on the course detail view – so we jump
    /// straight into the folder tree at the course root instead of
    /// going through `CourseDetailView`. Mirrors
    /// ``handleCrossTabCourseJump(_:)`` for the courses tab: the path
    /// is set **fresh** (single-entry stack) so the back button leads
    /// to the files-tab landing list rather than to whatever the user
    /// was looking at before.
    private func handlePinnedCourseUploadJump(courseId: String, courseTitle: String) {
        self.filesPath = [.courseRoot(courseId: courseId, courseTitle: courseTitle)]
        self.selectedTab = .dateien
    }

    /// Spotlight deep-link router. Per category:
    /// - `.course` → push the course detail in the courses tab.
    /// - `.announcement` → open the announcements sheet (the user
    /// finds the entry there; the sheet does not scroll to it).
    /// - `.file` → switch to the files tab, without opening the file.
    /// Routes a Handoff activity; one without an id still opens the
    /// matching tab.
    private func continueHandoff(_ category: HandoffCategory, id: String?) {
        switch category {
        case .course:
            if let id { self.handleCrossTabCourseJump(id) } else { self.selectedTab = .kurse }
        case .announcement:
            self.handleSpotlightDeepLink(SpotlightDeepLink(category: .announcement, id: id ?? ""))
        case .file:
            self.handleSpotlightDeepLink(SpotlightDeepLink(category: .file, id: id ?? ""))
        case .event:
            self.selectedTab = .termine
        }
    }

    private func handleSpotlightDeepLink(_ link: SpotlightDeepLink) {
        switch link.category {
        case .course:
            self.handleCrossTabCourseJump(link.id)
        case .announcement:
            self.selectedTab = .home
            self.showingAnnouncementsSheet = true
        case .file:
            self.selectedTab = .dateien
        }
    }

    /// Reacts to a widget tap in the home tab: the desired tab becomes
    /// active, optionally a sheet (Announcements / RecentFiles) is opened.
    /// No more `showingHomeCover = false` needed – the home tab stays as
    /// a TabBar entry; the user simply switches tabs.
    private func handleHomeTap(_ target: HomeTabTarget) {
        switch target {
        case .termine: self.selectedTab = .termine
        case .dateien: self.selectedTab = .dateien
        case .nachrichten: self.selectedTab = .nachrichten
        case .kurse: self.selectedTab = .kurse
        case .einstellungen: self.openSettings()
        case .announcements:
            // Announcements (still) have no own tab – shown as a sheet.
            // No FullScreenCover delay needed; the sheet is presented
            // directly from the home tab.
            self.showingAnnouncementsSheet = true
        case .recentFilesOverview:
            // Recent files overview is also sheet-based.
            self.showingRecentFilesSheet = true
        }
    }
}

// MARK: - Blubber

extension MainTabView {
    /// Removing the chat widget removes every local chat row (opt-in rule).
    func deleteLocalBlubberData() {
        guard let orgId = self.shell.currentOrgId else { return }
        let deps = self.dependencies
        Task { await deps.deleteLocalBlubberData(orgId: orgId) }
    }
}

extension AppDependencies {
    /// Deletes everything the chat keeps on the device. The unfinished chat
    /// goes first, so a running attempt stores nothing afterwards.
    func deleteLocalBlubberData(orgId: String) async {
        await self.blubberConversationService.discardUnfinishedChat(orgId: orgId)
        try? await self.blubberOutboxRepository.deleteAll(forOrgId: orgId)
        try? await self.blubberCommentRepository.deleteAll(forOrgId: orgId)
        try? await self.blubberThreadRepository.deleteAll(forOrgId: orgId)
        await self.remoteImageLoader.clear()
    }
}
