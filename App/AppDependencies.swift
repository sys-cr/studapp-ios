//
//  AppDependencies.swift
//  App
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  DI container for the app layer. Holds the app-wide services as protocol
//  types so feature code can consume them without knowing the concrete
//  implementations.
//
//  Architecture note: this container is the only place where DEBUG and
//  RELEASE implementations are switched. Feature code only sees the
//  protocols (`OrgDirectoryClient`, `AuthService`, …).
//

import Foundation
import OSLog
import StudIpCore
import StudIpPlatform
import StudIpUI

/// Central DI container: a plain class without reactive properties; the
/// view models it builds carry the observable state.
final class AppDependencies {
    // MARK: - Logging

    /// `os.Logger` for DI diagnostics. Subsystem = bundle ID, category = `di`.
    /// Appears in Xcode Console / `Console.app` with the filter `category:di`
    /// and may not contain PII in `Privacy` modes – these logs name only the
    /// module/build selection, never tokens or user data.
    static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "di"
    )

    // MARK: - Service slots

    /// The organisation of the signed-in session, looked up by the token
    /// refresh and the JSON:API clients (`SessionOrgDirectoryClient`).
    let orgDirectoryClient: any OrgDirectoryClient

    /// Fetches and validates the app-connect discovery of an instance.
    let discoveryClient: any InstanceDiscovering

    /// Random device id per site, sent when the device connects.
    let deviceIdStore: any DeviceIdStore

    /// Id of the App Attest key per site, for sites that ask for the app's
    /// proof; forgotten at sign-out like the device id.
    let appAttestKeyStore: any AppAttestKeyStore

    /// OAuth 2.0 auth service. `authorize` uses `AppAuthBrowserSession`
    /// (see `BrowserAuthSession`).
    let authService: any AuthService

    /// Core Data stack wrapper. Lives for the entire app lifetime
    /// (lazy-loading `NSPersistentContainer` is expensive; once at launch).
    let persistenceController: PersistenceController

    /// Persistence for the current login session (cold-start auto-login,
    /// `lastForegroundAt` tracking).
    let sessionStateRepository: any SessionStateRepository

    /// Per-resource sync tracking (delta sync via `?filter[updated_since]=`).
    let syncOperationRepository: any SyncOperationRepository

    /// Stud.IP news persistence. Delivers sanitized `Announcement` records
    /// per org / course to the UI.
    let announcementRepository: any AnnouncementRepository

    /// Stud.IP messages persistence. Delivers `Message` records (inbox),
    /// supports mark-as-read (server sync runs in ``MessagesViewModel``).
    let messageRepository: any MessageRepository

    /// Blubber channels, comment windows and the outbox (opt-in feature;
    /// rows exist only while the Blubber home widget is active).
    let blubberThreadRepository: any BlubberThreadRepository
    let blubberCommentRepository: any BlubberCommentRepository
    let blubberOutboxRepository: any BlubberOutboxRepository

    /// Stud.IP events persistence. Delivers `Event` records per org / course
    /// / date range to the UI (schedule overview).
    let eventRepository: any EventRepository

    /// Stud.IP semester persistence. Delivers `Semester` records per org to
    /// the UI (course list, semester picker).
    let semesterRepository: any SemesterRepository

    /// Stud.IP course persistence. Delivers `Course` records per org /
    /// semester to the UI (course list).
    let courseRepository: any CourseRepository

    /// Own Stud.IP user profile. One record per org. Delivers name, role
    /// and mail address for the profile card and the avatar initials in
    /// the top bar.
    let userProfileRepository: any UserProfileRepository

    /// Stud.IP folder persistence. Delivers `Folder` records per org,
    /// hierarchically by parent + range (course/user).
    let folderRepository: any FolderRepository

    /// Stud.IP file-reference persistence. Delivers `FileRef` records per
    /// folder, with server-authority flags (`isReadable`, `isDownloadable`)
    /// and a pre-signed download URL.
    let fileRefRepository: any FileRefRepository

    /// Stud.IP schedule-slot persistence. Delivers `ScheduleSlot` records
    /// per org to the timetable. Unifies personal blocks
    /// (`schedule-entries`) and course cycles (`seminar-cycle-dates`) under
    /// a single domain type; the week view uses the repository to avoid a
    /// mandatory roundtrip between server sync and the render pass.
    let scheduleSlotRepository: any ScheduleSlotRepository

    /// Timetable sync service (`/users/{me}/schedule`). Caches the current
    /// semester via `replaceAll`; other semesters are fetched on demand.
    /// Used by the timetable view model on load, semester switch and
    /// pull-to-refresh.
    let scheduleSyncService: ScheduleSyncService

    /// Keychain persistence for the Stud.IP iCal key. Used by the
    /// ``CalendarSubscribeViewModel`` for "Subscribe to personal calendar";
    /// service `de.studapp2.open.ical.keys`, account = `orgId`.
    let icalKeyStore: ICalKeyStore

    /// The courses the person signed up for on the Stud.IP web page and
    /// is still waiting on. Written when they leave for the web page,
    /// read by the background refresh and by the catalogue detail.
    let pendingEnrolmentStore: PendingEnrolmentStore

    /// Download service for Stud.IP file contents. Caches downloads in
    /// AppSupport, excluded from iCloud backup.
    let fileDownloadService: FileDownloadService

    /// Upload service for Stud.IP file refs. Multipart POST against
    /// `folders/{id}/file-refs` with server-authority check
    /// (`folder.isWritable`), MIME allow-list (`AllowedMimeTypes`) and
    /// filename sanitization. Persists the resulting `FileRef` locally so
    /// the folder list shows the new file without a re-fetch.
    let fileUploadService: FileUploadService

    /// Full-text search for the recipient picker in the message composer.
    /// One-shot per call against `GET /users?filter[search]=…` – no local
    /// cache (privacy by design).
    let userSearchRepository: any UserSearchRepository

    /// Lecturer-broadcast actions (round mail and announcement) for a single
    /// course. Fulfilled by `JsonApiLecturerCommunicationRepository`
    /// against the Stud.IP 6.2 course-bound announcement endpoints.
    let lecturerCommunicationRepository: any LecturerCommunicationRepository

    /// DSGVO data exporter (Art. 15 access + Art. 20 portability).
    /// Assembles a lean `ExportBundle` – only personal data and the
    /// in-app preferences the user has set themselves. The output
    /// renderer (PDF) lives in the UI layer (`DSGVOPDFRenderer`).
    let dsgvoDataExporter: DSGVODataExporter

    /// Builds a `JsonApiClient` per `orgId` with wired token provider +
    /// 401 refresh hook. Feature view-models use it to pull news /
    /// events / courses from the server on demand, before the central
    /// sync service exists.
    let jsonApiClientFactory: JsonApiClientFactory

    /// Shared sync path for FileRefs (home widget, files tab, background
    /// refresh). Pulls per course all folders + all file refs, persists +
    /// returns a `FileRefSyncDiff` for the notification pipeline.
    /// Platform-neutral (`StudIpCore`).
    let fileRefSyncService: FileRefSyncService

    /// Shared sync path for announcements (Announcements tab +
    /// `HomeCoverViewModel` widget). Aggregates `users/{me}/news` and
    /// per-course news in parallel; best-effort error handling. Without
    /// this service the home announcement widget would never see any
    /// announcements that are course-bound (which is essentially all of
    /// them in real Stud.IP usage).
    let announcementSyncService: AnnouncementSyncService

    /// Shared sync path for events (events tab, home widget, course
    /// detail). Aggregates the personal calendar and every enrolled
    /// course's events in parallel, best effort.
    let eventSyncService: EventSyncService

    /// Shared sync path for messages (Inbox-Tab + Home-Widget). Pulls
    /// `users/{me}/inbox` and `users/{me}/outbox` in parallel. Without
    /// this the home cover's "Letzte Nachrichten" widget would only
    /// reflect what the inbox tab synced previously – empty on cold
    /// start before the user has visited the inbox tab.
    let messageSyncService: MessageSyncService

    /// Standalone `/semesters` sync. The home cover triggers it when
    /// the local semester cache is empty so the file-refs sync (which
    /// needs a semester ID) can run without the user having to visit
    /// the courses tab first.
    let semesterSyncService: SemesterSyncService

    /// Blubber list + channel sync (windowed paging, polling by the callers).
    let blubberSyncService: BlubberSyncService
    /// Delivers queued chat messages (serial per channel, backoff).
    let blubberOutboxWorker: BlubberOutboxWorker
    /// Edits and deletes own chat messages optimistically.
    let blubberCommentEditor: BlubberCommentEditor
    /// Loads chat pictures (own host only, downsampled, memory cache).
    let remoteImageLoader: RemoteImageLoader
    /// Starts private chats, edits participants, follows channels.
    let blubberConversationService: BlubberConversationService

    /// Native course forum (new since Stud.IP 6.1). Discussions and postings
    /// are cached per course / discussion; the sync service reads the forum
    /// and posts replies, quotes and reactions. The read routes need an
    /// authenticated session on the server, so the feature falls back to the
    /// Stud.IP web forum when the API denies access.
    let forumDiscussionRepository: any ForumDiscussionRepository
    let forumPostingRepository: any ForumPostingRepository
    let forumSyncService: ForumSyncService

    /// UserDefaults persistence for the background-sync toggles +
    /// `lastSyncAt` timestamp.
    let backgroundSyncSettings: BackgroundSyncSettings

    /// Bridge to `UNUserNotificationCenter`. Privacy-safe body builder
    /// (no file name on the lock screen).
    let notificationDispatcher: NotificationDispatcher

    /// `BGTaskScheduler` wiring for the background sync. Registered in
    /// `StudAppApp.init`; the next refresh is submitted after sign-in and
    /// whenever the scene enters the background.
    let backgroundSyncService: BackgroundSyncService

    /// Usage-statistics client. `MatomoMockClient`: local only
    /// (in-memory buffer + os_log), sends nothing over the network.
    let matomoClient: any MatomoClient

    /// CoreSpotlight indexer. Receives top-100 courses / announcements
    /// / file refs after each successful sync round. Wiped on logout /
    /// org switch via `SpotlightIndexer/deleteAll()`.
    let spotlightIndexer: SpotlightIndexer

    /// Active colour scheme: the school's from the `Organization`
    /// snapshot after login, the user's choice, or Aurora.
    let colorSchemeProvider: ColorSchemeProvider

    /// OpenMensa data source for the mensa home widget, cached on the device
    /// per institution. Public canteen data, no auth/PII, so it defaults in
    /// the init.
    let mensaDataProvider: MensaService

    /// Session memory of the Courseware reader (units, page trees, pages).
    /// In memory only; emptied at sign-out (`SessionEpoch` and the
    /// teardown's sync-service reset).
    let coursewareStore: CoursewareStore

    // MARK: - Init

    /// `internal` (no modifier) so the `makeDefault()` factory in
    /// `AppDependencies+Factory.swift` can construct instances from a
    /// different file in the same module.
    init(
        orgDirectoryClient: any OrgDirectoryClient,
        authService: any AuthService,
        persistenceController: PersistenceController,
        sessionStateRepository: any SessionStateRepository,
        syncOperationRepository: any SyncOperationRepository,
        announcementRepository: any AnnouncementRepository,
        messageRepository: any MessageRepository,
        blubberThreadRepository: any BlubberThreadRepository,
        blubberCommentRepository: any BlubberCommentRepository,
        blubberOutboxRepository: any BlubberOutboxRepository,
        eventRepository: any EventRepository,
        semesterRepository: any SemesterRepository,
        courseRepository: any CourseRepository,
        userProfileRepository: any UserProfileRepository,
        folderRepository: any FolderRepository,
        fileRefRepository: any FileRefRepository,
        scheduleSlotRepository: any ScheduleSlotRepository,
        scheduleSyncService: ScheduleSyncService,
        icalKeyStore: ICalKeyStore,
        pendingEnrolmentStore: PendingEnrolmentStore,
        fileDownloadService: FileDownloadService,
        fileUploadService: FileUploadService,
        userSearchRepository: any UserSearchRepository,
        lecturerCommunicationRepository: any LecturerCommunicationRepository,
        dsgvoDataExporter: DSGVODataExporter,
        jsonApiClientFactory: JsonApiClientFactory,
        fileRefSyncService: FileRefSyncService,
        announcementSyncService: AnnouncementSyncService,
        eventSyncService: EventSyncService,
        messageSyncService: MessageSyncService,
        semesterSyncService: SemesterSyncService,
        blubberSyncService: BlubberSyncService,
        blubberOutboxWorker: BlubberOutboxWorker,
        blubberCommentEditor: BlubberCommentEditor,
        remoteImageLoader: RemoteImageLoader,
        blubberConversationService: BlubberConversationService,
        forumDiscussionRepository: any ForumDiscussionRepository,
        forumPostingRepository: any ForumPostingRepository,
        forumSyncService: ForumSyncService,
        backgroundSyncSettings: BackgroundSyncSettings,
        notificationDispatcher: NotificationDispatcher,
        backgroundSyncService: BackgroundSyncService,
        matomoClient: any MatomoClient,
        spotlightIndexer: SpotlightIndexer,
        colorSchemeProvider: ColorSchemeProvider,
        mensaDataProvider: MensaService = MensaService(),
        coursewareStore: CoursewareStore = CoursewareStore(),
        discoveryClient: any InstanceDiscovering = DiscoveryClient(),
        deviceIdStore: any DeviceIdStore = InMemoryDeviceIdStore(),
        appAttestKeyStore: any AppAttestKeyStore = InMemoryAppAttestKeyStore()
    ) {
        self.orgDirectoryClient = orgDirectoryClient
        self.discoveryClient = discoveryClient
        self.deviceIdStore = deviceIdStore
        self.appAttestKeyStore = appAttestKeyStore
        self.authService = authService
        self.persistenceController = persistenceController
        self.sessionStateRepository = sessionStateRepository
        self.syncOperationRepository = syncOperationRepository
        self.announcementRepository = announcementRepository
        self.messageRepository = messageRepository
        self.blubberThreadRepository = blubberThreadRepository
        self.blubberCommentRepository = blubberCommentRepository
        self.blubberOutboxRepository = blubberOutboxRepository
        self.eventRepository = eventRepository
        self.semesterRepository = semesterRepository
        self.courseRepository = courseRepository
        self.userProfileRepository = userProfileRepository
        self.folderRepository = folderRepository
        self.fileRefRepository = fileRefRepository
        self.scheduleSlotRepository = scheduleSlotRepository
        self.scheduleSyncService = scheduleSyncService
        self.icalKeyStore = icalKeyStore
        self.pendingEnrolmentStore = pendingEnrolmentStore
        self.fileDownloadService = fileDownloadService
        self.fileUploadService = fileUploadService
        self.userSearchRepository = userSearchRepository
        self.lecturerCommunicationRepository = lecturerCommunicationRepository
        self.dsgvoDataExporter = dsgvoDataExporter
        self.jsonApiClientFactory = jsonApiClientFactory
        self.fileRefSyncService = fileRefSyncService
        self.announcementSyncService = announcementSyncService
        self.eventSyncService = eventSyncService
        self.messageSyncService = messageSyncService
        self.semesterSyncService = semesterSyncService
        self.blubberSyncService = blubberSyncService
        self.blubberOutboxWorker = blubberOutboxWorker
        self.blubberCommentEditor = blubberCommentEditor
        self.remoteImageLoader = remoteImageLoader
        self.blubberConversationService = blubberConversationService
        self.forumDiscussionRepository = forumDiscussionRepository
        self.forumPostingRepository = forumPostingRepository
        self.forumSyncService = forumSyncService
        self.backgroundSyncSettings = backgroundSyncSettings
        self.notificationDispatcher = notificationDispatcher
        self.backgroundSyncService = backgroundSyncService
        self.matomoClient = matomoClient
        self.spotlightIndexer = spotlightIndexer
        self.colorSchemeProvider = colorSchemeProvider
        self.mensaDataProvider = mensaDataProvider
        self.coursewareStore = coursewareStore
    }
}
