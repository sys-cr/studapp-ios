//
//  FilesTabLoadingTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  What the file lists show and when they ask the server.
//

@testable import StudApp
import StudIpCore
import StudIpPlatform
import XCTest

@MainActor
final class FilesTabLoadingTests: XCTestCase {
    private static let orgId = "files-tab.example"
    private static let date = Date(timeIntervalSince1970: 1_790_000_000)
    private var controller: PersistenceController!

    override func setUp() async throws {
        try await super.setUp()
        UploadServer.reset()
        self.controller = PersistenceController(inMemory: true)
        try await CoreDataSessionStateRepository(controller: self.controller).save(SessionState(
            orgId: Self.orgId, subClaim: "u-1", loggedInAt: Self.date, lastForegroundAt: Self.date, orgSnapshot: Data()
        ))
    }

    // MARK: - Recent files

    func test_personalFiles_areShown_whenAllFilesArePersonal() async throws {
        try await self.storePersonalFile()
        let viewModel = self.makeRecentList(.personal)

        await viewModel.load()

        XCTAssertEqual(viewModel.selectedSemesterId, personalSemesterId)
        XCTAssertEqual(viewModel.visibleFiles.map(\.id), ["personal"])
    }

    func test_allSemesters_showsEverything_andSurvivesAReload() async throws {
        try await self.storePersonalFile()
        try await self.storeCourse()
        try await self.store(file: "course", folder: "f-course", rangeType: "courses", rangeId: "c-1")
        let viewModel = self.makeRecentList(.provided)
        await viewModel.load()
        XCTAssertEqual(viewModel.selectedSemesterId, "sem-1", "the current semester is the default")
        XCTAssertEqual(viewModel.visibleFiles.map(\.id), ["course"])

        viewModel.selectSemester(nil)
        XCTAssertEqual(Set(viewModel.visibleFiles.map(\.id)), ["course", "personal"])

        await viewModel.load()
        XCTAssertNil(viewModel.selectedSemesterId)
        XCTAssertEqual(Set(viewModel.visibleFiles.map(\.id)), ["course", "personal"])
    }

    /// By title every winter would come before every summer semester.
    func test_semesters_areListedNewestFirst() async throws {
        let semesters = [("a", "SoSe 2025", 0), ("b", "WiSe 2024/25", -200), ("c", "WiSe 2025/26", 200)]
        try await CoreDataSemesterRepository(controller: self.controller).upsertAll(semesters.map { id, title, day in
            let start = Self.date.addingTimeInterval(Double(day) * 86_400)
            return Semester(
                id: id, orgId: Self.orgId, title: title, start: start, end: start,
                startOfLectures: start, endOfLectures: start, isCurrent: false
            )
        })
        for (id, _, _) in semesters {
            try await CoreDataCourseRepository(controller: self.controller).upsert(Course(
                id: "c-\(id)", orgId: Self.orgId, semesterId: id, title: id
            ))
            try await self.store(file: "r-\(id)", folder: "f-\(id)", rangeType: "courses", rangeId: "c-\(id)")
        }
        let viewModel = self.makeRecentList(.provided)

        await viewModel.load()

        XCTAssertEqual(viewModel.availableSemesters.map(\.title), ["WiSe 2025/26", "SoSe 2025", "WiSe 2024/25"])
        XCTAssertEqual(viewModel.selectedSemesterId, "c")
    }

    // MARK: - All files

    func test_emptyFileCache_syncsTheSemesterOfTheCourses_andForcePullsAgain() async throws {
        try await self.storeCourse()
        let viewModel = AllFilesByCourseViewModel(
            fileRefRepository: CoreDataFileRefRepository(controller: self.controller),
            folderRepository: CoreDataFolderRepository(controller: self.controller),
            courseRepository: CoreDataCourseRepository(controller: self.controller),
            semesterRepository: CoreDataSemesterRepository(controller: self.controller),
            userProfileRepository: CoreDataUserProfileRepository(controller: self.controller),
            sessionStateRepository: CoreDataSessionStateRepository(controller: self.controller),
            fileRefSyncService: FileRefSyncService(
                clientProvider: { _ in UploadServer.client() },
                courseRepository: CoreDataCourseRepository(controller: self.controller),
                folderRepository: CoreDataFolderRepository(controller: self.controller),
                fileRefRepository: CoreDataFileRefRepository(controller: self.controller),
                syncOperationRepository: CoreDataSyncOperationRepository(controller: self.controller)
            )
        )

        await viewModel.load()
        XCTAssertEqual(viewModel.selectedSemesterId, "sem-1")
        let first = UploadServer.courseFolderRequests
        XCTAssertGreaterThan(first, 0)

        await viewModel.load()
        XCTAssertEqual(UploadServer.courseFolderRequests, first, "once per session")

        await viewModel.load(force: true)
        XCTAssertGreaterThan(UploadServer.courseFolderRequests, first)
    }

    // MARK: - Personal area

    func test_personalFolderDeletedOnTheServer_leavesTheCache() async throws {
        let folders = CoreDataFolderRepository(controller: self.controller)
        let files = CoreDataFileRefRepository(controller: self.controller)
        try await folders.upsert(self.folder("gone", rangeType: "users", rangeId: "u-1"))
        try await files.upsert(FileRef(
            id: "r-gone", orgId: Self.orgId, folderId: "gone", name: "Skript", mkdate: Self.date, chdate: Self.date
        ))
        let viewModel = FolderTreeViewModel(
            source: .userRoot(userId: "u-1"),
            folderRepository: folders,
            fileRefRepository: files,
            jsonApiClientFactory: JsonApiClientFactory(
                orgDirectory: OneOrgDirectory(), authService: SignedInAuthService(), session: UploadServer.session()
            ),
            sessionStateRepository: CoreDataSessionStateRepository(controller: self.controller)
        )

        await viewModel.load()

        let left = try await folders.roots(forRangeId: "u-1", orgId: Self.orgId)
        let orphans = try await files.forFolder("gone", orgId: Self.orgId)
        XCTAssertTrue(left.isEmpty)
        XCTAssertTrue(orphans.isEmpty)
    }

    // MARK: - Upload

    /// The listing requested before the upload lacks the new file; the
    /// folder asks again instead of showing that answer.
    func test_uploadDuringARunningLoad_showsTheNewFile() async throws {
        let folders = CoreDataFolderRepository(controller: self.controller)
        try await folders.upsert(self.folder("f1", rangeType: "courses", rangeId: "c-1", isWritable: true))
        let files = CoreDataFileRefRepository(controller: self.controller)
        let uploads = FolderUploads(service: FileUploadService(
            clientProvider: { _ in UploadServer.client() }, fileRefRepository: files
        ))
        let viewModel = FolderTreeViewModel(
            source: .subfolder(folderId: "f1"),
            folderRepository: folders,
            fileRefRepository: files,
            jsonApiClientFactory: JsonApiClientFactory(
                orgDirectory: OneOrgDirectory(), authService: SignedInAuthService(), session: UploadServer.session()
            ),
            sessionStateRepository: CoreDataSessionStateRepository(controller: self.controller),
            uploads: uploads
        )
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("files-tab-upload.pdf")
        try Data("%PDF-1.4".utf8).write(to: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }

        UploadServer.holdsFirstListing = true
        let running = Task { await viewModel.load() }
        for _ in 0 ..< 500 where UploadServer.isHoldingListing == false {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(UploadServer.isHoldingListing)

        let folder = try XCTUnwrap(viewModel.currentFolder)
        XCTAssertTrue(viewModel.canUpload)
        let uploaded = await uploads.upload(fileURL: fileURL, mimeType: "application/pdf", to: folder)
        XCTAssertEqual(uploads.storedCount, 1)
        await viewModel.loadAfterRunningLoad()
        await running.value

        XCTAssertTrue(uploaded)
        guard case let .loaded(_, fileRefs) = viewModel.viewState else { return XCTFail("not loaded") }
        XCTAssertEqual(fileRefs.map(\.id), ["r-new"])
    }

    // MARK: - Fixtures

    private func makeRecentList(_ section: RecentFilesSection) -> RecentFilesListViewModel {
        RecentFilesListViewModel(
            section: section,
            fileRefRepository: CoreDataFileRefRepository(controller: self.controller),
            folderRepository: CoreDataFolderRepository(controller: self.controller),
            courseRepository: CoreDataCourseRepository(controller: self.controller),
            semesterRepository: CoreDataSemesterRepository(controller: self.controller),
            userProfileRepository: CoreDataUserProfileRepository(controller: self.controller),
            sessionStateRepository: CoreDataSessionStateRepository(controller: self.controller)
        )
    }

    private func folder(_ id: String, rangeType: String, rangeId: String, isWritable: Bool = false) -> Folder {
        Folder(
            id: id, orgId: Self.orgId, rangeId: rangeId, rangeType: rangeType, folderType: "StandardFolder",
            name: id, isWritable: isWritable, mkdate: Self.date, chdate: Self.date
        )
    }

    private func storePersonalFile() async throws {
        try await self.store(file: "personal", folder: "f-personal", rangeType: "users", rangeId: "u-1")
    }

    private func store(file: String, folder: String, rangeType: String, rangeId: String) async throws {
        try await CoreDataFolderRepository(controller: self.controller).upsert(
            self.folder(folder, rangeType: rangeType, rangeId: rangeId)
        )
        try await CoreDataFileRefRepository(controller: self.controller).upsert(FileRef(
            id: file, orgId: Self.orgId, folderId: folder, name: file, mkdate: Self.date, chdate: Self.date
        ))
    }

    private func storeCourse() async throws {
        try await CoreDataSemesterRepository(controller: self.controller).upsertAll([Semester(
            id: "sem-1", orgId: Self.orgId, title: "Semester", start: Self.date, end: Self.date,
            startOfLectures: Self.date, endOfLectures: Self.date, isCurrent: true
        )])
        try await CoreDataCourseRepository(controller: self.controller).upsert(
            Course(id: "c-1", orgId: Self.orgId, semesterId: "sem-1", title: "Analysis")
        )
    }
}

private actor OneOrgDirectory: OrgDirectoryClient {
    func fetchOrganizations() async throws -> [Organization] {
        [Organization(
            id: "files-tab.example",
            title: "Test",
            shortTitle: "Test",
            jsonApiBaseUrl: UploadServer.baseURL,
            oauth2AuthorizeUrl: UploadServer.baseURL,
            oauth2TokenUrl: UploadServer.baseURL,
            oauth2ClientId: "test-client",
            oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: [],
            studipVersion: "6.2.0",
            features: []
        )]
    }
}

private actor SignedInAuthService: AuthService {
    func authorize(organization _: Organization) async throws -> OAuth2Tokens {
        throw AuthError.userCancelled
    }

    func refresh(for _: String) async throws -> OAuth2Tokens {
        throw AuthError.notAuthenticated
    }

    func currentTokens(for _: String) async throws -> OAuth2Tokens? {
        OAuth2Tokens(accessToken: "test-token", refreshToken: nil, expiresAt: .distantFuture, scope: [])
    }

    func setSessionExpirationHandler(_: SessionExpirationHandler?) {}

    func logout(for _: String) async throws {}
}

// MARK: - Server

/// One folder that is empty until an upload adds a file. It can hold the
/// first listing back and deliver it, still empty, after the upload.
private final class UploadServer: URLProtocol, @unchecked Sendable {
    static let baseURL = URL(string: "https://files-tab.example/jsonapi.php/v1/")!

    private static let lock = NSLock()
    private nonisolated(unsafe) static var held: UploadServer?
    private nonisolated(unsafe) static var hasUpload = false
    private nonisolated(unsafe) static var holds = false
    private nonisolated(unsafe) static var folderRequests = 0

    static func reset() {
        self.lock.withLock {
            self.held = nil
            self.hasUpload = false
            self.holds = false
            self.folderRequests = 0
        }
    }

    static var holdsFirstListing: Bool {
        get { self.lock.withLock { self.holds } }
        set { self.lock.withLock { self.holds = newValue } }
    }

    static var isHoldingListing: Bool {
        self.lock.withLock { self.held != nil }
    }

    static var courseFolderRequests: Int {
        self.lock.withLock { self.folderRequests }
    }

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [UploadServer.self]
        return URLSession(configuration: configuration)
    }

    static func client() -> JsonApiClient {
        JsonApiClient(baseURL: self.baseURL, tokenProvider: { "test-token" }, session: self.session())
    }

    override static func canInit(with _: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func stopLoading() {}

    override func startLoading() {
        let path = self.request.url?.path ?? ""
        if path.hasSuffix("/file-refs") {
            self.request.httpMethod == "POST" ? self.answerUpload() : self.answerListing()
        } else if path.hasSuffix("/users/me") {
            self.answer(#"{"data":{"type":"users","id":"u-1","attributes":{"username":"u"}}}"#)
        } else if path.hasSuffix("/users/u-1/courses") {
            self.answer(#"{"data":[{"type":"courses","id":"c-1","attributes":{"title":"Analysis"}}]}"#)
        } else {
            if path.hasSuffix("/courses/c-1/folders") { Self.lock.withLock { Self.folderRequests += 1 } }
            self.answer(#"{"data":[]}"#)
        }
    }

    private func answerUpload() {
        let held = Self.lock.withLock {
            Self.hasUpload = true
            defer { Self.held = nil }
            return Self.held
        }
        self.answer(#"{"data":\#(Self.file)}"#, status: 201)
        // Late enough that the upload's reload finds the first load running.
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { held?.answer(#"{"data":[]}"#) }
    }

    private func answerListing() {
        let (isHeld, hasUpload) = Self.lock.withLock {
            guard Self.holds else { return (false, Self.hasUpload) }
            Self.holds = false
            Self.held = self
            return (true, false)
        }
        if isHeld == false { self.answer(hasUpload ? #"{"data":[\#(Self.file)]}"# : #"{"data":[]}"#) }
    }

    private static let file = #"""
    {"type":"file-refs","id":"r-new","attributes":{"name":"new.pdf","filesize":8,"downloads":0,
    "mkdate":"2026-05-03T10:00:00+00:00","chdate":"2026-05-03T10:00:00+00:00","mime-type":"application/pdf"},
    "relationships":{"parent":{"data":{"type":"folders","id":"f1"}}}}
    """#

    private func answer(_ body: String, status: Int = 200) {
        guard let url = self.request.url,
              let response = HTTPURLResponse(
                  url: url,
                  statusCode: status,
                  httpVersion: nil,
                  headerFields: ["Content-Type": "application/vnd.api+json"]
              )
        else { return }
        self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        self.client?.urlProtocol(self, didLoad: Data(body.utf8))
        self.client?.urlProtocolDidFinishLoading(self)
    }
}
