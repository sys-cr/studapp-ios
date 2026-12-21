//
//  FileRefSyncOwnCoursesTests.swift
//  StudIpCore / Tests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The course cache also holds courses the user only opened in the
//  directory. They carry a semester like any other, so a semester-wide
//  crawl would earn a 403. The file sync syncs the user's own courses.
//

@testable import StudIpCore
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
import XCTest

final class FileRefSyncOwnCoursesTests: StudIpTestCase {
    private static let orgId = "dev"
    private static let semesterId = "sem-1"
    private static let userId = "u-1"
    private static let ownCourseId = "course-own"
    private static let browsedCourseId = "course-browsed"
    private static let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!

    override func setUp() async throws {
        try await super.setUp()
        MockURLProtocol.reset()
    }

    override func tearDown() async throws {
        MockURLProtocol.reset()
        try await super.tearDown()
    }

    func test_syncSemester_skipsCoursesTheUserIsNotAMemberOf() async {
        MockURLProtocol.handler = Self.router(memberships: Self.membershipsJson)

        await self.makeService().syncSemester(orgId: Self.orgId, semesterId: Self.semesterId, force: true)

        XCTAssertEqual(Self.folderRequests(), [Self.ownCourseId], "only the user's own course is crawled")
    }

    func test_syncSemester_fallsBackToTheCachedSet_whenMembershipsFail() async {
        MockURLProtocol.handler = Self.router(memberships: nil)

        await self.makeService().syncSemester(orgId: Self.orgId, semesterId: Self.semesterId, force: true)

        XCTAssertEqual(
            Set(Self.folderRequests()),
            [Self.ownCourseId, Self.browsedCourseId],
            "without the membership list the sync must not skip everything"
        )
    }

    /// Course ids of the `/courses/{id}/folders` calls that went out.
    private static func folderRequests() -> [String] {
        MockURLProtocol.recordedRequests.compactMap { request in
            let parts = (request.url?.path ?? "").split(separator: "/")
            guard parts.last == "folders", parts.count >= 2 else { return nil }
            return String(parts[parts.count - 2])
        }
    }

    private static func router(memberships: String?) -> @Sendable (URLRequest) -> (HTTPURLResponse, Data) {
        { request in
            let url = request.url!
            let path = url.path
            if path.hasSuffix("/users/me") {
                return (MockURLProtocol.jsonApiResponse(url: url, status: 200), Data(self.usersMeJson.utf8))
            }
            if path.hasSuffix("/course-memberships") {
                guard let memberships else {
                    return (MockURLProtocol.jsonApiResponse(url: url, status: 500), Data(#"{"errors":[]}"#.utf8))
                }
                return (MockURLProtocol.jsonApiResponse(url: url, status: 200), Data(memberships.utf8))
            }
            return (MockURLProtocol.jsonApiResponse(url: url, status: 200), Data(#"{"data":[]}"#.utf8))
        }
    }

    private static let usersMeJson = #"{"data":{"type":"users","id":"u-1","attributes":{"username":"u"}}}"#

    private static var membershipsJson: String {
        "{\"data\":[{\"type\":\"course-memberships\",\"id\":\"\(ownCourseId)_\(userId)\",\"attributes\":{}}]}"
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
            courseRepository: TwoCourseRepository(
                courses: [Self.ownCourseId, Self.browsedCourseId].map {
                    Course(id: $0, orgId: Self.orgId, semesterId: Self.semesterId, title: $0)
                }
            ),
            folderRepository: SilentFolderRepository(),
            fileRefRepository: SilentFileRefRepository(),
            syncOperationRepository: SilentSyncOperationRepository()
        )
    }
}

// MARK: - Stubs

private actor TwoCourseRepository: CourseRepository {
    private let courses: [Course]

    init(courses: [Course]) {
        self.courses = courses
    }

    func upsert(_: Course) async throws {}
    func upsertAll(_: [Course]) async throws {}
    func find(id: String, orgId _: String) async throws -> Course? {
        self.courses.first { $0.id == id }
    }

    func all(forOrgId _: String) async throws -> [Course] {
        self.courses
    }

    func forSemester(_: String, orgId _: String) async throws -> [Course] {
        self.courses
    }

    func replaceAllForSemester(_: String, orgId _: String, with _: [Course]) async throws {}
    func updateColorGroup(_: Int, id _: String, orgId _: String) async throws {}
    func deleteAll(forOrgId _: String) async throws {}
}

private actor SilentFolderRepository: FolderRepository {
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

private actor SilentFileRefRepository: FileRefRepository {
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

private actor SilentSyncOperationRepository: SyncOperationRepository {
    func find(orgId _: String, resource _: SyncResource) async throws -> SyncOperation? {
        nil
    }

    func all(forOrgId _: String) async throws -> [SyncOperation] {
        []
    }

    func upsert(_: SyncOperation) async throws {}
    func deleteAll(forOrgId _: String) async throws {}
}
