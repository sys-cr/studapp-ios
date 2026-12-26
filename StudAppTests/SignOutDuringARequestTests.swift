//
//  SignOutDuringARequestTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The server answers after the person has signed out. The stores are
//  already empty by then and have to stay so: the next account on the
//  device must not find the profile, courses, folders or calendar key of
//  the previous one.
//

@testable import StudApp
import StudIpCore
import StudIpPlatform
import XCTest

@MainActor
final class SignOutDuringARequestTests: XCTestCase {
    private static let orgId = "sign-out.example"
    private var controller: PersistenceController!

    override func setUp() async throws {
        try await super.setUp()
        CannedServer.reset()
        CannedServer.respond(Self.server)
        self.controller = PersistenceController(inMemory: true)
    }

    override func tearDown() async throws {
        CannedServer.reset()
        try? ICalKeyStore().delete(forOrgId: Self.orgId)
        try await super.tearDown()
    }

    func test_profile() async throws {
        let profiles = CoreDataUserProfileRepository(controller: self.controller)
        let viewModel = ProfileViewModel(
            profileRepository: profiles,
            jsonApiClientFactory: CannedClientFactory.make(orgId: Self.orgId),
            sessionStateRepository: StubSession(orgId: Self.orgId)
        )

        try await self.signOut(whileRequesting: "/users/me") { await viewModel.load() }

        let stored = try await profiles.find(forOrgId: Self.orgId)
        XCTAssertNil(stored)
    }

    func test_studIpLanguage() async throws {
        let defaults = UserDefaults.standard
        let before = defaults.string(forKey: AppLanguagePreference.resolvedKey)
        defaults.removeObject(forKey: AppLanguagePreference.resolvedKey)
        defer { defaults.set(before, forKey: AppLanguagePreference.resolvedKey) }
        let sessions = CoreDataSessionStateRepository(controller: self.controller)
        try await sessions.save(Self.session(features: [UserLanguageCapability.featureKey]))
        let viewModel = ProfileViewModel(
            profileRepository: CoreDataUserProfileRepository(controller: self.controller),
            jsonApiClientFactory: CannedClientFactory.make(orgId: Self.orgId),
            sessionStateRepository: sessions
        )

        try await self.signOut(whileRequesting: UserLanguageCapability.route) { await viewModel.load() }

        XCTAssertNil(defaults.string(forKey: AppLanguagePreference.resolvedKey))
    }

    func test_courseAndSemester() async throws {
        for path in ["/courses/c1", "/semesters/s1"] {
            let courses = CoreDataCourseRepository(controller: self.controller)
            let semesters = CoreDataSemesterRepository(controller: self.controller)
            let viewModel = self.makeCourseDetail(courses: courses, semesters: semesters)

            try await self.signOut(whileRequesting: path) { await viewModel.load() }

            let storedCourses = try await courses.all(forOrgId: Self.orgId)
            let storedSemesters = try await semesters.all(forOrgId: Self.orgId)
            XCTAssertEqual(storedCourses.count, 0, path)
            XCTAssertEqual(storedSemesters.count, 0, path)
        }
    }

    func test_foldersAndFiles() async throws {
        let cases: [(source: FolderSource, path: String)] = [
            (.courseRoot(courseId: "c1"), "/courses/c1/folders"),
            (.userRoot(userId: "u1"), "/users/u1/folders"),
            (.subfolder(folderId: "f1"), "/folders/f1/file-refs")
        ]
        for (source, path) in cases {
            let folders = CoreDataFolderRepository(controller: self.controller)
            let files = CoreDataFileRefRepository(controller: self.controller)
            let viewModel = FolderTreeViewModel(
                source: source,
                folderRepository: folders,
                fileRefRepository: files,
                jsonApiClientFactory: CannedClientFactory.make(orgId: Self.orgId),
                sessionStateRepository: StubSession(orgId: Self.orgId)
            )

            try await self.signOut(whileRequesting: path) { await viewModel.load() }

            let folder = try await folders.find(id: "sub", orgId: Self.orgId)
            let file = try await files.find(id: "r1", orgId: Self.orgId)
            XCTAssertNil(folder, path)
            XCTAssertNil(file, path)
        }
    }

    func test_calendarKey() async {
        let store = ICalKeyStore()
        let request = Gate()
        let viewModel = CalendarSubscribeViewModel(
            icalKeyStore: store,
            sessionStateRepository: StubSession(orgId: Self.orgId),
            fetchSubscription: { _ in
                await request.wait()
                return .key(IcalSubscription(key: "abcdef123456", subscribeUrl: nil))
            }
        )
        await viewModel.bind(orgId: Self.orgId)
        let subscription = Task { await viewModel.subscriptionFromStudIp() }
        while viewModel.isWorking == false {
            await Task.yield()
        }

        SessionEpoch.shared.advance()
        await request.open()
        let url = await subscription.value

        XCTAssertNil(url)
        XCTAssertEqual(viewModel.key, "")
        XCTAssertNil(store.load(forOrgId: Self.orgId))
    }

    func test_dataExport_writesNoFile() async throws {
        let bundle = ExportBundle(
            version: DSGVODataExporter.formatVersion,
            exportedAt: Date(),
            orgId: Self.orgId,
            userProfile: nil,
            courseMemberships: [],
            messages: [],
            openedFiles: [],
            appSettings: ExportedAppSettings(matomoOptIn: false)
        )
        let epoch = SessionEpoch.shared.current
        SessionEpoch.shared.advance()

        do {
            let url = try await DSGVOExportFileWriter.makeFile(
                bundle: bundle, format: .json, orgId: Self.orgId, epoch: epoch, onProgress: { _ in }
            )
            try? FileManager.default.removeItem(at: url)
            XCTFail("wrote \(url.lastPathComponent)")
        } catch is CancellationError {}
    }

    // MARK: - Fixtures

    private static func session(features: Set<String>) throws -> SessionState {
        let organization = Organization(
            id: self.orgId,
            title: "Universität Musterstadt",
            shortTitle: "UMS",
            jsonApiBaseUrl: URL(string: "https://hs.example/jsonapi.php/v1/")!,
            oauth2AuthorizeUrl: URL(string: "https://hs.example/dispatch.php/api/oauth2/authorize")!,
            oauth2TokenUrl: URL(string: "https://hs.example/jsonapi.php/v1/app-connect/token")!,
            oauth2ClientId: "7",
            oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["api"],
            studipVersion: "6.2",
            features: features
        )
        return try SessionState(
            orgId: self.orgId, loggedInAt: Date(), lastForegroundAt: Date(),
            orgSnapshot: JSONEncoder().encode(organization)
        )
    }

    private nonisolated static func server(_ request: URLRequest) -> CannedServer.Reply {
        let text = CannedServer.text(request)
        let dates = #""mkdate":"2026-05-03T10:00:00+00:00","chdate":"2026-05-03T10:00:00+00:00""#
        let answers = [
            ("/users/me", #"{"data":{"type":"users","id":"u1","attributes":{"username":"u"}}}"#),
            (UserLanguageCapability.route, #"{"data":{"language":"en_GB"}}"#),
            (
                "/file-refs",
                #"{"data":[{"type":"file-refs","id":"r1","attributes":{"name":"Skript.pdf","filesize":1,"#
                    + #""downloads":0,\#(dates),"mime-type":"application/pdf"},"#
                    + #""relationships":{"parent":{"data":{"type":"folders","id":"f1"}}}}]}"#
            ),
            (
                "/folders",
                #"{"data":[{"type":"folders","id":"sub","attributes":{"name":"Skripte","#
                    + #""folder-type":"StandardFolder","is-readable":true,"is-writable":false,"is-empty":false,"#
                    + #"\#(dates)}}]}"#
            ),
            (
                "/semesters/s1",
                #"{"data":{"type":"semesters","id":"s1","attributes":{"title":"WiSe","token":"","#
                    + #""start":"2026-10-01T00:00:00+02:00","end":"2027-03-31T23:59:59+02:00","#
                    + #""start-of-lectures":"2026-10-12T00:00:00+02:00","end-of-lectures":"2027-02-05T23:59:59+01:00","#
                    + #""visible":true,"is-current":true}}}"#
            ),
            (
                "/courses/c1?",
                #"{"data":{"type":"courses","id":"c1","attributes":{"title":"Analysis","course-type":1},"#
                    + #""relationships":{"start-semester":{"data":{"type":"semesters","id":"s1"}}}}}"#
            )
        ]
        return CannedServer.Reply(json: answers.first { text.contains($0.0) }?.1 ?? #"{"data":[]}"#)
    }

    /// Runs `load`, ends the session and empties the stores while its request
    /// for `path` waits.
    private func signOut(whileRequesting path: String, load: @escaping @MainActor () async -> Void) async throws {
        CannedServer.hold(path)
        let running = Task { await load() }
        await CannedServer.waitForRequest(containing: path)
        XCTAssertGreaterThan(CannedServer.requestCount(containing: path), 0)
        SessionEpoch.shared.advance()
        try await self.controller.deleteAllData(forOrgId: Self.orgId)
        CannedServer.release(path)
        await running.value
    }

    private func makeCourseDetail(
        courses: CoreDataCourseRepository,
        semesters: CoreDataSemesterRepository
    ) -> CourseDetailViewModel {
        let events = CoreDataEventRepository(controller: self.controller)
        return CourseDetailViewModel(
            courseId: "c1",
            courseRepository: courses,
            semesterRepository: semesters,
            eventRepository: events,
            eventSyncService: EventSyncService(clientProvider: { _ in CannedServer.client() }, repository: events),
            jsonApiClientFactory: CannedClientFactory.make(orgId: Self.orgId),
            sessionStateRepository: StubSession(orgId: Self.orgId)
        )
    }
}
