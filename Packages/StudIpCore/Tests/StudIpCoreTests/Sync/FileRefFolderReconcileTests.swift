//
//  FileRefFolderReconcileTests.swift
//  StudIpCore / Tests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  A folder deleted on the server disappears from the local tree,
//  together with its FileRefs. The per-folder prune only reaches folders
//  the server still lists, so the course sync reconciles the course's
//  folders, and the ids it drops reach the change hook so their
//  offline copies go as well.
//

@testable import StudIpCore
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
import XCTest

final class FileRefFolderReconcileTests: StudIpTestCase {
    private static let orgId = "dev"
    private static let courseId = "c-1"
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

    func test_syncCourse_removesFoldersDeletedOnTheServer_withTheirFileRefs() async throws {
        let folders = FaultFolderRepository()
        let fileRefs = FaultFileRefRepository()
        try await folders.upsertAll([Self.folder("f-kept"), Self.folder("f-deleted")])
        try await fileRefs.upsertAll([Self.fileRef("r-kept", in: "f-kept"), Self.fileRef("r-orphan", in: "f-deleted")])
        MockURLProtocol.handler = Self.router(folderIds: ["f-kept"], fileRefs: [("r-kept", "f-kept")])
        let changed = LockedValue<Set<String>>([])

        let diff = await self.makeService(folders: folders, fileRefs: fileRefs) { _, ids in
            changed.mutate { $0.formUnion(ids) }
        }.syncCourse(orgId: Self.orgId, courseId: Self.courseId)

        let deletedFolder = try await folders.find(id: "f-deleted", orgId: Self.orgId)
        let keptFolder = try await folders.find(id: "f-kept", orgId: Self.orgId)
        let orphan = try await fileRefs.find(id: "r-orphan", orgId: Self.orgId)
        XCTAssertNil(deletedFolder, "a folder the server no longer lists must go")
        XCTAssertNotNil(keptFolder)
        XCTAssertNil(orphan, "the FileRefs of a deleted folder must go with it")
        XCTAssertEqual(diff.removedFileRefIds, ["r-orphan"])
        XCTAssertEqual(changed.value, ["r-orphan"], "the offline copy of a removed file has to be dropped")
    }

    /// A failed file-ref pull deletes nothing, even though the folder list
    /// already came through.
    func test_syncCourse_keepsFolders_whenTheFileRefPullFails() async throws {
        let folders = FaultFolderRepository()
        let fileRefs = FaultFileRefRepository()
        try await folders.upsertAll([Self.folder("f-kept"), Self.folder("f-deleted")])
        try await fileRefs.upsert(Self.fileRef("r-orphan", in: "f-deleted"))
        MockURLProtocol.handler = Self.router(folderIds: ["f-kept"], fileRefs: nil)

        _ = await self.makeService(folders: folders, fileRefs: fileRefs)
            .syncCourse(orgId: Self.orgId, courseId: Self.courseId)

        let deletedFolder = try await folders.find(id: "f-deleted", orgId: Self.orgId)
        XCTAssertNotNil(deletedFolder)
    }

    // MARK: - Fixtures

    private static func folder(_ id: String) -> Folder {
        Folder(
            id: id, orgId: self.orgId, rangeId: self.courseId, rangeType: "courses",
            folderType: "StandardFolder", name: id, mkdate: self.stamp, chdate: self.stamp
        )
    }

    private static func fileRef(_ id: String, in folderId: String) -> FileRef {
        FileRef(
            id: id,
            orgId: self.orgId,
            folderId: folderId,
            name: "\(id).pdf",
            mkdate: self.stamp,
            chdate: self.stamp
        )
    }

    /// `fileRefs == nil` fails the file-ref route with a 500.
    private static func router(
        folderIds: [String],
        fileRefs: [(id: String, parent: String)]?
    ) -> @Sendable (URLRequest) -> (HTTPURLResponse, Data) {
        let folderItems = folderIds.map { id in
            let attributes = #"{"folder-type":"StandardFolder","name":"\#(id)","is-readable":true,"is-writable":false,"#
                + #""is-empty":false,"mkdate":"2026-01-01T10:00:00Z","chdate":"2026-01-01T10:00:00Z"}"#
            return #"{"type":"folders","id":"\#(id)","attributes":\#(attributes),"#
                + #""relationships":{"range":{"data":{"type":"courses","id":"\#(self.courseId)"}}}}"#
        }.joined(separator: ",")
        let refItems = fileRefs?.map { ref in
            let attributes = #"{"name":"\#(ref.id).pdf","description":"","filesize":1,"downloads":0,"mime-type":"application/pdf","#
                + #""is-readable":true,"is-downloadable":true,"#
                + #""mkdate":"2023-11-14T22:13:20Z","chdate":"2023-11-14T22:13:20Z"}"#
            return #"{"type":"file-refs","id":"\#(ref.id)","attributes":\#(attributes),"#
                + #""relationships":{"parent":{"data":{"type":"folders","id":"\#(ref.parent)"}}}}"#
        }.joined(separator: ",")
        return { request in
            let url = request.url!
            let path = url.path
            if path.hasSuffix("/users/me") {
                let body = #"{"data":{"type":"users","id":"u-1","attributes":{"username":"u"}}}"#
                return (MockURLProtocol.jsonApiResponse(url: url, status: 200), Data(body.utf8))
            }
            if path.hasSuffix("/courses/\(self.courseId)/folders") {
                return (
                    MockURLProtocol.jsonApiResponse(url: url, status: 200),
                    Data(#"{"data":[\#(folderItems)]}"#.utf8)
                )
            }
            if path.hasSuffix("/courses/\(self.courseId)/file-refs") {
                guard let refItems else {
                    return (MockURLProtocol.jsonApiResponse(url: url, status: 500), Data(#"{"errors":[]}"#.utf8))
                }
                return (MockURLProtocol.jsonApiResponse(url: url, status: 200), Data(#"{"data":[\#(refItems)]}"#.utf8))
            }
            return (MockURLProtocol.jsonApiResponse(url: url, status: 200), Data(#"{"data":[]}"#.utf8))
        }
    }

    private func makeService(
        folders: FaultFolderRepository,
        fileRefs: FaultFileRefRepository,
        onFileRefsChanged: (@Sendable (String, Set<String>) async -> Void)? = nil
    ) -> FileRefSyncService {
        FileRefSyncService(
            clientProvider: { _ in
                JsonApiClient(
                    baseURL: Self.baseURL,
                    tokenProvider: { "test-token" },
                    session: MockURLProtocol.makeSession()
                )
            },
            courseRepository: FaultCourseRepository([
                Course(id: Self.courseId, orgId: Self.orgId, semesterId: "sem-1", title: "Analysis")
            ]),
            folderRepository: folders,
            fileRefRepository: fileRefs,
            syncOperationRepository: InMemorySyncOperationRepository(),
            sessionEpoch: SessionEpoch(),
            onFileRefsChanged: onFileRefsChanged
        )
    }
}
