//
//  AppSessionModelRestoreTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  A session that cannot be restored – the Keychain read fails, or
//  the tokens are gone – is torn down by the bootstrap like a sign-out,
//  so the previous account's rows, file cache and calendar key do not stay
//  for whoever signs in next.
//
//  Runs the production graph against the real store, with one substitution:
//  an auth service whose token read fails or finds nothing.
//

@testable import StudApp
import StudIpCore
import StudIpPlatform
import XCTest

@MainActor
final class AppSessionModelRestoreTests: XCTestCase {
    private static let orgId = "restore-probe"

    override func tearDown() async throws {
        try? await PersistenceController().deleteAllData(forOrgId: Self.orgId)
        PinnedCoursesRepository.shared.deactivate()
        HomeLayoutRepository.shared.deactivate()
        try await super.tearDown()
    }

    func test_bootstrap_withUnreadableKeychain_tearsTheSessionDown() async throws {
        try await self.assertBootstrapTearsDown(tokenRead: .fails)
    }

    func test_bootstrap_withSessionButNoTokens_tearsTheSessionDown() async throws {
        try await self.assertBootstrapTearsDown(tokenRead: .findsNothing)
    }

    /// Quit between the tokens and the session of a sign-in: the tokens go.
    func test_bootstrap_afterAnUnfinishedSignIn_dropsItsTokens() async throws {
        let auth = StubAuthService(tokenRead: .findsNothing)
        let deps = Self.dependencies(authService: auth)
        try await deps.sessionStateRepository.clearCurrentSession()
        try UnfinishedSignIn.begin(Self.organization(Self.orgId))
        try UnfinishedSignIn.begin(Self.organization("other-org"))
        defer { ["other-org", Self.orgId].forEach { UnfinishedSignIn.finish(orgId: $0) } }

        let model = AppSessionModel(dependencies: deps)
        await model.bootstrap()

        XCTAssertEqual(model.state, .needsLogin)
        let signedOut = await auth.signedOut
        XCTAssertEqual(signedOut, [Self.orgId, "other-org"])
    }

    /// The person signed in to another site before the cancelled sign-in was
    /// cleaned up: only the cancelled one goes.
    func test_bootstrap_withASession_dropsUnfinishedSignInsToOtherSites() async throws {
        let auth = StubAuthService(tokenRead: .findsNothing)
        let deps = Self.dependencies(authService: auth)
        let now = Date()
        try await deps.sessionStateRepository.save(SessionState(
            orgId: Self.orgId, loggedInAt: now, lastForegroundAt: now, orgSnapshot: Data()
        ))
        try UnfinishedSignIn.begin(Self.organization("other-org"))
        try UnfinishedSignIn.begin(Self.organization(Self.orgId))
        defer { ["other-org", Self.orgId].forEach { UnfinishedSignIn.finish(orgId: $0) } }

        await AppSessionModel(dependencies: deps).bootstrap()

        let signedOut = await auth.signedOut
        XCTAssertEqual(signedOut.first, "other-org")
        XCTAssertFalse(UnfinishedSignIn.organizations().contains { $0.id == Self.orgId })
    }

    private static func organization(_ id: String) throws -> Organization {
        let base = try XCTUnwrap(URL(string: "https://studip.example.org/"))
        return Organization(
            id: id, title: "Universität Musterstadt", shortTitle: "UMS",
            jsonApiBaseUrl: base, oauth2AuthorizeUrl: base, oauth2TokenUrl: base,
            oauth2ClientId: "7", oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["api"], studipVersion: "6.2", features: []
        )
    }

    private func assertBootstrapTearsDown(tokenRead: StubAuthService.TokenRead) async throws {
        let deps = Self.dependencies(authService: StubAuthService(tokenRead: tokenRead))
        let now = Date()
        try await deps.sessionStateRepository.save(SessionState(
            orgId: Self.orgId, loggedInAt: now, lastForegroundAt: now, orgSnapshot: Data()
        ))
        try await deps.courseRepository.upsert(Course(id: "c-1", orgId: Self.orgId, title: "Analysis"))

        let model = AppSessionModel(dependencies: deps)
        await model.bootstrap()

        XCTAssertEqual(model.state, .needsLogin)
        let session = try await deps.sessionStateRepository.loadCurrentSession()
        let courses = try await deps.courseRepository.all(forOrgId: Self.orgId)
        XCTAssertNil(session, "the session row must go")
        XCTAssertTrue(courses.isEmpty, "the previous account's rows must not wait for the next sign-in")
    }

    // MARK: - Stub

    /// Auth service whose token read fails (Keychain error) or finds no
    /// tokens; everything else is inert.
    actor StubAuthService: AuthService {
        enum TokenRead { case fails, findsNothing }

        private let tokenRead: TokenRead
        private(set) var signedOut: [String] = []

        init(tokenRead: TokenRead) {
            self.tokenRead = tokenRead
        }

        func authorize(organization _: Organization) async throws -> OAuth2Tokens {
            throw AuthError.userCancelled
        }

        func refresh(for _: String) async throws -> OAuth2Tokens {
            throw AuthError.notAuthenticated
        }

        func currentTokens(for _: String) async throws -> OAuth2Tokens? {
            switch self.tokenRead {
            case .fails: throw AuthError.malformedResponse(reason: "Keychain SecItemCopyMatching OSStatus -25293")
            case .findsNothing: return nil
            }
        }

        func setSessionExpirationHandler(_: SessionExpirationHandler?) {}

        func logout(for orgId: String) async throws {
            self.signedOut.append(orgId)
        }
    }

    // MARK: - Wiring

    private static func dependencies(authService: any AuthService) -> AppDependencies {
        let deps = AppDependencies.makeDefault()
        return AppDependencies(
            orgDirectoryClient: deps.orgDirectoryClient,
            authService: authService,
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
            spotlightIndexer: deps.spotlightIndexer,
            colorSchemeProvider: deps.colorSchemeProvider,
            mensaDataProvider: deps.mensaDataProvider
        )
    }
}
