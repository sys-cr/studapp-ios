//
//  HomeAfterSignInTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The overview fills after a sign-in without a visit to another tab: the
//  files tile once, with no file requests on later cold starts, and the
//  course tile as soon as the course list is there.
//

@testable import StudApp
import StudIpCore
import StudIpPlatform
import XCTest

@MainActor
final class HomeAfterSignInTests: XCTestCase {
    private static let orgId = "home-files-probe.example"
    private let deps = AppDependencies.makeDefault()

    override func setUp() async throws {
        try await super.setUp()
        FileServer.reset()
        try await self.deps.persistenceController.deleteAllData(forOrgId: Self.orgId)
        let now = Date()
        try await self.deps.sessionStateRepository.save(SessionState(
            orgId: Self.orgId, loggedInAt: now, lastForegroundAt: now, orgSnapshot: Data()
        ))
    }

    override func tearDown() async throws {
        FileServer.reset()
        try? await self.deps.sessionStateRepository.clearCurrentSession()
        try? await self.deps.persistenceController.deleteAllData(forOrgId: Self.orgId)
        try await super.tearDown()
    }

    func test_firstStart_fillsTheTile_onceTheCoursesAreThere() async {
        let viewModel = self.makeViewModel()

        await viewModel.loadFilesAfterSignIn(courses: self.storeCourses())

        XCTAssertEqual(viewModel.state.recentFiles.map(\.title), ["Skript.pdf"])
        XCTAssertFalse(viewModel.state.isLoadingFiles)
    }

    func test_laterStart_sendsNoFileRequests() async {
        await self.makeViewModel().loadFilesAfterSignIn(courses: self.storeCourses())
        let requests = FileServer.requestCount
        XCTAssertGreaterThan(requests, 0)

        await self.makeViewModel().loadFilesAfterSignIn(courses: Task {})

        XCTAssertEqual(FileServer.requestCount, requests)
    }

    func test_failedFetch_endsLoading_andIsTriedAgainOnTheNextStart() async {
        FileServer.isOffline = true
        let viewModel = self.makeViewModel()
        await viewModel.loadFilesAfterSignIn(courses: self.storeCourses())
        XCTAssertTrue(viewModel.state.recentFiles.isEmpty)
        XCTAssertFalse(viewModel.state.isLoadingFiles)

        FileServer.isOffline = false
        let next = self.makeViewModel()
        await next.loadFilesAfterSignIn(courses: Task {})
        XCTAssertEqual(next.state.recentFiles.map(\.title), ["Skript.pdf"])
    }

    func test_courseTile_fillsOnceTheCoursesAreThere() async {
        let viewModel = self.makeViewModel()
        await viewModel.reloadCourseCatalogue()
        XCTAssertNil(viewModel.state.currentCourse)

        await self.storeCourses().value
        await viewModel.reloadCourseCatalogue()

        XCTAssertEqual(viewModel.state.currentCourse?.title, "Analysis")
    }

    // MARK: - Wiring

    /// Stands for the course load of the cold start.
    private func storeCourses() -> Task<Void, Never> {
        Task { [deps] in
            let now = Date()
            try? await deps.semesterRepository.upsertAll([Semester(
                id: "sem-1",
                orgId: Self.orgId,
                title: "Semester",
                start: now,
                end: now,
                startOfLectures: now,
                endOfLectures: now,
                isCurrent: true
            )])
            try? await deps.courseRepository.replaceAllForSemester("sem-1", orgId: Self.orgId, with: [
                Course(id: "c-1", orgId: Self.orgId, semesterId: "sem-1", title: "Analysis")
            ])
        }
    }

    private func makeViewModel() -> HomeCoverViewModel {
        var base = URLComponents()
        base.scheme = "https"
        base.host = Self.orgId
        base.path = "/jsonapi.php/v1/"
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FileServer.self]
        let session = URLSession(configuration: configuration)
        return HomeCoverViewModel(
            eventRepository: self.deps.eventRepository,
            announcementRepository: self.deps.announcementRepository,
            announcementSyncService: self.deps.announcementSyncService,
            messageRepository: self.deps.messageRepository,
            fileRefRepository: self.deps.fileRefRepository,
            userProfileRepository: self.deps.userProfileRepository,
            sessionStateRepository: self.deps.sessionStateRepository,
            fileRefSyncService: FileRefSyncService(
                clientProvider: { [url = base.url] _ in
                    guard let url else { throw URLError(.badURL) }
                    return JsonApiClient(
                        baseURL: url,
                        tokenProvider: { "test-token" },
                        session: session
                    )
                },
                courseRepository: self.deps.courseRepository,
                folderRepository: self.deps.folderRepository,
                fileRefRepository: self.deps.fileRefRepository,
                syncOperationRepository: self.deps.syncOperationRepository
            ),
            semesterRepository: self.deps.semesterRepository,
            courseRepository: self.deps.courseRepository
        )
    }
}

// MARK: - Server

/// Answers the requests of one course with one folder and one file.
private final class FileServer: URLProtocol {
    nonisolated(unsafe) static var isOffline = false
    private(set) nonisolated(unsafe) static var requestCount = 0

    static func reset() {
        self.isOffline = false
        self.requestCount = 0
    }

    override static func canInit(with _: URLRequest) -> Bool {
        true
    }

    override static func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        Self.requestCount += 1
        guard Self.isOffline == false, let url = self.request.url,
              let response = HTTPURLResponse(
                  url: url,
                  statusCode: 200,
                  httpVersion: nil,
                  headerFields: ["Content-Type": "application/vnd.api+json"]
              )
        else {
            self.client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        self.client?.urlProtocol(self, didLoad: Data(Self.body(for: url.path).utf8))
        self.client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func body(for path: String) -> String {
        if path.hasSuffix("/users/me") {
            return #"{"data":{"type":"users","id":"u-1","attributes":{"username":"u"}}}"#
        }
        if path.hasSuffix("/folders") {
            return #"""
            {"data":[{"type":"folders","id":"f-1",
            "attributes":{"name":"Allgemein","folder-type":"RootFolder",
            "is-readable":true,"is-writable":false,"is-empty":false,
            "mkdate":"2026-05-03T10:00:00+00:00","chdate":"2026-05-03T10:00:00+00:00"}}]}
            """#
        }
        if path.hasSuffix("/file-refs") {
            return #"""
            {"data":[{"type":"file-refs","id":"r-1","attributes":{"name":"Skript.pdf","filesize":12,"downloads":0,
            "mkdate":"2026-05-03T10:00:00+00:00","chdate":"2026-05-03T10:00:00+00:00",
            "mime-type":"application/pdf"},
            "relationships":{"parent":{"data":{"type":"folders","id":"f-1"}}}}]}
            """#
        }
        return #"{"data":[]}"#
    }
}
