// AppDependencies+Factory.swift
// App
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Sub-factories used by ``AppDependencies/makeDefault``. Split out
// of `AppDependencies.swift` so the main file stays under the
// file-length limit.
// All three helpers are pure: no observed state, no side effects
// except the build-mode log entry. They take their dependencies as
// parameters so they can be reused from tests or alternative `make…`
// factories (e.g. preview-only setups).

import CoreSpotlight
import Foundation
import OSLog
import StudIpCore
import StudIpPlatform
import StudIpUI

extension AppDependencies {
    // MARK: - Factory helpers

    /// OAuth 2.0 auth service for the production build: real Keychain
    /// storage, real AppAuth browser session, configuration pulled
    /// from the session's organisation at refresh time. Tokens live in the Keychain
    /// group shared with the File Provider extension.
    static func makeAuthService(
        orgClient: any OrgDirectoryClient,
        storage: any TokenStorage = KeychainTokenStorage(accessGroup: KeychainTokenStorage.sharedAccessGroup()),
        attestKeys: any AppAttestKeyStore,
        deviceIds: any DeviceIdStore
    ) -> OAuth2AuthService {
        OAuth2AuthService(
            storage: storage,
            browserSession: AppAuthBrowserSession(appVersion: AppVersion.current),
            appVersion: AppVersion.current,
            attestor: self.makeAttestor(keys: attestKeys),
            deviceIds: deviceIds,
            configurationProvider: { orgId in
                let orgs = try await orgClient.fetchOrganizations()
                guard let org = orgs.first(where: { $0.id == orgId }) else {
                    throw AuthError.notAuthenticated
                }
                return try OAuth2Configuration(organization: org)
            }
        )
    }

    /// App Attest for sites that ask for the app's proof. The challenge goes
    /// over the hardened session, like every request to a site.
    static func makeAttestor(keys: any AppAttestKeyStore) -> any DeviceAttesting {
        #if canImport(DeviceCheck)
            AppAttestDeviceAttestor(
                provider: DCAppAttestProvider(),
                keys: keys,
                fetchChallenge: { url in
                    try await AttestationChallengeClient.fetch(
                        url,
                        using: .studAppHardened,
                        appVersion: AppVersion.current
                    )
                },
                clock: SiteClock { url in
                    await SiteClock.serverTime(at: url, using: .studAppHardened, appVersion: AppVersion.current)
                }
            )
        #else
            NoDeviceAttestor()
        #endif
    }

    /// Notification strings – resolved in the app target against
    /// `Localizable.xcstrings`. The platform layer holds no UI strings,
    /// so the dispatcher gets these via a struct of closures.
    /// `String(localized:)` is enough here: we use the app bundle locale
    /// (same language as the rest of the UI).
    static func makeNotificationStrings() -> NotificationStrings {
        NotificationStrings(
            activityTitle: { count in
                String(localized: "platform.sync.notification.activity.title \(count)")
            },
            activityBodySingleCourse: { courseTitle in
                let format = String(
                    localized: "platform.sync.notification.activity.body.single_course",
                    defaultValue: "In „%@“"
                )
                return String(format: format, courseTitle)
            },
            activityBodyFewCourses: { titles in
                let format = String(
                    localized: "platform.sync.notification.activity.body.few_courses",
                    defaultValue: "In %@"
                )
                let quote = String(
                    localized: "platform.sync.notification.activity.body.course_quote",
                    defaultValue: "„%@“"
                )
                let joined = titles.map { String(format: quote, $0) }.joined(separator: ", ")
                return String(format: format, joined)
            },
            activityBodyManyCourses: { count in
                String(localized: "platform.sync.notification.activity.body.many_courses \(count)")
            },
            activityBodyWithoutCourse: String(
                localized: "platform.sync.notification.activity.body.no_course",
                defaultValue: "Neues in deinem Stud.IP"
            ),
            // Two strings rather than a plural: the title names no number
            // ("Place confirmed"), and a plural variation has to reference
            // the count it varies on.
            enrolmentTitle: { count in
                count == 1
                    ? String(
                        localized: "platform.sync.notification.enrolment.title.one",
                        defaultValue: "Platz erhalten"
                    )
                    : String(
                        localized: "platform.sync.notification.enrolment.title.many",
                        defaultValue: "Plätze erhalten"
                    )
            },
            enrolmentBodySingleCourse: { courseTitle in
                let format = String(
                    localized: "platform.sync.notification.enrolment.body.single_course",
                    defaultValue: "Du nimmst jetzt an „%@“ teil"
                )
                return String(format: format, courseTitle)
            },
            enrolmentBodyManyCourses: { count in
                String(localized: "platform.sync.notification.enrolment.body.many_courses \(count)")
            }
        )
    }

    /// Build-mode banner – emitted once on startup so a developer can
    /// see in the Xcode Console which org-directory source the app is
    /// using. PII-safe (`privacy: .public` is correct here – only build
    /// mode + dev-host suffix, no user data).
    static func logBuildMode() {
        let mode: String = {
            #if DEBUG
                return "DEBUG"
            #elseif targetEnvironment(simulator)
                return "Simulator Release"
            #else
                return "Device Release"
            #endif
        }()
        // Never interpolate the host into the log – only whether the local
        // test instance is configured at all.
        #if DEBUG
            let devSuffix = DevServerConfig.server == nil ? "" : " + local test instance"
        #else
            let devSuffix = ""
        #endif
        let directory = "discovery\(devSuffix)"
        Self.logger
            .info(
                "AppDependencies: \(mode, privacy: .public) build → \(directory, privacy: .public)"
            )
    }

    // MARK: - Main factory

    /// Builds the default configuration: `SessionOrgDirectoryClient` +
    /// `OAuth2AuthService` with `KeychainTokenStorage`.
    /// `OAuth2Configuration` is pulled from the session's organisation
    /// (built from the discovery) at refresh time.
    /// `makeDefault` is the single wiring point of the DI graph: a flat
    /// sequence of `let x = X(...)` statements that mirror the
    /// ``AppDependencies`` field list one-for-one. Splitting it further
    /// would only hide the wiring under helper names without lowering
    /// cognitive load – straight-line composition with no branching is
    /// already maximally readable. The three real sub-builders that
    /// *do* hide complexity (auth service, notification strings, build
    /// mode log) are the helpers in this file.
    @MainActor
    // swiftlint:disable:next function_body_length
    static func makeDefault() -> AppDependencies {
        // First user-code line after the Swift runtime entry. Mark
        // `app.init` here so it anchors the BootTimeline `t=0` – every
        // subsequent boot/sync milestone is logged with the delta from
        // this point. The `app.deps.build` interval below measures the
        // DI graph construction cost.
        BootTimeline.shared.event(BootPhase.appInit)
        let buildToken = BootTimeline.shared.beginInterval(BootPhase.appDepsBuild)
        defer { BootTimeline.shared.endInterval(buildToken) }

        Self.logBuildMode()

        // UI-test modes swap the two stateful stores for ephemeral ones,
        // so a cached simulator session can never leak into a run. The
        // audit mode then starts logged out on the login surface; the
        // seeded mode starts signed in on a store `UITestSeed` fills.
        let a11yAudit = UITestMode.isUITest

        BootTimeline.shared.event(BootPhase.appDepsPersistence, info: "begin")
        let persistenceController = PersistenceController(inMemory: a11yAudit)
        BootTimeline.shared.event(BootPhase.appDepsPersistence, info: "end")

        // The organisation comes from the session: it was built from the
        // instance's discovery when the person connected. A reader of its
        // own, because the repository below needs the auth service.
        let orgClient: any OrgDirectoryClient = SessionOrgDirectoryClient(
            sessions: CoreDataSessionStateRepository(controller: persistenceController)
        )

        BootTimeline.shared.event(BootPhase.appDepsAuthService, info: "begin")
        let uiTestStorage = Self.uiTestTokenStorage()
        let deviceIds: any DeviceIdStore = a11yAudit
            ? InMemoryDeviceIdStore()
            : KeychainDeviceIdStore(accessGroup: ICalKeyStore.privateAccessGroup())
        let attestKeys: any AppAttestKeyStore = a11yAudit
            ? InMemoryAppAttestKeyStore()
            : KeychainAppAttestKeyStore(accessGroup: ICalKeyStore.privateAccessGroup())
        let authService = uiTestStorage.map {
            Self.makeAuthService(orgClient: orgClient, storage: $0, attestKeys: attestKeys, deviceIds: deviceIds)
        } ?? Self.makeAuthService(orgClient: orgClient, attestKeys: attestKeys, deviceIds: deviceIds)
        BootTimeline.shared.event(BootPhase.appDepsAuthService, info: "end")

        BootTimeline.shared.event(BootPhase.appDepsRepositories, info: "begin")
        let syncRepo = CoreDataSyncOperationRepository(controller: persistenceController)
        let announcementRepo = CoreDataAnnouncementRepository(controller: persistenceController)
        let messageRepo = CoreDataMessageRepository(controller: persistenceController)
        let eventRepo = CoreDataEventRepository(controller: persistenceController)
        let semesterRepo = CoreDataSemesterRepository(controller: persistenceController)
        let courseRepo = CoreDataCourseRepository(controller: persistenceController)
        let profileRepo = CoreDataUserProfileRepository(controller: persistenceController)
        let folderRepo = CoreDataFolderRepository(controller: persistenceController)
        let fileRefRepo = CoreDataFileRefRepository(controller: persistenceController)
        let scheduleSlotRepo = CoreDataScheduleSlotRepository(controller: persistenceController)
        let blubberThreadRepo = CoreDataBlubberThreadRepository(controller: persistenceController)
        let blubberCommentRepo = CoreDataBlubberCommentRepository(controller: persistenceController)
        let blubberOutboxRepo = CoreDataBlubberOutboxRepository(controller: persistenceController)
        let forumDiscussionRepo = CoreDataForumDiscussionRepository(controller: persistenceController)
        let forumPostingRepo = CoreDataForumPostingRepository(controller: persistenceController)
        BootTimeline.shared.event(BootPhase.appDepsRepositories, info: "end")

        BootTimeline.shared.event(BootPhase.appDepsServices, info: "begin")

        let clientFactory = JsonApiClientFactory(
            orgDirectory: orgClient,
            authService: authService,
            // Anonymous app version on every request; the plugin keeps
            // it only in its error log.
            appVersion: AppVersion.current,
            // A call that failed for good surfaces in the shell as a
            // reportable notice instead of a silent nothing.
            onProblem: { problem, epoch in await ServerProblemReporter.shared.report(problem, epoch: epoch) }
        )

        // Timetable sync service. Closure-wrap trick like
        // FileUploadService – StudIpCore knows nothing about
        // JsonApiClientFactory.
        let scheduleSync = ScheduleSyncService(
            clientProvider: { orgId in try await clientFactory.make(forOrgId: orgId) },
            scheduleSlotRepository: scheduleSlotRepo
        )

        // Keychain persistence for the Stud.IP iCal key (subscribe flow
        // "Subscribe to personal calendar"), in the app-only access group –
        // the File Provider extension shares the default group and never
        // needs this key. Keys found in the default group move over.
        let icalKeyStore = ICalKeyStore(accessGroup: ICalKeyStore.privateAccessGroup())
        Task.detached(priority: .utility) { icalKeyStore.migrateToPrivateGroup() }

        // Usage-statistics client: local only (in-memory buffer + os_log),
        // no network. Initial opt-in state comes from the `UserDefaults`
        // key (default `false`, privacy-by-design opt-in).
        let matomoOptIn = UserDefaults.standard.bool(forKey: "analytics.matomo.enabled")
        let matomoClient: any MatomoClient = MatomoMockClient(enabled: matomoOptIn)

        // FileDownloadService gets the FileRef repo (for markOpened) and
        // the Matomo client (for Files.downloaded), plus the token
        // provider – Stud.IP's `/sendfile.php` needs a Bearer header,
        // otherwise it redirects to the HTML login page and we cache HTML
        // instead of the PDF. Same token path as the JSON:API clients: an
        // eager refresh before expiry, and one refresh + retry on a 401 –
        // after an hour in the background the first download would fail
        // otherwise.
        let fileDownloadSvc = FileDownloadService(
            fileRefRepository: fileRefRepo,
            matomoClient: matomoClient,
            tokenProvider: { orgId in try await authService.validAccessToken(for: orgId) },
            onUnauthorized: { orgId in _ = try await authService.refresh(for: orgId) },
            appVersion: AppVersion.current
        )

        // FileUploadService wraps the JsonApiClientFactory in a closure
        // because StudIpCore must not reference StudIpPlatform types like
        // the factory (strict layer boundaries).
        let fileUploadSvc = FileUploadService(
            clientProvider: { orgId in try await clientFactory.make(forOrgId: orgId) },
            fileRefRepository: fileRefRepo,
            matomoClient: matomoClient
        )

        // UserSearchRepository – same closure-wrap trick as
        // FileUploadService so the `StudIpCore` implementation has no
        // `StudIpPlatform` dependency.
        let userSearchRepo = JsonApiUserSearchRepository(
            clientProvider: { orgId in try await clientFactory.make(forOrgId: orgId) }
        )

        // Lecturer broadcast repo – live JSON:API implementation.
        // - Announcement: POST /courses/{id}/news
        //   (handler `CourseNewsCreate`, validated against Stud.IP 6.2
        //   source).
        // - Rundmail: GET /courses/{id}/memberships (paginated) →
        //   POST /messages with the collected recipients as a
        //   multi-recipient relationship (one wire call, fan-out
        //   happens server-side).
        // The Mock impl stays available in StudIpPlatform for
        // previews + UI tests; production wiring uses the live
        // client.
        let lecturerCommRepo = JsonApiLecturerCommunicationRepository(
            clientProvider: { orgId in try await clientFactory.make(forOrgId: orgId) }
        )

        // DSGVO data exporter (Art. 15 + Art. 20). Pure read aggregation,
        // no server roundtrips.
        let blubberDraftStore = FileBlubberDraftStore()
        let dsgvoExporter = DSGVODataExporter(
            userProfileRepository: profileRepo,
            courseRepository: courseRepo,
            scheduleSlotRepository: scheduleSlotRepo,
            eventRepository: eventRepo,
            messageRepository: messageRepo,
            fileRefRepository: fileRefRepo,
            blubberThreadRepository: blubberThreadRepo,
            blubberCommentRepository: blubberCommentRepo,
            blubberOutboxRepository: blubberOutboxRepo,
            blubberDraftStore: blubberDraftStore,
            forumDiscussionRepository: forumDiscussionRepo,
            forumPostingRepository: forumPostingRepo
        )

        let blubberSyncService = BlubberSyncService(
            clientProvider: { orgId in try await clientFactory.make(forOrgId: orgId) },
            threadRepository: blubberThreadRepo,
            commentRepository: blubberCommentRepo
        )
        let blubberOutboxWorker = BlubberOutboxWorker(
            clientProvider: { orgId in try await clientFactory.make(forOrgId: orgId) },
            outboxRepository: blubberOutboxRepo,
            commentRepository: blubberCommentRepo
        )
        let blubberConversationService = BlubberConversationService(
            clientProvider: { orgId in try await clientFactory.make(forOrgId: orgId) },
            threadRepository: blubberThreadRepo,
            commentRepository: blubberCommentRepo,
            draftStore: blubberDraftStore
        )
        let forumSyncService = ForumSyncService(
            clientProvider: { orgId in try await clientFactory.make(forOrgId: orgId) },
            discussionRepository: forumDiscussionRepo,
            postingRepository: forumPostingRepo
        )
        let blubberCommentEditor = BlubberCommentEditor(
            clientProvider: { orgId in try await clientFactory.make(forOrgId: orgId) },
            commentRepository: blubberCommentRepo
        )

        // Background sync. Closure-wrap of the factory as with
        // `ScheduleSyncService` / `FileUploadService`, because
        // StudIpCore knows nothing about the platform layer.
        // Replaced or deleted files lose their offline copy with the sync
        // that noticed it.
        let fileRefSyncService = FileRefSyncService(
            clientProvider: { orgId in try await clientFactory.make(forOrgId: orgId) },
            courseRepository: courseRepo,
            folderRepository: folderRepo,
            fileRefRepository: fileRefRepo,
            syncOperationRepository: syncRepo,
            onFileRefsChanged: { orgId, ids in await fileDownloadSvc.evict(fileRefIds: ids, orgId: orgId) }
        )

        // Shared news aggregation. `syncOperationRepository` opts the
        // service into delta sync : the next round reads
        // `lastSuccessAt` and pushes `?filter[updated_since]=…`. First
        // run = full pull.
        let announcementSyncService = AnnouncementSyncService(
            clientProvider: { orgId in try await clientFactory.make(forOrgId: orgId) },
            repository: announcementRepo,
            syncOperationRepository: syncRepo
        )

        // Shared message aggregation – pulls inbox + outbox in
        // parallel so the home cover "Letzte Nachrichten" widget and
        // the inbox tab share the same sync path / delta tracking.
        let messageSyncService = MessageSyncService(
            clientProvider: { orgId in try await clientFactory.make(forOrgId: orgId) },
            repository: messageRepo,
            syncOperationRepository: syncRepo
        )

        // Standalone semester sync. The home cover hits this on cold
        // start when the semester cache is still empty – without it
        // the file-refs sync cannot run (it needs a semester ID) and
        // the "Neueste Dateien" widget stays empty until the courses
        // tab has been opened once.
        let semesterSyncService = SemesterSyncService(
            clientProvider: { orgId in try await clientFactory.make(forOrgId: orgId) },
            repository: semesterRepo
        )

        // CoreSpotlight indexer on the app's own, completely protected
        // index. Builds before it indexed into the system default index;
        // clearing still empties that one, so a sign-out leaves nothing
        // behind there either.
        let spotlightIndexer = SpotlightIndexer(formerIndexes: [.default()])

        // A sign-in that replaces another account's session (another org,
        // or another user of the same org) after a teardown that did not
        // run through: the repository wipes that account's Core Data rows,
        // this removes the rest. The new org's tokens were just stored and
        // stay.
        let sessionRepo = CoreDataSessionStateRepository(
            controller: persistenceController,
            onAccountReplaced: { previous, newOrgId in
                let previousOrgId = previous.orgId
                try? await fileDownloadSvc.purgeCache(forOrgId: previousOrgId)
                try? icalKeyStore.delete(forOrgId: previousOrgId)
                try? blubberDraftStore.save(nil, forOrgId: previousOrgId)
                await clientFactory.invalidate(orgId: previousOrgId)
                await SyncCapabilityStore.shared.clear(orgId: previousOrgId)
                await SessionTeardownService.clearTracesOfReplacedAccount(spotlight: spotlightIndexer)
                guard previousOrgId != newOrgId else { return }
                try? deviceIds.deleteDeviceId(for: previousOrgId)
                try? attestKeys.deleteKeyId(for: previousOrgId)
                // The stored session already names the new site, so the
                // endpoint for the revocation comes from the replaced one.
                if let organization = previous.decodeOrgSnapshot(),
                   OrganizationURLPolicy.hasConsistentEndpoints(organization) {
                    try? await authService.logout(organization: organization)
                } else {
                    try? await authService.logout(for: previousOrgId)
                }
                // `logout` asks for a private browser session next time; the
                // sign-in that is completing right now already happened.
                FreshSignIn.clear()
            }
        )

        // Shared event aggregation – analog zu Announcements; the app-connect
        // calendar route replaces the per-course fan-out where announced.
        let eventSyncService = EventSyncService(
            clientProvider: { orgId in try await clientFactory.make(forOrgId: orgId) },
            repository: eventRepo,
            syncOperationRepository: syncRepo,
            userEventsEnabled: { orgId in await UserEventsCapability.isEnabled(orgId: orgId, sessions: sessionRepo) },
            onCourseColorGroups: { groups, orgId in
                await CourseColorChoices().applyServerGroups(groups, orgId: orgId, courseRepository: courseRepo)
            }
        )

        let bgSyncSettings = BackgroundSyncSettings()

        let notificationDispatcher = NotificationDispatcher(
            courseRepository: courseRepo,
            strings: Self.makeNotificationStrings()
        )

        let activityPoller = ActivityNotificationPoller(
            fetch: { orgId, start, end in
                guard let client = try? await clientFactory.make(forOrgId: orgId) else { return nil }
                return await client.activities(from: start, to: end)
                    .map { HiddenAuthorsStore.withoutHiddenActors($0, orgId: orgId) }
            },
            dispatcher: notificationDispatcher,
            settings: bgSyncSettings
        )

        let pendingEnrolmentStore = PendingEnrolmentStore()

        // Reads the person's own memberships – one collection for every
        // followed course, shared with the course sync through the
        // client's own 15-minute cache.
        let enrolmentPoller = EnrolmentNotificationPoller(
            fetchEnrolledCourseIds: { orgId in
                guard let client = try? await clientFactory.make(forOrgId: orgId),
                      let memberships = try? await client.ownCourseMemberships()
                else {
                    return nil
                }
                return Set(memberships.compactMap {
                    OwnCourseMembershipIndex.courseId(fromMembershipId: $0.id)
                })
            },
            store: pendingEnrolmentStore,
            dispatcher: notificationDispatcher,
            settings: bgSyncSettings
        )

        let backgroundSyncService = BackgroundSyncService(
            fileRefSyncService: fileRefSyncService,
            sessionStateRepository: sessionRepo,
            semesterRepository: semesterRepo,
            activityPoller: activityPoller,
            enrolmentPoller: enrolmentPoller,
            refreshUpcomingEvents: { orgId, epoch in
                await UpcomingEvents.refresh(
                    orgId: orgId,
                    eventSyncService: eventSyncService,
                    eventRepository: eventRepo,
                    courseRepository: courseRepo,
                    epoch: epoch
                )
            },
            settings: bgSyncSettings
        )

        // Theme provider. Starts on Campus Indigo; updated by
        // `RootView.bootstrap` once the session snapshot is available.
        let colorSchemeProvider = ColorSchemeProvider()
        BootTimeline.shared.event(BootPhase.appDepsServices, info: "end")

        return AppDependencies(
            orgDirectoryClient: orgClient,
            authService: authService,
            persistenceController: persistenceController,
            sessionStateRepository: sessionRepo,
            syncOperationRepository: syncRepo,
            announcementRepository: announcementRepo,
            messageRepository: messageRepo,
            blubberThreadRepository: blubberThreadRepo,
            blubberCommentRepository: blubberCommentRepo,
            blubberOutboxRepository: blubberOutboxRepo,
            eventRepository: eventRepo,
            semesterRepository: semesterRepo,
            courseRepository: courseRepo,
            userProfileRepository: profileRepo,
            folderRepository: folderRepo,
            fileRefRepository: fileRefRepo,
            scheduleSlotRepository: scheduleSlotRepo,
            scheduleSyncService: scheduleSync,
            icalKeyStore: icalKeyStore,
            pendingEnrolmentStore: pendingEnrolmentStore,
            fileDownloadService: fileDownloadSvc,
            fileUploadService: fileUploadSvc,
            userSearchRepository: userSearchRepo,
            lecturerCommunicationRepository: lecturerCommRepo,
            dsgvoDataExporter: dsgvoExporter,
            jsonApiClientFactory: clientFactory,
            fileRefSyncService: fileRefSyncService,
            announcementSyncService: announcementSyncService,
            eventSyncService: eventSyncService,
            messageSyncService: messageSyncService,
            semesterSyncService: semesterSyncService,
            blubberSyncService: blubberSyncService,
            blubberOutboxWorker: blubberOutboxWorker,
            blubberCommentEditor: blubberCommentEditor,
            remoteImageLoader: RemoteImageLoader(),
            blubberConversationService: blubberConversationService,
            forumDiscussionRepository: forumDiscussionRepo,
            forumPostingRepository: forumPostingRepo,
            forumSyncService: forumSyncService,
            backgroundSyncSettings: bgSyncSettings,
            notificationDispatcher: notificationDispatcher,
            backgroundSyncService: backgroundSyncService,
            matomoClient: matomoClient,
            spotlightIndexer: spotlightIndexer,
            colorSchemeProvider: colorSchemeProvider,
            discoveryClient: DiscoveryClient(appVersion: AppVersion.current),
            deviceIdStore: deviceIds,
            appAttestKeyStore: attestKeys
        )
    }

    /// The token store a UI-test launch runs on, or `nil` for a normal launch.
    /// Debug only: the seeded store and its fixtures are not part of a
    /// release build, so a release binary cannot be talked into either.
    private static func uiTestTokenStorage() -> (any TokenStorage)? {
        #if DEBUG
            if UITestMode.isSeededSession { return SeededTokenStorage() }
            if UITestMode.isAccessibilityAudit { return EphemeralTokenStorage() }
        #endif
        return nil
    }
}
