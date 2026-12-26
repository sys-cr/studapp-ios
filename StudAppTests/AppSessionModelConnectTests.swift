//
//  AppSessionModelConnectTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The session model around connecting: a session of a former fixed site
//  is moved to its host, a device removed in Stud.IP ends the session and
//  asks to connect again, and connect links reach the connect screen only.
//
//  Runs the production graph against the real store, with a stub auth
//  service and a stub discovery.
//

@testable import StudApp
import StudIpCore
import StudIpPlatform
import XCTest

@MainActor
final class AppSessionModelConnectTests: XCTestCase {
    private static let host = "connect-probe.example.org"
    /// The same host with Stud.IP installed below `/studip`.
    private static let site = "connect-probe.example.org/studip"

    override func tearDown() async throws {
        for orgId in ["nord", Self.host, Self.site] {
            try? await PersistenceController().deleteAllData(forOrgId: orgId)
        }
        PinnedCoursesRepository.shared.deactivate()
        HomeLayoutRepository.shared.deactivate()
        try await super.tearDown()
    }

    func test_legacySession_isRemoved_andItsHostOffered() async throws {
        let auth = StubAuthService(hasTokens: true)
        let deps = Self.dependencies(auth: auth)
        try await deps.sessionStateRepository.save(Self.session(orgId: "nord", host: Self.host))
        try await deps.courseRepository.upsert(Course(id: "c-1", orgId: "nord", title: "Analysis"))

        let model = AppSessionModel(dependencies: deps)
        await model.bootstrap()

        XCTAssertEqual(model.state, .needsLogin)
        let session = try await deps.sessionStateRepository.loadCurrentSession()
        XCTAssertNil(session)
        let courses = try await deps.courseRepository.all(forOrgId: "nord")
        XCTAssertTrue(courses.isEmpty)
        let loggedOut = await auth.loggedOutOrgs
        XCTAssertEqual(loggedOut, ["nord"], "no tokens may stay under the old id")
        let login = try XCTUnwrap(model.loginViewModel)
        XCTAssertEqual(login.addressText, Self.host)
        XCTAssertEqual(login.notice, .reconnect)
    }

    func test_deadGrant_endsTheSession_andOffersTheHost() async throws {
        let auth = StubAuthService(hasTokens: true)
        let deps = Self.dependencies(auth: auth)
        try await deps.sessionStateRepository.save(Self.session(orgId: Self.host, host: Self.host))
        try await deps.courseRepository.upsert(Course(id: "c-1", orgId: Self.host, title: "Analysis"))
        let model = AppSessionModel(dependencies: deps)
        await model.bootstrap()
        XCTAssertEqual(model.state, .loggedIn)

        await auth.expire(Self.host)
        await Self.waitForLogin(model)

        XCTAssertEqual(model.state, .needsLogin)
        let courses = try await deps.courseRepository.all(forOrgId: Self.host)
        XCTAssertTrue(courses.isEmpty, "the site's local data goes with the device")
        let session = try await deps.sessionStateRepository.loadCurrentSession()
        XCTAssertNil(session)
        let login = try XCTUnwrap(model.loginViewModel)
        XCTAssertEqual(login.addressText, Self.host)
        XCTAssertEqual(login.notice, .deviceRemoved)
    }

    /// The request that met the refusal waits for the handler, and the
    /// teardown waits for that request: the handler must not wait for the
    /// teardown.
    func test_theHandlers_returnBeforeTheTeardown() async throws {
        for refused in [true, false] {
            let auth = StubAuthService(hasTokens: true)
            let model = try await Self.signedInModel(auth: auth)
            if refused { await auth.refuse(Self.host, .blocked) } else { await auth.expire(Self.host) }
            await Self.waitForLogin(model)
            let waited = await auth.logoutRanInsideTheHandler
            XCTAssertFalse(waited)
        }
    }

    func test_refusedAccess_endsTheSession_andNamesTheReason() async throws {
        for (refusal, notice) in [
            (AccessRefusal.blocked, ConnectNotice.accessBlocked),
            (.privileged, .accessPrivileged)
        ] {
            let auth = StubAuthService(hasTokens: true)
            let model = try await Self.signedInModel(auth: auth)

            await auth.refuse(Self.host, refusal)
            await Self.waitForLogin(model)

            XCTAssertEqual(model.loginViewModel?.notice, notice)
            XCTAssertEqual(model.loginViewModel?.addressText, Self.host)
            let loggedOut = await auth.loggedOutOrgs
            XCTAssertEqual(loggedOut, [Self.host])
        }
    }

    /// A late answer of another site or of a session signed out since must
    /// not end the one that is active now.
    func test_lateAnswers_leaveTheActiveSessionAlone() async throws {
        let auth = StubAuthService(hasTokens: true)
        let model = try await Self.signedInModel(auth: auth)
        let earlier = SessionEpoch.shared.current
        SessionEpoch.shared.advance()

        await auth.refuse(Self.host, .blocked, epoch: earlier)
        await auth.refuse("other.example.org", .blocked)
        await auth.expire("other.example.org")
        try await Task.sleep(for: .milliseconds(300))

        XCTAssertEqual(model.state, .loggedIn)
        let loggedOut = await auth.loggedOutOrgs
        XCTAssertEqual(loggedOut, [])
    }

    func test_sessionWithoutTokens_offersTheHost() async throws {
        let deps = Self.dependencies(auth: StubAuthService(hasTokens: false))
        try await deps.sessionStateRepository.save(Self.session(orgId: Self.host, host: Self.host))

        let model = AppSessionModel(dependencies: deps)
        await model.bootstrap()

        XCTAssertEqual(model.state, .needsLogin)
        XCTAssertEqual(model.loginViewModel?.addressText, Self.host)
        XCTAssertEqual(model.loginViewModel?.notice, .deviceRemoved)
    }

    func test_connectLinkWhileSignedIn_onlyAsksToSignOutFirst() async throws {
        let deps = Self.dependencies(auth: StubAuthService(hasTokens: true))
        try await deps.sessionStateRepository.save(Self.session(orgId: Self.host, host: Self.host))
        let model = AppSessionModel(dependencies: deps)
        await model.bootstrap()

        try model.handleOpenURL(XCTUnwrap(URL(string: "de.studapp2.open:/connect?host=other.example.org")))
        try model.handleOpenURL(XCTUnwrap(URL(string: "de.studapp2.open:/oauth2/callback?code=x&state=y")))

        XCTAssertEqual(model.state, .loggedIn)
        XCTAssertEqual(model.linkWhileSignedIn, "other.example.org")
    }

    /// A link that arrived while the session was being restored is answered
    /// like any other, instead of being forgotten.
    func test_linkBeforeTheBootstrap_ofASignedInApp_asksToSignOutFirst() async throws {
        let deps = Self.dependencies(auth: StubAuthService(hasTokens: true))
        try await deps.sessionStateRepository.save(Self.session(orgId: Self.host, host: Self.host))
        let model = AppSessionModel(dependencies: deps)
        try model.handleOpenURL(XCTUnwrap(URL(string: "de.studapp2.open:/connect?host=other.example.org")))

        await model.bootstrap()

        XCTAssertEqual(model.state, .loggedIn)
        XCTAssertEqual(model.linkWhileSignedIn, "other.example.org")
    }

    /// What the first visit after a sign-in loaded is in the iPhone search
    /// once the app is left, not only after the next cold start.
    func test_leavingTheApp_bringsTheSearchUpToDate() async throws {
        let index = TitleRecordingIndex(name: "probe.leaving")
        let deps = Self.dependencies(auth: StubAuthService(hasTokens: true), spotlight: SpotlightIndexer(index: index))
        try await deps.sessionStateRepository.save(Self.session(orgId: Self.host, host: Self.host))
        let model = AppSessionModel(dependencies: deps)
        await model.completeLogin()
        try await deps.courseRepository.upsert(Course(id: "c-1", orgId: Self.host, title: "Analysis"))

        model.sceneDidEnterBackground()

        for _ in 0 ..< 250 where index.titles.isEmpty {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(index.titles, ["Analysis"])
    }

    func test_linkBeforeTheBootstrap_opensAfterIt() async throws {
        let deps = Self.dependencies(auth: StubAuthService(hasTokens: false))
        let model = AppSessionModel(dependencies: deps)
        try model.handleOpenURL(XCTUnwrap(URL(string: "de.studapp2.open:/connect?host=\(Self.host)")))

        await model.bootstrap()
        let login = try XCTUnwrap(model.loginViewModel)
        // The link is checked in the background: wait past the address and
        // the discovery step, not just the first.
        for _ in 0 ..< 250 {
            if case .confirm = login.step { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        guard case let .confirm(candidate) = login.step else { return XCTFail("\(login.step)") }
        XCTAssertEqual(candidate.address.authority, Self.host)
    }

    // MARK: - Instance below a path

    func test_legacySessionBelowAPath_offersHostAndPath() async throws {
        let deps = Self.dependencies(auth: StubAuthService(hasTokens: true))
        try await deps.sessionStateRepository.save(Self.session(orgId: "nord", host: Self.site))

        let model = AppSessionModel(dependencies: deps)
        await model.bootstrap()

        XCTAssertEqual(model.state, .needsLogin)
        XCTAssertEqual(model.loginViewModel?.addressText, Self.site)
    }

    func test_deadGrantBelowAPath_offersHostAndPath() async throws {
        let auth = StubAuthService(hasTokens: true)
        let deps = Self.dependencies(auth: auth)
        try await deps.sessionStateRepository.save(Self.session(orgId: Self.site, host: Self.site))
        let model = AppSessionModel(dependencies: deps)
        await model.bootstrap()
        XCTAssertEqual(model.state, .loggedIn, "host and base path are a site id, not a former slug")

        await auth.expire(Self.site)
        await Self.waitForLogin(model)

        XCTAssertEqual(model.state, .needsLogin)
        XCTAssertEqual(model.loginViewModel?.addressText, Self.site)
        XCTAssertEqual(model.loginViewModel?.notice, .deviceRemoved)
    }

    func test_connectLinkBelowAPathWhileSignedIn_namesHostAndPath() async throws {
        let deps = Self.dependencies(auth: StubAuthService(hasTokens: true))
        try await deps.sessionStateRepository.save(Self.session(orgId: Self.host, host: Self.host))
        let model = AppSessionModel(dependencies: deps)
        await model.bootstrap()

        try model
            .handleOpenURL(XCTUnwrap(URL(string: "de.studapp2.open:/connect?host=other.example.org&path=%2Fstudip")))

        XCTAssertEqual(model.linkWhileSignedIn, "other.example.org/studip")
    }

    // MARK: - Fixtures

    /// A model signed in to ``host``.
    private static func signedInModel(auth: StubAuthService) async throws -> AppSessionModel {
        let deps = self.dependencies(auth: auth)
        try await deps.sessionStateRepository.save(self.session(orgId: self.host, host: self.host))
        let model = AppSessionModel(dependencies: deps)
        await model.bootstrap()
        XCTAssertEqual(model.state, .loggedIn)
        return model
    }

    /// The teardown runs detached from the answer that started it.
    private static func waitForLogin(_ model: AppSessionModel, line: UInt = #line) async {
        let deadline = ContinuousClock.now + .seconds(60)
        while model.state != .needsLogin, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(model.state, .needsLogin, line: line)
    }

    private static func session(orgId: String, host: String) throws -> SessionState {
        let organization = Self.organization(id: orgId, host: host)
        return try SessionState.fresh(from: organization, subClaim: nil)
    }

    private nonisolated static func organization(id: String, host: String) -> Organization {
        Organization(
            id: id,
            title: "Probe",
            shortTitle: "",
            jsonApiBaseUrl: URL(string: "https://\(host)/jsonapi.php/v1/")!,
            oauth2AuthorizeUrl: URL(string: "https://\(host)/dispatch.php/api/oauth2/authorize")!,
            oauth2TokenUrl: URL(string: "https://\(host)/jsonapi.php/v1/app-connect/token")!,
            oauth2ClientId: "7",
            oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["api"],
            studipVersion: "6.3",
            features: []
        )
    }

    /// Answers every discovery with the probe instance.
    private struct StubDiscovery: InstanceDiscovering {
        func discover(_ address: InstanceAddress) async throws -> InstanceDiscovery {
            InstanceDiscovery(
                organization: AppSessionModelConnectTests.organization(id: address.id, host: address.id),
                supportsPairing: true
            )
        }
    }

    /// Tokens present or not; records sign-outs; fires the expiry and
    /// refusal handlers on demand.
    actor StubAuthService: AuthService {
        private let hasTokens: Bool
        private var handler: SessionExpirationHandler?
        private var refusedHandler: AccessRefusedHandler?
        private var isInsideHandler = false
        private(set) var loggedOutOrgs: [String] = []
        /// Whether a sign-out ran while a handler was still being waited for.
        private(set) var logoutRanInsideTheHandler = false

        init(hasTokens: Bool) {
            self.hasTokens = hasTokens
        }

        func expire(_ orgId: String) async {
            self.isInsideHandler = true
            await self.handler?(orgId)
            self.isInsideHandler = false
        }

        func refuse(
            _ orgId: String,
            _ reason: AccessRefusal,
            epoch: SessionEpoch.Token = SessionEpoch.shared.current
        ) async {
            self.isInsideHandler = true
            await self.refusedHandler?(orgId, reason, epoch)
            self.isInsideHandler = false
        }

        func authorize(organization _: Organization) async throws -> OAuth2Tokens {
            throw AuthError.userCancelled
        }

        func refresh(for _: String) async throws -> OAuth2Tokens {
            throw AuthError.invalidGrant
        }

        func currentTokens(for _: String) async throws -> OAuth2Tokens? {
            guard self.hasTokens else { return nil }
            return OAuth2Tokens(
                accessToken: "a",
                refreshToken: "r",
                expiresAt: Date().addingTimeInterval(3_600),
                scope: []
            )
        }

        func setSessionExpirationHandler(_ handler: SessionExpirationHandler?) {
            self.handler = handler
        }

        func setAccessRefusedHandler(_ handler: AccessRefusedHandler?) {
            self.refusedHandler = handler
        }

        func logout(for orgId: String) async throws {
            // Time for a handler that returned to be noticed as returned.
            for _ in 0 ..< 100 where self.isInsideHandler {
                try? await Task.sleep(for: .milliseconds(20))
            }
            if self.isInsideHandler { self.logoutRanInsideTheHandler = true }
            self.loggedOutOrgs.append(orgId)
        }
    }

    private static func dependencies(
        auth: any AuthService, spotlight: SpotlightIndexer? = nil
    ) -> AppDependencies {
        let deps = AppDependencies.makeDefault()
        return AppDependencies(
            orgDirectoryClient: deps.orgDirectoryClient,
            authService: auth,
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
            spotlightIndexer: spotlight ?? deps.spotlightIndexer,
            colorSchemeProvider: deps.colorSchemeProvider,
            mensaDataProvider: deps.mensaDataProvider,
            discoveryClient: StubDiscovery(),
            deviceIdStore: InMemoryDeviceIdStore()
        )
    }
}
