//
//  CollectionCancellationTests.swift
//  StudIpCoreTests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  A stream whose consumer is cancelled ends without an error. Taken as the
//  end of the collection, the pages so far would pass for the whole one and
//  everything behind them would be pruned from the cache. Each test cancels
//  while the second page is on its way.
//

@testable import StudIpCore
import XCTest

final class CollectionCancellationTests: StudIpTestCase {
    private static let orgId = "dev"
    private static let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!
    private static let stamp = Date(timeIntervalSince1970: 1_700_000_000)

    override func setUp() async throws {
        try await super.setUp()
        MockURLProtocol.reset()
    }

    override func tearDown() async throws {
        MockURLProtocol.reset()
        try await super.tearDown()
    }

    func test_collectPages_cancelledMidCollection_throws() async {
        let secondPage = self.serve(
            "courses",
            item: #"{"type":"courses","id":"c-1","attributes":{"title":"T","course-number":"1","course-type":1}}"#
        )
        let client = Self.makeClient()

        let run = Task { try await client.collectPages(CourseResource.self, at: "courses") }
        await self.fulfillment(of: [secondPage], timeout: 10)
        run.cancel()

        await Self.assertCancelled(run)
    }

    func test_userSearch_cancelledMidCollection_throws() async {
        let secondPage = self.serve(
            "users", item: #"{"type":"users","id":"u-1","attributes":{"username":"u","formatted-name":"U"}}"#
        )
        let repository = JsonApiUserSearchRepository(clientProvider: { _ in Self.makeClient() })

        let run = Task { try await repository.search(query: "test", orgId: Self.orgId, limit: 30) }
        await self.fulfillment(of: [secondPage], timeout: 10)
        run.cancel()

        await Self.assertCancelled(run)
    }

    func test_syncCourse_cancelledMidFileList_leavesTheCacheUntouched() async throws {
        let folders = FaultFolderRepository()
        let fileRefs = FaultFileRefRepository()
        try await folders.upsertAll([Self.folder("f-1"), Self.folder("f-2")])
        try await fileRefs.upsertAll([Self.fileRef("r-1", in: "f-1"), Self.fileRef("r-2", in: "f-1")])
        let changed = LockedValue<Set<String>>([])
        let folder = #"{"type":"folders","id":"f-1","attributes":{"folder-type":"StandardFolder","name":"f-1","#
            + #""is-readable":true,"is-writable":false,"is-empty":false,"mkdate":"2026-01-01T10:00:00Z","#
            + #""chdate":"2026-01-01T10:00:00Z"},"relationships":{"range":{"data":{"type":"courses","id":"c-1"}}}}"#
        let secondPage = self.serve(
            "file-refs",
            item: #"{"type":"file-refs","id":"r-1","attributes":{"name":"r-1.pdf","description":"","filesize":1,"#
                + #""downloads":0,"mime-type":"application/pdf","is-readable":true,"is-downloadable":true,"#
                + #""mkdate":"2023-11-14T22:13:20Z","chdate":"2023-11-14T22:13:20Z"},"#
                + #""relationships":{"parent":{"data":{"type":"folders","id":"f-1"}}}}"#,
            otherwise: folder
        )
        let service = FileRefSyncService(
            clientProvider: { _ in Self.makeClient() },
            courseRepository: FaultCourseRepository([]),
            folderRepository: folders,
            fileRefRepository: fileRefs,
            syncOperationRepository: InMemorySyncOperationRepository(),
            sessionEpoch: SessionEpoch(),
            onFileRefsChanged: { _, ids in changed.mutate { $0.formUnion(ids) } }
        )

        let run = Task { await service.syncCourse(orgId: Self.orgId, courseId: "c-1") }
        await self.fulfillment(of: [secondPage], timeout: 10)
        run.cancel()
        let diff = await run.value

        XCTAssertTrue(diff.isEmpty)
        let missedFile = try await fileRefs.find(id: "r-2", orgId: Self.orgId)
        XCTAssertNotNil(missedFile, "a file on a page that never arrived is not a deleted file")
        let missedFolder = try await folders.find(id: "f-2", orgId: Self.orgId)
        XCTAssertNotNil(missedFolder)
        XCTAssertTrue(changed.value.isEmpty, "no offline copy may be dropped")
    }

    // MARK: - Support

    /// Serves `item` as the first page of the route ending in `route`, with a
    /// link to a second page that is slow to answer. Every other route answers
    /// with `otherwise` as its only item. The expectation is met once the
    /// second page was requested.
    private func serve(_ route: String, item: String, otherwise: String = "") -> XCTestExpectation {
        let requested = self.expectation(description: "second page requested")
        MockURLProtocol.handler = { request in
            let url = request.url!
            let body: String
            if url.path.hasSuffix("/\(route)") == false {
                body = #"{"data":[\#(otherwise)]}"#
            } else if url.query?.contains("offset%5D=1") == true {
                requested.fulfill()
                Thread.sleep(forTimeInterval: 0.3)
                body = #"{"data":[]}"#
            } else {
                let next = "\(url.absoluteString.prefix { $0 != "?" })?page%5Boffset%5D=1"
                body = #"{"data":[\#(item)],"links":{"next":"\#(next)"}}"#
            }
            return (MockURLProtocol.jsonApiResponse(url: url, status: 200), Data(body.utf8))
        }
        return requested
    }

    private static func assertCancelled(_ run: Task<some Sendable, any Error>, line: UInt = #line) async {
        do {
            let value = try await run.value
            XCTFail("a part passed for the whole collection: \(value)", line: line)
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)", line: line)
        }
    }

    private static func makeClient() -> JsonApiClient {
        JsonApiClient(
            baseURL: self.baseURL,
            tokenProvider: { "test-token" },
            session: MockURLProtocol.makeSession()
        )
    }

    private static func folder(_ id: String) -> Folder {
        Folder(
            id: id, orgId: self.orgId, rangeId: "c-1", rangeType: "courses",
            folderType: "StandardFolder", name: id, mkdate: self.stamp, chdate: self.stamp
        )
    }

    private static func fileRef(_ id: String, in folderId: String) -> FileRef {
        FileRef(
            id: id, orgId: self.orgId, folderId: folderId, name: "\(id).pdf",
            mkdate: self.stamp, chdate: self.stamp
        )
    }
}
