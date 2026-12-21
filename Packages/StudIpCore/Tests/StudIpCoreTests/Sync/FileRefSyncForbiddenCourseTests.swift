//
//  FileRefSyncForbiddenCourseTests.swift
//  StudIpCore / Tests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Courses the account may not read files in answer the folder list with
//  403. The service remembers them for the session, so a refresh does
//  not ask them again every time.
//

@testable import StudIpCore
import XCTest

final class FileRefSyncForbiddenCourseTests: StudIpTestCase {
    private static let orgId = "dev"
    private static let semesterId = "sem-1"
    private static let courseId = "course-no-access"
    private static let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!

    override func setUp() async throws {
        try await super.setUp()
        MockURLProtocol.reset()
        MockURLProtocol.handler = { req in
            (
                MockURLProtocol.jsonApiResponse(url: req.url!, status: 403),
                Data(#"{"errors":[{"status":"403","title":"Forbidden"}]}"#.utf8)
            )
        }
    }

    override func tearDown() async throws {
        MockURLProtocol.reset()
        try await super.tearDown()
    }

    func test_forbiddenCourse_isAskedOnlyOncePerSession() async {
        let service = self.makeService()

        await service.syncSemester(orgId: Self.orgId, semesterId: Self.semesterId, force: true)
        await service.syncSemester(orgId: Self.orgId, semesterId: Self.semesterId, force: true)

        XCTAssertEqual(Self.folderRequestCount(), 1, "a 403 course must not be asked again")
    }

    func test_forbiddenCourse_isAskedAgainAfterReset() async {
        let service = self.makeService()

        await service.syncSemester(orgId: Self.orgId, semesterId: Self.semesterId, force: true)
        await service.reset()
        await service.syncSemester(orgId: Self.orgId, semesterId: Self.semesterId, force: true)

        XCTAssertEqual(Self.folderRequestCount(), 2, "a new session re-checks the access")
    }

    private static func folderRequestCount() -> Int {
        MockURLProtocol.recordedRequests.filter { ($0.url?.path ?? "").hasSuffix("/folders") }.count
    }

    private func makeService() -> FileRefSyncService {
        FileRefSyncService(
            clientProvider: { _ in
                JsonApiClient(
                    baseURL: Self.baseURL,
                    tokenProvider: { "test-token" },
                    session: MockURLProtocol.makeSession()
                )
            },
            courseRepository: OneCourseRepository(
                course: Course(
                    id: Self.courseId,
                    orgId: Self.orgId,
                    semesterId: Self.semesterId,
                    title: "Course"
                )
            ),
            folderRepository: NoopFolderRepository(),
            fileRefRepository: NoopFileRefRepository(),
            syncOperationRepository: NoopSyncOperationRepository()
        )
    }
}

// MARK: - Stubs

private actor OneCourseRepository: CourseRepository {
    private let course: Course

    init(course: Course) {
        self.course = course
    }

    func upsert(_: Course) async throws {}
    func upsertAll(_: [Course]) async throws {}
    func find(id _: String, orgId _: String) async throws -> Course? {
        self.course
    }

    func all(forOrgId _: String) async throws -> [Course] {
        [self.course]
    }

    func forSemester(_: String, orgId _: String) async throws -> [Course] {
        [self.course]
    }

    func replaceAllForSemester(_: String, orgId _: String, with _: [Course]) async throws {}
    func updateColorGroup(_: Int, id _: String, orgId _: String) async throws {}
    func deleteAll(forOrgId _: String) async throws {}
}

private actor NoopFolderRepository: FolderRepository {
    func upsert(_: Folder) async throws {}
    func upsertAll(_: [Folder]) async throws {}
    func find(id _: String, orgId _: String) async throws -> Folder? {
        nil
    }

    func children(ofParent _: String, orgId _: String) async throws -> [Folder] {
        []
    }

    func roots(forRangeId _: String, orgId _: String) async throws -> [Folder] {
        []
    }

    func deleteAll(forOrgId _: String) async throws {}

    func pruneRange(_: String, orgId _: String, keepingIds _: Set<String>) async throws -> Set<String> {
        []
    }
}

private actor NoopFileRefRepository: FileRefRepository {
    func upsert(_: FileRef) async throws {}
    func upsertAll(_: [FileRef]) async throws {}
    func find(id _: String, orgId _: String) async throws -> FileRef? {
        nil
    }

    func forFolder(_: String, orgId _: String) async throws -> [FileRef] {
        []
    }

    func markOpened(id _: String, orgId _: String) async throws {}
    func recentlyOpened(orgId _: String, limit _: Int) async throws -> [FileRef] {
        []
    }

    func recentlyProvided(orgId _: String, limit _: Int) async throws -> [FileRef] {
        []
    }

    func uploadedByMe(userId _: String, orgId _: String, limit _: Int) async throws -> [FileRef] {
        []
    }

    func personalFiles(userId _: String, orgId _: String, limit _: Int) async throws -> [FileRef] {
        []
    }

    func deleteAll(forOrgId _: String) async throws {}
    func pruneFolder(_: String, orgId _: String, keepingIds _: Set<String>) async throws {}
}

private actor NoopSyncOperationRepository: SyncOperationRepository {
    func find(orgId _: String, resource _: SyncResource) async throws -> SyncOperation? {
        nil
    }

    func all(forOrgId _: String) async throws -> [SyncOperation] {
        []
    }

    func upsert(_: SyncOperation) async throws {}
    func deleteAll(forOrgId _: String) async throws {}
}
