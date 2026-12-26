//
//  SessionTeardownStorageTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The logout over real storage. `SessionTeardownServiceTests` checks the
//  order of injected steps; that passed while a step cleared the wrong key
//  or a location had no step at all. Here the production wiring
//  (`AppDependencies.makeDefault()` and `SessionTeardownService(dependencies:)`)
//  runs against the real SQLite store, Keychain, file cache, `tmp`,
//  UserDefaults and app group, after every location in `StorageInventory`
//  marked "cleared at logout" was filled for a probe organisation – and
//  afterwards each of them has to be empty.
//
//  The probe organisation exists in no directory, so its Keychain service
//  (`de.studapp2.open.tokens.teardown-probe`) and iCal account never collide
//  with a real sign-in. Side effect on a simulator with a signed-in app: the
//  logout ends that session (it is the app's one current session) and
//  empties `tmp`.
//

import CoreData
import CoreSpotlight
@testable import StudApp
import StudIpCore
import StudIpPlatform
import XCTest

@MainActor
final class SessionTeardownStorageTests: XCTestCase {
    private static let orgId = "teardown-probe"
    private static let now = Date()

    override func tearDown() async throws {
        // Best effort, so a failed run leaves nothing of the probe behind.
        try? await Self.coreDataCleanup()
        try? await KeychainTokenStorage(accessGroup: KeychainTokenStorage.sharedAccessGroup())
            .deleteTokens(for: Self.orgId)
        try? ICalKeyStore().delete(forOrgId: Self.orgId)
        try? KeychainDeviceIdStore(accessGroup: ICalKeyStore.privateAccessGroup()).deleteDeviceId(for: Self.orgId)
        try? KeychainAppAttestKeyStore(accessGroup: ICalKeyStore.privateAccessGroup()).deleteKeyId(for: Self.orgId)
        PinnedCoursesRepository.shared.deactivate()
        HomeLayoutRepository.shared.deactivate()
        try await super.tearDown()
    }

    // MARK: - Logout

    func test_logout_emptiesEveryStorageLocation() async throws {
        let index = RecordingSearchableIndex(name: "de.studapp2.open.teardown-probe")
        let deps = Self.dependencies(replacingSpotlightWith: SpotlightIndexer(index: index))
        let probes = try await Self.seed(deps, spotlight: index)
        for probe in probes {
            let filled = await probe.isFilled()
            XCTAssertTrue(filled, "seeding \(probe.location) did not take – the check below would be vacuous")
        }

        await SessionTeardownService(dependencies: deps).logout()

        for probe in probes {
            let emptied = await Self.eventually { await probe.isFilled() == false }
            XCTAssertTrue(emptied, "\(probe.location) still holds data of the signed-out account")
        }
        XCTAssertEqual(
            Set(probes.map(\.location)),
            StorageInventory.clearedAtLogout,
            "every location the inventory marks as cleared at logout has to be seeded and verified here"
        )
    }

    /// Without tokens the session ends before the stores know their site.
    func test_pinsAndLayout_goAlsoWhileTheirStoresAreInactive() {
        let probe = Self.pinsAndLayoutProbe()
        PinnedCoursesRepository.shared.deactivate()
        HomeLayoutRepository.shared.deactivate()

        DeviceTraces.removeTenantKeys(from: .standard)

        PinnedCoursesRepository.shared.activate(orgId: Self.orgId)
        XCTAssertEqual(PinnedCoursesRepository.shared.pinned(), [])
        for key in ["home.layout.visible_slots.v1", "home.layout.slot_order.v1"] {
            XCTAssertNil(UserDefaults.standard.object(forKey: "\(key).\(Self.orgId)"), "\(probe.location) \(key)")
        }
    }

    // MARK: - Backup exclusion

    /// SQLite in WAL mode keeps recent transactions in `-wal`/`-shm`; a
    /// backup of those would carry messages and chats off the device.
    func test_storeAndItsWalSidecars_areExcludedFromBackup() async throws {
        let deps = Self.dependencies(replacingSpotlightWith: SpotlightIndexer(index: RecordingSearchableIndex(
            name: "de.studapp2.open.teardown-probe"
        )))
        try await deps.courseRepository.upsert(Course(id: "c-wal", orgId: Self.orgId, title: "WAL"))
        // The exclusion runs when the store opens, as on every launch.
        _ = PersistenceController()

        let store = Self.storeURL
        var checked: [String] = []
        for suffix in ["", "-wal", "-shm"] {
            let url = URL(fileURLWithPath: store.path + suffix)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let excluded = try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
            XCTAssertEqual(excluded, true, "\(url.lastPathComponent) is not excluded from backup")
            checked.append(suffix)
        }
        XCTAssertTrue(checked.contains(""), "store file not found at \(store.path)")
        XCTAssertTrue(checked.contains("-wal"), "no WAL sidecar – the store is not in WAL mode any more?")
    }

    // MARK: - Seeding

    /// One seeded location and how to tell whether it still holds data.
    private struct Probe {
        let location: String
        let isFilled: @MainActor () async -> Bool
    }

    private static func seed(_ deps: AppDependencies, spotlight: RecordingSearchableIndex) async throws -> [Probe] {
        let organization = self.organization()
        try await deps.sessionStateRepository.save(SessionState(
            orgId: self.orgId,
            loggedInAt: self.now,
            lastForegroundAt: self.now,
            orgSnapshot: JSONEncoder().encode(organization)
        ))
        let course = Course(id: "c-1", orgId: orgId, semesterId: "sem-1", title: "Analysis")
        let fileRef = FileRef(
            id: "r-1", orgId: orgId, folderId: "f-1", name: "Skript.pdf", mimeType: "application/pdf",
            mkdate: self.now, chdate: self.now
        )
        try await self.seedCoreData(deps, course: course, fileRef: fileRef)

        return try await [
            self.coreDataProbe(deps),
            self.keychainProbe(),
            self.iCalProbe(deps),
            self.deviceIdProbe(deps),
            self.unfinishedChatProbe(),
            self.appAttestKeyProbe(deps),
            self.fileCacheProbe(deps, fileRef: fileRef),
            self.tmpProbe(),
            self.tenantDefaultsProbe(),
            self.mensaCacheProbe(),
            self.pinsAndLayoutProbe(),
            self.syncCapabilitiesProbe(),
            self.widgetProbe(deps),
            self.fileProviderProbe(organization),
            self.spotlightProbe(deps, index: spotlight, course: course)
        ]
    }

    private static func seedCoreData(_ deps: AppDependencies, course: Course, fileRef: FileRef) async throws {
        try await deps.courseRepository.upsert(course)
        try await deps.userProfileRepository.upsert(UserProfile(
            id: "u-1", orgId: self.orgId, username: "probe", formattedName: "Probe Person",
            givenName: "Probe", familyName: "Person", role: .autor
        ))
        try await deps.messageRepository.upsertAll([Message(
            id: "m-1", orgId: self.orgId, subject: "Klausur", bodyHtml: "", bodyPlain: "",
            isRead: false, mkdate: self.now, chdate: self.now
        )])
        try await deps.eventRepository.upsertAll([Event(
            id: "e-1", orgId: self.orgId, courseId: course.id, title: "Vorlesung",
            start: self.now.addingTimeInterval(3_600), end: self.now.addingTimeInterval(9_000),
            mkdate: self.now, chdate: self.now
        )])
        try await deps.announcementRepository.upsertAll([Announcement(
            id: "n-1", orgId: self.orgId, topic: "Ausfall", bodyHtml: "", bodyPlain: "",
            mkdate: self.now, chdate: self.now
        )])
        try await deps.semesterRepository.upsert(Semester(
            id: "sem-1", orgId: self.orgId, title: "WS", start: self.now, end: self.now,
            startOfLectures: self.now, endOfLectures: self.now, isCurrent: true
        ))
        try await deps.folderRepository.upsert(Folder(
            id: "f-1", orgId: self.orgId, rangeId: course.id, rangeType: "course", folderType: "RootFolder",
            name: "Allgemein", mkdate: self.now, chdate: self.now
        ))
        try await deps.fileRefRepository.upsert(fileRef)
        try await deps.blubberThreadRepository.upsertAll([BlubberThread(
            id: "t-1", orgId: self.orgId, contextType: .course, contextId: course.id, name: "Analysis",
            bodyHtml: nil, isCommentable: true, isWritable: true, isFollowed: true, latestActivity: self.now,
            mkdate: self.now, chdate: self.now, serverUnseenCount: nil, localVisitedAt: nil
        )])
        try await deps.blubberCommentRepository.upsertAll([BlubberComment(
            id: "bc-1", orgId: self.orgId, threadId: "t-1", authorId: "u-1", authorName: "Probe",
            bodyHtml: "Hallo", bodyPlain: "Hallo", contentRaw: "Hallo", isWritable: true,
            mkdate: self.now, chdate: self.now
        )])
        try await deps.blubberOutboxRepository.save(BlubberOutboxItem(
            id: "o-1", orgId: self.orgId, threadId: "t-1", authorId: "u-1", content: "Unterwegs",
            createdAt: self.now, state: .sending
        ))
        try await deps.forumDiscussionRepository.upsertAll([ForumDiscussion(
            id: "d-1", orgId: self.orgId, courseId: course.id, topicId: nil, title: "Frage", isSticky: false,
            isClosed: false, postingsCount: 1, unreadPostingsCount: 0, mkdate: self.now, chdate: self.now
        )])
        try await deps.forumPostingRepository.upsertAll([ForumPosting(
            id: "p-1", orgId: self.orgId, discussionId: "d-1", bodyHtml: "Hallo", bodyPlain: "Hallo",
            isAnonymous: false, author: ForumAuthor(id: "u-1", name: "Probe"), mkdate: self.now, chdate: self.now
        )])
        try await deps.syncOperationRepository.upsert(SyncOperation(
            orgId: self.orgId, resource: .messages, lastSuccessAt: self.now, lastAttemptAt: self.now,
            filterUpdatedSince: self.now, status: .idle, failureReason: nil, failureCount: 0
        ))
    }

    /// Counts the probe's rows in every org-scoped entity of the schema,
    /// read through an independent container – not through the repositories
    /// whose wipe is under test.
    private static func coreDataProbe(_: AppDependencies) -> Probe {
        Probe(location: "coreData") {
            ((try? self.orgScopedRowCounts()) ?? ["<store unreadable>": 1]).values.reduce(0, +) > 0
        }
    }

    private static func keychainProbe() async throws -> Probe {
        let storage = KeychainTokenStorage(accessGroup: KeychainTokenStorage.sharedAccessGroup())
        try await storage.saveTokens(
            OAuth2Tokens(
                accessToken: "probe-access", refreshToken: nil,
                expiresAt: self.now.addingTimeInterval(3_600), scope: ["api"]
            ),
            for: self.orgId
        )
        return Probe(location: "keychainTokens") {
            await (try? storage.loadTokens(for: self.orgId)) != nil
        }
    }

    private static func iCalProbe(_ deps: AppDependencies) throws -> Probe {
        try deps.icalKeyStore.save("PROBE123", forOrgId: self.orgId)
        return Probe(location: "keychainICalKey") { deps.icalKeyStore.load(forOrgId: self.orgId) != nil }
    }

    /// The store has no read without create: after the logout, asking again
    /// must yield a different id.
    private static func deviceIdProbe(_ deps: AppDependencies) throws -> Probe {
        let seeded = try deps.deviceIdStore.deviceId(for: self.orgId)
        return Probe(location: "keychainDeviceId") {
            (try? deps.deviceIdStore.deviceId(for: self.orgId)) == seeded
        }
    }

    private static func appAttestKeyProbe(_ deps: AppDependencies) throws -> Probe {
        try deps.appAttestKeyStore.save("probe-key-id", for: self.orgId)
        return Probe(location: "keychainAppAttestKey") { deps.appAttestKeyStore.keyId(for: self.orgId) != nil }
    }

    private static func fileCacheProbe(_ deps: AppDependencies, fileRef: FileRef) throws -> Probe {
        let path = deps.fileDownloadService.localPath(for: fileRef)
        try FileManager.default.createDirectory(
            at: path.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try Data("%PDF-1.7".utf8).write(to: path)
        return Probe(location: "offlineFileCache") { FileManager.default.fileExists(atPath: path.path) }
    }

    private static func tmpProbe() throws -> Probe {
        let export = FileManager.default.temporaryDirectory.appendingPathComponent("teardown-probe-export.pdf")
        try Data("%PDF-1.7".utf8).write(to: export)
        return Probe(location: "tmpExports") { FileManager.default.fileExists(atPath: export.path) }
    }

    private static func unfinishedChatProbe() throws -> Probe {
        let store = FileBlubberDraftStore()
        try store.save(BlubberPrivateChatDraft(participants: [], message: "Probe"), forOrgId: self.orgId)
        return Probe(location: "unfinishedChats") { store.load(forOrgId: self.orgId) != nil }
    }

    private static func tenantDefaultsProbe() -> Probe {
        let defaults = UserDefaults.standard
        // The production writers for two of them, raw keys for the rest.
        AnnouncementReadStateStore.persistReadIds(["n-1"], forOrgId: self.orgId)
        let syncSettings = BackgroundSyncSettings(defaults: defaults)
        syncSettings.setLastActivityPoll(self.now, forOrgId: self.orgId)
        let enrolments = PendingEnrolmentStore(defaults: defaults)
        enrolments.add(courseId: "c-1", courseTitle: "Probe", forOrgId: self.orgId)
        let writtenByProduction = [
            BackgroundSyncSettings.Key.lastActivityPollPrefix,
            PendingEnrolmentStore.keyPrefix
        ].map { $0 + self.orgId }
        let keys = DeviceTraces.tenantKeyPrefixes.map { $0 + self.orgId }
        for key in keys where writtenByProduction.contains(key) == false {
            defaults.set("probe", forKey: key)
        }
        return Probe(location: "tenantDefaults") {
            AnnouncementReadStateStore.loadReadIds(forOrgId: self.orgId).isEmpty == false
                || syncSettings.lastActivityPoll(forOrgId: self.orgId) != nil
                || enrolments.load(forOrgId: self.orgId).isEmpty == false
                || keys.contains { defaults.object(forKey: $0) != nil }
        }
    }

    /// Through the production provider over a canned transport, so the probe
    /// fills exactly the files the real cache writes.
    private static func mensaCacheProbe() async throws -> Probe {
        let provider = MensaService(fetcher: CannedOpenMensaFetcher()).provider(orgScope: self.orgId)
        _ = try await provider.menus(canteenId: 6, on: [self.now])
        return Probe(location: "mensaCache") { await MensaCacheStore.shared.hasEntries() }
    }

    private static func pinsAndLayoutProbe() -> Probe {
        PinnedCoursesRepository.shared.activate(orgId: self.orgId)
        _ = PinnedCoursesRepository.shared.pin("c-1")
        HomeLayoutRepository.shared.activate(orgId: self.orgId)
        HomeLayoutRepository.shared.setVisibleSlots([.announcements, .mensa])
        HomeLayoutRepository.shared.setSlotOrder([.mensa, .announcements])
        CourseColorChoices().record(courseId: "c-1", orgId: self.orgId)
        // The stores are tenant-scoped by key; the raw keys are what outlives
        // a deactivated store.
        let keys = [
            "home.quick_actions.pinned_courses.v1.\(self.orgId)",
            "home.layout.visible_slots.v1.\(self.orgId)",
            "home.layout.slot_order.v1.\(self.orgId)",
            "courses.color_choice.v1.\(self.orgId)"
        ]
        return Probe(location: "pinsAndLayout") {
            keys.contains { UserDefaults.standard.object(forKey: $0) != nil }
        }
    }

    private static func syncCapabilitiesProbe() async -> Probe {
        await SyncCapabilityStore.shared.markUpdatedSinceRejected(orgId: self.orgId, resource: .messages)
        return Probe(location: "syncCapabilities") {
            await SyncCapabilityStore.shared.isUpdatedSinceRejected(orgId: self.orgId, resource: .messages)
        }
    }

    private static func widgetProbe(_ deps: AppDependencies) async -> Probe {
        await WidgetAppGroupWriter.publishUpcomingEvents(
            orgId: self.orgId, repository: deps.eventRepository, syncedAt: Date(), epoch: SessionEpoch.shared.current
        )
        return Probe(location: "widgetSnapshot") { WidgetAppGroupWriter.hasPublishedEvents }
    }

    private static func fileProviderProbe(_ organization: Organization) throws -> Probe {
        let store = try XCTUnwrap(FileProviderContextStore.shared(), "app group not provisioned for the test host")
        let context = try XCTUnwrap(FileProviderContext(orgId: self.orgId, jsonApiBaseURL: organization.jsonApiBaseUrl))
        store.save(context)
        return Probe(location: "fileProviderContext") { store.load() != nil }
    }

    private static func spotlightProbe(
        _ deps: AppDependencies,
        index: RecordingSearchableIndex,
        course: Course
    ) async -> Probe {
        await deps.spotlightIndexer.indexCourses([course])
        return Probe(location: "spotlight") { index.hasLiveItems }
    }

    // MARK: - Wiring

    /// The production graph with one substitution: Spotlight writes into a
    /// recording index, because the system index offers no way to list what
    /// it holds.
    private static func dependencies(replacingSpotlightWith spotlight: SpotlightIndexer) -> AppDependencies {
        let deps = AppDependencies.makeDefault()
        return AppDependencies(
            orgDirectoryClient: deps.orgDirectoryClient,
            authService: deps.authService,
            persistenceController: deps.persistenceController,
            sessionStateRepository: deps.sessionStateRepository,
            syncOperationRepository: deps.syncOperationRepository,
            announcementRepository: deps.announcementRepository,
            messageRepository: deps.messageRepository,
            blubberThreadRepository: deps.blubberThreadRepository,
            blubberCommentRepository: deps.blubberCommentRepository,
            blubberOutboxRepository: deps.blubberOutboxRepository,
            eventRepository: deps.eventRepository,
            semesterRepository: deps.semesterRepository,
            courseRepository: deps.courseRepository,
            userProfileRepository: deps.userProfileRepository,
            folderRepository: deps.folderRepository,
            fileRefRepository: deps.fileRefRepository,
            scheduleSlotRepository: deps.scheduleSlotRepository,
            scheduleSyncService: deps.scheduleSyncService,
            icalKeyStore: deps.icalKeyStore,
            pendingEnrolmentStore: deps.pendingEnrolmentStore,
            fileDownloadService: deps.fileDownloadService,
            fileUploadService: deps.fileUploadService,
            userSearchRepository: deps.userSearchRepository,
            lecturerCommunicationRepository: deps.lecturerCommunicationRepository,
            dsgvoDataExporter: deps.dsgvoDataExporter,
            jsonApiClientFactory: deps.jsonApiClientFactory,
            fileRefSyncService: deps.fileRefSyncService,
            announcementSyncService: deps.announcementSyncService,
            eventSyncService: deps.eventSyncService,
            messageSyncService: deps.messageSyncService,
            semesterSyncService: deps.semesterSyncService,
            blubberSyncService: deps.blubberSyncService,
            blubberOutboxWorker: deps.blubberOutboxWorker,
            blubberCommentEditor: deps.blubberCommentEditor,
            remoteImageLoader: deps.remoteImageLoader,
            blubberConversationService: deps.blubberConversationService,
            forumDiscussionRepository: deps.forumDiscussionRepository,
            forumPostingRepository: deps.forumPostingRepository,
            forumSyncService: deps.forumSyncService,
            backgroundSyncSettings: deps.backgroundSyncSettings,
            notificationDispatcher: deps.notificationDispatcher,
            backgroundSyncService: deps.backgroundSyncService,
            matomoClient: deps.matomoClient,
            spotlightIndexer: spotlight,
            colorSchemeProvider: deps.colorSchemeProvider,
            mensaDataProvider: deps.mensaDataProvider
        )
    }

    private static func organization() -> Organization {
        Organization(
            id: self.orgId,
            title: "Teardown Probe",
            shortTitle: "probe",
            jsonApiBaseUrl: URL(string: "https://teardown-probe.invalid/jsonapi.php/v1/")!,
            oauth2AuthorizeUrl: URL(string: "https://teardown-probe.invalid/dispatch.php/api/oauth2/authorize")!,
            oauth2TokenUrl: URL(string: "https://teardown-probe.invalid/dispatch.php/api/oauth2/token")!,
            oauth2ClientId: "1",
            oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["api"],
            studipVersion: "6.2.6",
            features: ["courses", "messages"]
        )
    }

    // MARK: - Store access

    /// Where `NSPersistentContainer(name: "StudApp")` keeps its SQLite file.
    private static var storeURL: URL {
        NSPersistentContainer.defaultDirectoryURL().appendingPathComponent("StudApp.sqlite")
    }

    /// Probe rows per org-scoped entity, read with the compiled model from
    /// the platform package's resource bundle.
    private static func orgScopedRowCounts() throws -> [String: Int] {
        let bundle = try XCTUnwrap(
            Bundle.main.url(forResource: "StudIpPlatform_StudIpPlatform", withExtension: "bundle").flatMap(Bundle.init)
        )
        let modelURL = try XCTUnwrap(bundle.url(forResource: "StudApp", withExtension: "momd"))
        let model = try XCTUnwrap(NSManagedObjectModel(contentsOf: modelURL))
        let container = NSPersistentContainer(name: "StudApp", managedObjectModel: model)
        let description = NSPersistentStoreDescription(url: self.storeURL)
        description.setOption(true as NSNumber, forKey: NSReadOnlyPersistentStoreOption)
        container.persistentStoreDescriptions = [description]
        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError { throw loadError }
        defer {
            for store in container.persistentStoreCoordinator.persistentStores {
                try? container.persistentStoreCoordinator.remove(store)
            }
        }
        var counts: [String: Int] = [:]
        for entity in model.entities where entity.attributesByName["orgId"] != nil {
            guard let name = entity.name else { continue }
            let request = NSFetchRequest<NSFetchRequestResult>(entityName: name)
            request.predicate = NSPredicate(format: "orgId == %@", self.orgId)
            counts[name] = try container.viewContext.count(for: request)
        }
        return counts
    }

    private static func coreDataCleanup() async throws {
        try await PersistenceController().deleteAllData(forOrgId: self.orgId)
    }

    /// Polls `condition`; the file-cache purge and the Spotlight clear run
    /// detached from the logout.
    private static func eventually(
        timeout: Duration = .seconds(5),
        _ condition: @MainActor () async -> Bool
    ) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return await condition()
    }
}

/// Searchable index that records instead of indexing: which domains hold
/// items, and which were deleted since. Overrides the Objective-C entry
/// points the async Swift methods bridge to.
final class RecordingSearchableIndex: CSSearchableIndex, @unchecked Sendable {
    private let lock = NSLock()
    private var liveDomains: Set<String> = []

    var hasLiveItems: Bool {
        self.lock.withLock { self.liveDomains.isEmpty == false }
    }

    override func indexSearchableItems(_ items: [CSSearchableItem], completionHandler: ((Error?) -> Void)? = nil) {
        self.lock.withLock {
            for item in items {
                if let domain = item.domainIdentifier { self.liveDomains.insert(domain) }
            }
        }
        completionHandler?(nil)
    }

    override func deleteSearchableItems(
        withDomainIdentifiers domainIdentifiers: [String],
        completionHandler: ((Error?) -> Void)? = nil
    ) {
        self.lock.withLock { self.liveDomains.subtract(domainIdentifiers) }
        completionHandler?(nil)
    }

    override func deleteAllSearchableItems(completionHandler: ((Error?) -> Void)? = nil) {
        self.lock.withLock { self.liveDomains.removeAll() }
        completionHandler?(nil)
    }
}

/// Answers every OpenMensa read with one open day and one dish.
private struct CannedOpenMensaFetcher: OpenMensaFetching {
    func days(canteenId _: Int, start: String, limit _: Int) async throws -> [OpenMensaDay] {
        [OpenMensaDay(date: start, closed: false)]
    }

    func meals(canteenId _: Int, day _: String) async throws -> [Meal]? {
        [Meal(id: 1, name: "Probe", category: "", notes: [], prices: [:])]
    }

    func canteen(canteenId: Int) async throws -> Canteen {
        Canteen(id: canteenId, name: "Probe")
    }
}
