//
//  AnnouncementSyncServiceTests.swift
//  StudIpCoreTests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests against ``AnnouncementSyncService``.
//
//  Branches per sync run:
//    1. `users/me` – resolves the current user id
//    2. `users/{id}/news` – personal / received feed
//    3. `studip/news` – system-wide start-page announcements
//        (tolerates a missing route)
//    4. `users/{id}/courses` + `courses/{id}/news` (parallel, capped) –
//        per-course news for every enrolled course
//
//  The `MockURLProtocol.handler` dispatches on the request URL. Errors
//  on individual branches are swallowed by design – the service must
//  finish even when a single course returns 403.
//

@testable import StudIpCore
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
import XCTest

final class AnnouncementSyncServiceTests: StudIpTestCase {
    private static let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!
    private static let orgId = "dev"
    private static let userId = "u-1"

    override func setUp() async throws {
        try await super.setUp()
        MockURLProtocol.reset()
    }

    override func tearDown() async throws {
        MockURLProtocol.reset()
        try await super.tearDown()
    }

    // MARK: - Happy path

    func test_syncAggregated_persistsGlobalAndCourseScopedNews() async throws {
        MockURLProtocol.handler = Self.makeRouter(
            globalNews: Self.globalNewsJson,
            courseRoster: Self.coursesJson,
            perCourseNews: [
                "c-101": Self.courseNewsJson(id: "n-c101-1", topic: "Übungsblatt 04"),
                "c-202": Self.courseNewsJson(id: "n-c202-1", topic: "Klausur-Termin")
            ]
        )

        let repo = InMemoryAnnouncementRepository()
        let service = AnnouncementSyncService(
            clientProvider: { _ in Self.makeClient() },
            repository: repo
        )

        await service.syncAggregated(orgId: Self.orgId)

        let stored = try await repo.all(forOrgId: Self.orgId)
        XCTAssertEqual(stored.count, 3, "1 global + 1 from c-101 + 1 from c-202")
        XCTAssertTrue(stored.contains(where: { $0.id == "n-global-1" && $0.seminarId == nil }))
        XCTAssertTrue(stored.contains(where: { $0.id == "n-c101-1" && $0.seminarId == "c-101" }))
        XCTAssertTrue(stored.contains(where: { $0.id == "n-c202-1" && $0.seminarId == "c-202" }))
    }

    /// One news item published in two courses (and visible in the user
    /// feed) arrives three times. Stored one after another, the last branch
    /// would decide its course – or wipe it with the feed's `nil`. The run
    /// keeps every assignment.
    func test_syncAggregated_multiAssignedNews_keepsEveryCourse() async throws {
        let shared = Self.courseNewsJson(id: "n-shared", topic: "Gemeinsame Klausur")
        MockURLProtocol.handler = Self.makeRouter(
            globalNews: shared,
            courseRoster: Self.coursesJson,
            perCourseNews: ["c-101": shared, "c-202": shared]
        )
        let repo = InMemoryAnnouncementRepository()
        let service = AnnouncementSyncService(clientProvider: { _ in Self.makeClient() }, repository: repo)

        await service.syncAggregated(orgId: Self.orgId)

        let found = try await repo.find(id: "n-shared", orgId: Self.orgId)
        let stored = try XCTUnwrap(found)
        XCTAssertEqual(stored.courseIds, ["c-101", "c-202"])
        XCTAssertNotNil(stored.seminarId, "the user feed's nil must not replace the course")
    }

    // MARK: - System-wide (start-page) announcements

    func test_syncAggregated_persistsSystemWideNews_fromStudipNews() async throws {
        // Personal feed carries only an old item; the current institution-
        // wide notice lives on `studip/news`. Both must be persisted, and
        // the system-wide one is global (no seminar context).
        MockURLProtocol.handler = Self.makeRouter(
            globalNews: Self.globalNewsJson,
            systemNews: Self.systemNewsJson,
            courseRoster: Self.emptyCollectionJson
        )

        let repo = InMemoryAnnouncementRepository()
        let service = AnnouncementSyncService(
            clientProvider: { _ in Self.makeClient() },
            repository: repo
        )

        await service.syncAggregated(orgId: Self.orgId)

        let stored = try await repo.all(forOrgId: Self.orgId)
        XCTAssertTrue(
            stored.contains(where: { $0.id == "n-system-1" && $0.seminarId == nil }),
            "System-wide announcement from studip/news must be persisted as global news"
        )
        XCTAssertTrue(stored.contains(where: { $0.id == "n-global-1" }))
    }

    func test_syncAggregated_studipNewsRouteMissing_isTolerated() async throws {
        // A server that does not expose `studip/news` (404) must not fail
        // the aggregation – the other branches still persist.
        MockURLProtocol.handler = Self.makeRouter(
            globalNews: Self.globalNewsJson,
            systemNewsStatus: 404,
            courseRoster: Self.coursesJson,
            perCourseNews: ["c-101": Self.courseNewsJson(id: "n-c101-1", topic: "Übungsblatt")]
        )

        let repo = InMemoryAnnouncementRepository()
        let service = AnnouncementSyncService(
            clientProvider: { _ in Self.makeClient() },
            repository: repo
        )

        await service.syncAggregated(orgId: Self.orgId)

        let stored = try await repo.all(forOrgId: Self.orgId)
        XCTAssertTrue(stored.contains(where: { $0.id == "n-global-1" }))
        XCTAssertTrue(stored.contains(where: { $0.id == "n-c101-1" }))
    }

    // MARK: - Best-effort: one failing course must not tank the others

    func test_syncAggregated_oneCourseForbidden_otherBranchesPersist() async throws {
        MockURLProtocol.handler = Self.makeRouter(
            globalNews: Self.globalNewsJson,
            courseRoster: Self.coursesJson,
            perCourseNews: ["c-101": Self.courseNewsJson(id: "n-c101-1", topic: "Survives")],
            perCourseStatus: ["c-202": 403]
        )

        let repo = InMemoryAnnouncementRepository()
        let service = AnnouncementSyncService(
            clientProvider: { _ in Self.makeClient() },
            repository: repo
        )

        await service.syncAggregated(orgId: Self.orgId)

        let stored = try await repo.all(forOrgId: Self.orgId)
        XCTAssertEqual(stored.count, 2, "global + c-101 – c-202 swallowed at 403")
        XCTAssertTrue(stored.contains(where: { $0.id == "n-global-1" }))
        XCTAssertTrue(stored.contains(where: { $0.id == "n-c101-1" }))
        XCTAssertFalse(stored.contains(where: { $0.seminarId == "c-202" }))
    }

    // MARK: - Server-side deletions

    private static func staleAnnouncement() -> Announcement {
        Announcement(
            id: "n-deleted", orgId: self.orgId, seminarId: nil, topic: "Deleted on server",
            bodyHtml: "", bodyPlain: "", mkdate: .distantPast, chdate: .distantPast, expire: nil
        )
    }

    func test_fullFetch_allBranchesSucceed_removesRowsDeletedOnServer() async throws {
        MockURLProtocol.handler = Self.makeRouter(globalNews: Self.globalNewsJson, courseRoster: Self.coursesJson)
        let repo = InMemoryAnnouncementRepository()
        try await repo.upsert(Self.staleAnnouncement())
        let ops = InMemorySyncOperationRepository()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let service = AnnouncementSyncService(
            clientProvider: { _ in Self.makeClient() }, repository: repo, syncOperationRepository: ops, now: { now }
        )

        await service.syncAggregated(orgId: Self.orgId)

        let ids = try await repo.all(forOrgId: Self.orgId).map(\.id)
        XCTAssertFalse(ids.contains("n-deleted"))
        XCTAssertTrue(ids.contains("n-global-1"))
        let stamp = try await ops.find(orgId: Self.orgId, resource: .news)
        XCTAssertEqual(stamp?.lastFullSyncAt, now)
    }

    func test_fullFetch_partialFailure_deletesNothing() async throws {
        MockURLProtocol.handler = Self.makeRouter(
            globalNews: Self.globalNewsJson,
            courseRoster: Self.coursesJson,
            perCourseStatus: ["c-202": 500]
        )
        let repo = InMemoryAnnouncementRepository()
        try await repo.upsert(Self.staleAnnouncement())
        let ops = InMemorySyncOperationRepository()
        let service = AnnouncementSyncService(
            clientProvider: { _ in Self.makeClient() }, repository: repo, syncOperationRepository: ops
        )

        await service.syncAggregated(orgId: Self.orgId)

        let ids = try await repo.all(forOrgId: Self.orgId).map(\.id)
        XCTAssertTrue(ids.contains("n-deleted"), "a partial result must never delete cached rows")
        XCTAssertTrue(ids.contains("n-global-1"), "fetched rows are still upserted")
        let stamp = try await ops.find(orgId: Self.orgId, resource: .news)
        XCTAssertNil(stamp, "no watermark after a partial failure")
    }

    /// A course that refuses its news does so on every run; counted as a
    /// failure, no sync would ever be complete.
    func test_fullFetch_courseRefusesItsNews_isComplete() async throws {
        for status in [403, 404] {
            MockURLProtocol.handler = Self.makeRouter(
                courseRoster: Self.coursesJson,
                perCourseStatus: ["c-202": status]
            )
            let ops = InMemorySyncOperationRepository()
            let service = AnnouncementSyncService(
                clientProvider: { _ in Self.makeClient() },
                repository: InMemoryAnnouncementRepository(),
                syncOperationRepository: ops
            )

            await service.syncAggregated(orgId: Self.orgId)

            let stamp = try await ops.find(orgId: Self.orgId, resource: .news)
            XCTAssertNotNil(stamp?.lastSuccessAt, "status \(status)")
        }
    }

    func test_deltaFetch_withinInterval_onlyUpserts() async throws {
        MockURLProtocol.handler = Self.makeRouter(globalNews: Self.globalNewsJson)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let repo = InMemoryAnnouncementRepository()
        try await repo.upsert(Self.staleAnnouncement())
        let ops = InMemorySyncOperationRepository()
        try await ops.upsert(SyncOperation(
            orgId: Self.orgId, resource: .news,
            lastSuccessAt: now.addingTimeInterval(-600), lastAttemptAt: now.addingTimeInterval(-600),
            lastFullSyncAt: now.addingTimeInterval(-3_600)
        ))
        let service = AnnouncementSyncService(
            clientProvider: { _ in Self.makeClient() }, repository: repo, syncOperationRepository: ops, now: { now }
        )

        await service.syncAggregated(orgId: Self.orgId)

        let ids = try await repo.all(forOrgId: Self.orgId).map(\.id)
        XCTAssertTrue(ids.contains("n-deleted"), "a delta fetch cannot express deletions")
        let stamp = try await ops.find(orgId: Self.orgId, resource: .news)
        XCTAssertEqual(stamp?.lastSuccessAt, now)
        XCTAssertEqual(stamp?.lastFullSyncAt, now.addingTimeInterval(-3_600))
        let usedFilter = MockURLProtocol.recordedRequests.contains { $0.url?.query?.contains("updated_since") == true }
        XCTAssertTrue(usedFilter)
    }

    func test_deltaFetch_filterRefused_asksOnceThenFetchesEverything() async throws {
        let orgId = "org-filter-refused"
        await SyncCapabilityStore.shared.clear(orgId: orgId)
        let router = Self.makeRouter(globalNews: Self.globalNewsJson, courseRoster: Self.coursesJson)
        MockURLProtocol.handler = { request in
            guard request.url?.query?.contains("updated_since") == true, let url = request.url else {
                return try router(request)
            }
            let refusal = #"{"errors":[{"status":"400","title":"Filter parameter updated_since is not allowed."}]}"#
            return Self.respond(url: url, body: refusal, status: 400)
        }
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let repo = InMemoryAnnouncementRepository()
        let ops = InMemorySyncOperationRepository()
        try await ops.upsert(SyncOperation(
            orgId: orgId, resource: .news,
            lastSuccessAt: now.addingTimeInterval(-600), lastAttemptAt: now.addingTimeInterval(-600),
            lastFullSyncAt: now.addingTimeInterval(-3_600)
        ))
        let service = AnnouncementSyncService(
            clientProvider: { _ in Self.makeClient() }, repository: repo, syncOperationRepository: ops, now: { now }
        )

        await service.syncAggregated(orgId: orgId)
        await SyncCapabilityStore.shared.clear(orgId: orgId)

        let urls = MockURLProtocol.recordedRequests.compactMap(\.url)
        let filtered = urls.filter { $0.query?.contains("updated_since") == true }
        XCTAssertEqual(filtered.count, 1, "one refusal answers for every news route")
        XCTAssertEqual(filtered.first?.path.contains("/users/"), true)
        XCTAssertTrue(urls.contains { $0.path.contains("/courses/") && $0.path.hasSuffix("/news") })
        let stamp = try await ops.find(orgId: orgId, resource: .news)
        XCTAssertEqual(stamp?.lastFullSyncAt, now, "the retry without the filter is the full fetch")
    }

    // MARK: - Single-course path

    func test_syncSingleCourse_persistsCourseNews_andErrorsPropagate() async throws {
        MockURLProtocol.handler = Self.makeRouter(
            perCourseNews: ["c-303": Self.courseNewsJson(id: "n-c303-1", topic: "Wiki-Update")]
        )

        let repo = InMemoryAnnouncementRepository()
        let service = AnnouncementSyncService(
            clientProvider: { _ in Self.makeClient() },
            repository: repo
        )

        try await service.syncSingleCourse(seminarId: "c-303", orgId: Self.orgId)

        let stored = try await repo.all(forOrgId: Self.orgId)
        XCTAssertEqual(stored.count, 1)
        XCTAssertEqual(stored.first?.seminarId, "c-303")
    }

    func test_syncSingleCourse_throws_onServerError() async throws {
        MockURLProtocol.handler = Self.makeRouter(perCourseStatus: ["c-404": 500])

        let repo = InMemoryAnnouncementRepository()
        let service = AnnouncementSyncService(
            clientProvider: { _ in Self.makeClient() },
            repository: repo
        )

        do {
            try await service.syncSingleCourse(seminarId: "c-404", orgId: Self.orgId)
            XCTFail("Expected JsonApiError on 500")
        } catch is JsonApiError {
            // expected
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    // MARK: - Routing helper

    /// Builds a `MockURLProtocol.handler` that dispatches by URL path.
    /// Endpoints supported:
    ///   - `/users/me`              → user resource for `userId`
    ///   - `/users/{id}/news`       → `globalNews` (personal feed; or empty)
    ///   - `/studip/news`           → `systemNews`, or `systemNewsStatus`
    ///                                 to inject a non-200 status; defaults
    ///                                 to an empty collection.
    ///   - `/users/{id}/courses`    → `courseRoster` (or empty list)
    ///   - `/courses/{cid}/news`    → `perCourseNews[cid]`, or
    ///                                 `perCourseStatus[cid]` to inject
    ///                                 a non-200 status for that branch.
    private static func makeRouter(
        globalNews: String? = nil,
        systemNews: String? = nil,
        systemNewsStatus: Int? = nil,
        courseRoster: String? = nil,
        perCourseNews: [String: String] = [:],
        perCourseStatus: [String: Int] = [:]
    ) -> @Sendable (URLRequest) -> (HTTPURLResponse, Data) {
        { req in
            guard let url = req.url else {
                return (
                    HTTPURLResponse(url: Self.baseURL, statusCode: 500, httpVersion: nil, headerFields: nil)!,
                    Data()
                )
            }
            let path = url.path

            if path.hasSuffix("/users/me") {
                return (
                    MockURLProtocol.jsonApiResponse(url: url, status: 200),
                    Data(Self.usersMeJson.utf8)
                )
            }
            if path.hasSuffix("/studip/news") {
                if let status = systemNewsStatus {
                    return Self.respond(url: url, body: #"{"errors":[{"status":"\#(status)"}]}"#, status: status)
                }
                return Self.respond(url: url, body: systemNews ?? Self.emptyCollectionJson, status: 200)
            }
            if path.hasSuffix("/users/\(Self.userId)/news") {
                return Self.respond(
                    url: url,
                    body: globalNews ?? Self.emptyCollectionJson,
                    status: 200
                )
            }
            if path.hasSuffix("/users/\(Self.userId)/courses") {
                return Self.respond(
                    url: url,
                    body: courseRoster ?? Self.emptyCollectionJson,
                    status: 200
                )
            }
            if let courseId = Self.courseIdFromNewsPath(path) {
                if let status = perCourseStatus[courseId] {
                    return Self.respond(
                        url: url,
                        body: #"{"errors":[{"status":"\#(status)"}]}"#,
                        status: status
                    )
                }
                if let body = perCourseNews[courseId] {
                    return Self.respond(url: url, body: body, status: 200)
                }
                return Self.respond(url: url, body: Self.emptyCollectionJson, status: 200)
            }
            return Self.respond(url: url, body: #"{"errors":[{"status":"404"}]}"#, status: 404)
        }
    }

    private static func respond(url: URL, body: String, status: Int) -> (HTTPURLResponse, Data) {
        (MockURLProtocol.jsonApiResponse(url: url, status: status), Data(body.utf8))
    }

    /// Extracts the course id from `/courses/<id>/news` paths, returning
    /// `nil` for anything that does not match.
    private static func courseIdFromNewsPath(_ path: String) -> String? {
        // Range / regex deliberately simple – only the structural anchor
        // `/courses/<x>/news` matters; we do not need to parse query.
        guard let range = path.range(of: #"/courses/([^/]+)/news"#, options: .regularExpression)
        else { return nil }
        let slice = path[range]
        let parts = slice.split(separator: "/")
        // Expected: ["courses", "<id>", "news"]
        guard parts.count == 3 else { return nil }
        return String(parts[1])
    }

    private static func makeClient() -> JsonApiClient {
        JsonApiClient(
            baseURL: self.baseURL,
            tokenProvider: { "test-token" },
            session: MockURLProtocol.makeSession()
        )
    }

    // MARK: - Fixtures

    private static let usersMeJson = #"""
    {
      "data": {
        "type": "users",
        "id": "u-1",
        "attributes": {
          "username": "dev_student",
          "formatted-name": "Dev Student"
        }
      }
    }
    """#

    private static let emptyCollectionJson = #"""
    { "data": [], "links": { "self": "https://hs.example/jsonapi.php/v1/", "next": null } }
    """#

    private static let globalNewsJson = #"""
    {
      "data": [
        {
          "type": "news",
          "id": "n-global-1",
          "attributes": {
            "title": "Servicemeldung der Hochschule",
            "content": "<p>Mensa heute 12–14 Uhr geschlossen.</p>",
            "mkdate": "2026-05-12T08:00:00Z",
            "chdate": "2026-05-12T08:00:00Z"
          }
        }
      ],
      "links": {
        "self": "https://hs.example/jsonapi.php/v1/users/u-1/news",
        "next": null
      }
    }
    """#

    /// A current, institution-wide announcement served by `studip/news`.
    private static let systemNewsJson = #"""
    {
      "data": [
        {
          "type": "news",
          "id": "n-system-1",
          "attributes": {
            "title": "Wartungsarbeiten am Wochenende",
            "content": "<p>Stud.IP ist am Samstag kurz nicht erreichbar.</p>",
            "mkdate": "2026-07-20T09:00:00Z",
            "chdate": "2026-07-20T09:00:00Z"
          }
        }
      ],
      "links": {
        "self": "https://hs.example/jsonapi.php/v1/studip/news",
        "next": null
      }
    }
    """#

    /// Two enrolled courses – `c-101` and `c-202`. Minimal viable
    /// CourseResource shape: `course-type` is required (Int, no default).
    private static let coursesJson = #"""
    {
      "data": [
        {
          "type": "courses",
          "id": "c-101",
          "attributes": {
            "title": "Algorithmen",
            "course-number": "INF-101",
            "course-type": 1
          }
        },
        {
          "type": "courses",
          "id": "c-202",
          "attributes": {
            "title": "Sozialphilosophie",
            "course-number": "PHIL-202",
            "course-type": 2
          }
        }
      ],
      "links": {
        "self": "https://hs.example/jsonapi.php/v1/users/u-1/courses",
        "next": null
      }
    }
    """#

    private static func courseNewsJson(id: String, topic: String) -> String {
        #"""
        {
          "data": [
            {
              "type": "news",
              "id": "\#(id)",
              "attributes": {
                "title": "\#(topic)",
                "content": "<p>Detail …</p>",
                "mkdate": "2026-05-11T10:00:00Z",
                "chdate": "2026-05-11T10:00:00Z"
              }
            }
          ],
          "links": {
            "self": "https://hs.example/jsonapi.php/v1/",
            "next": null
          }
        }
        """#
    }
}

// MARK: - In-memory repository mock

private actor InMemoryAnnouncementRepository: AnnouncementRepository {
    private var storage: [String: Announcement] = [:] // key = "\(orgId)|\(id)"

    private func key(_ id: String, _ orgId: String) -> String {
        "\(orgId)|\(id)"
    }

    func upsert(_ announcement: Announcement) async throws {
        self.storage[self.key(announcement.id, announcement.orgId)] = announcement
    }

    func upsertAll(_ announcements: [Announcement]) async throws {
        for entry in announcements {
            self.storage[self.key(entry.id, entry.orgId)] = entry
        }
    }

    func find(id: String, orgId: String) async throws -> Announcement? {
        self.storage[self.key(id, orgId)]
    }

    func all(forOrgId orgId: String) async throws -> [Announcement] {
        self.storage.values
            .filter { $0.orgId == orgId }
            .sorted { $0.chdate > $1.chdate }
    }

    func forSeminar(_ seminarId: String, orgId: String) async throws -> [Announcement] {
        self.storage.values
            .filter { $0.orgId == orgId && $0.seminarId == seminarId }
            .sorted { $0.chdate > $1.chdate }
    }

    func reconcileAll(_ announcements: [Announcement], orgId: String) async throws {
        let keep = Set(announcements.map(\.id))
        self.storage = self.storage.filter { $0.value.orgId != orgId || keep.contains($0.value.id) }
        try await self.upsertAll(announcements)
    }

    func delete(id: String, orgId: String) async throws {
        self.storage = self.storage.filter { !($0.value.id == id && $0.value.orgId == orgId) }
    }

    func deleteAll(forOrgId orgId: String) async throws {
        self.storage = self.storage.filter { $0.value.orgId != orgId }
    }
}
