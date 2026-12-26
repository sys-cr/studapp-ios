//
//  FileUploadServiceTests.swift
//  StudIpCoreTests / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests against ``FileUploadService``.
//
//  Verifies the pre-server validations (server authority via
//  `isWritable`, MIME allow-list, file-size limit, filename
//  sanitization) and the successful multipart-upload path including the
//  repository upsert.
//
//  Real network traffic is intercepted via ``MockURLProtocol``.
//

@testable import StudIpCore
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
import XCTest

final class FileUploadServiceTests: StudIpTestCase {
    private var tmpRoot: URL!

    private static let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!
    private static let orgId = "dev"

    override func setUp() async throws {
        try await super.setUp()
        self.tmpRoot = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(
                "StudIpCoreFileUploadTests-\(UUID().uuidString)",
                isDirectory: true
            )
        try FileManager.default.createDirectory(
            at: self.tmpRoot,
            withIntermediateDirectories: true
        )
        MockURLProtocol.reset()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: self.tmpRoot)
        MockURLProtocol.reset()
        try await super.tearDown()
    }

    // MARK: - Server authority

    func test_upload_throwsFolderNotWritable_whenServerForbids() async throws {
        let service = self.makeService(client: self.makeStubClient())
        let folder = self.makeFolder(isWritable: false)
        let fileURL = try writeTempFile(name: "Probe.pdf", bytes: 12)

        do {
            _ = try await service.upload(
                fileURL: fileURL,
                to: folder,
                mimeType: "application/pdf"
            )
            XCTFail("Expected `.folderNotWritable`")
        } catch let error as FileUploadService.UploadError {
            XCTAssertEqual(error, .folderNotWritable)
        }

        XCTAssertEqual(
            MockURLProtocol.recordedRequests.count, 0,
            "Server-Authority-Block muss VOR dem Network-Roundtrip greifen"
        )
    }

    // MARK: - MIME allow-list

    func test_upload_rejectsDisallowedMimeType() async throws {
        let service = self.makeService(client: self.makeStubClient())
        let folder = self.makeFolder(isWritable: true)
        let fileURL = try writeTempFile(name: "trojan.exe", bytes: 12)

        do {
            _ = try await service.upload(
                fileURL: fileURL,
                to: folder,
                mimeType: "application/x-msdownload"
            )
            XCTFail("Expected `.mimeTypeNotAllowed`")
        } catch let error as FileUploadService.UploadError {
            guard case let .mimeTypeNotAllowed(mime) = error else {
                return XCTFail("Wrong UploadError variant: \(error)")
            }
            XCTAssertEqual(mime, "application/x-msdownload")
        }
    }

    func test_allowList_refusesPicturesThatCarryScripts() {
        XCTAssertFalse(AllowedMimeTypes.isAllowed("image/svg+xml"))
        XCTAssertFalse(AllowedMimeTypes.isAllowed("Image/SVG+XML"))
        XCTAssertTrue(AllowedMimeTypes.isAllowed("image/webp"))
    }

    func test_upload_acceptsImageStarPrefix() async throws {
        // image/* is allowed by the MIME check – test that no
        // hardcoded `image/png` is required (image pickers often deliver
        // `image/heic` or `image/jpeg`, depending on the iPhone model).
        try await self.runHappyPathUpload(mimeType: "image/heic", filename: "Selfie.heic")
    }

    // MARK: - Filename sanitization

    func test_upload_sanitizesPathTraversalInFilename() async throws {
        // Succeeds, but the slug on the wire must be sanitized –
        // `..` and `/` become `_` (PathSanitizer).
        let captured = try await runHappyPathUpload(
            mimeType: "application/pdf",
            filename: "../../etc/passwd"
        )
        let slug = try XCTUnwrap(captured.value(forHTTPHeaderField: "Slug"))
        XCTAssertFalse(slug.contains(".."), "Slug enthält noch `..` – Sanitierung greift nicht")
        XCTAssertFalse(slug.contains("/"), "Slug enthält noch `/` – Sanitierung greift nicht")
        XCTAssertFalse(
            slug.contains("%2F"),
            "Slug enthält noch percent-encoded `/` – Sanitierung muss VOR Slug-Encoding greifen"
        )
    }

    // MARK: - File size limit

    func test_upload_rejectsTooLargeFile() async throws {
        let service = self.makeService(
            client: self.makeStubClient(),
            maxFileSize: 16 // 16 bytes – deliberately small for the test
        )
        let folder = self.makeFolder(isWritable: true)
        let fileURL = try writeTempFile(name: "Big.pdf", bytes: 64)

        do {
            _ = try await service.upload(
                fileURL: fileURL,
                to: folder,
                mimeType: "application/pdf"
            )
            XCTFail("Expected `.fileTooLarge`")
        } catch let error as FileUploadService.UploadError {
            guard case let .fileTooLarge(bytes, limit) = error else {
                return XCTFail("Wrong UploadError variant: \(error)")
            }
            XCTAssertEqual(bytes, 64)
            XCTAssertEqual(limit, 16)
        }
    }

    // MARK: - Happy path

    func test_upload_sendsMultipartPost_andPersistsFileRef() async throws {
        let captured = try await runHappyPathUpload(
            mimeType: "application/pdf",
            filename: "Skript.pdf"
        )

        // POST against `folders/{id}/file-refs`
        XCTAssertEqual(captured.httpMethod, "POST")
        XCTAssertEqual(captured.url?.path, "/jsonapi.php/v1/folders/folder-1/file-refs")

        // Multipart Content-Type
        let contentType = try XCTUnwrap(captured.value(forHTTPHeaderField: "Content-Type"))
        XCTAssertTrue(contentType.hasPrefix("multipart/form-data; boundary="))

        // Slug header (URL-encoded sanitized name)
        let slug = try XCTUnwrap(captured.value(forHTTPHeaderField: "Slug"))
        XCTAssertEqual(slug, "Skript.pdf")
    }

    func test_upload_persistsResultViaRepository() async throws {
        let repo = SpyFileRefRepository()
        let service = self.makeService(
            client: self.makeStubClient(),
            fileRefRepository: repo
        )
        let folder = self.makeFolder(isWritable: true)
        let fileURL = try writeTempFile(name: "Probe.pdf", bytes: 12)

        let returned = try await service.upload(
            fileURL: fileURL,
            to: folder,
            mimeType: "application/pdf"
        )

        XCTAssertEqual(returned.id, "fr-new-1")
        XCTAssertEqual(returned.folderId, folder.id)
        XCTAssertEqual(returned.orgId, folder.orgId)

        let upserted = await repo.upsertedRecords
        XCTAssertEqual(upserted.count, 1)
        XCTAssertEqual(upserted.first?.id, "fr-new-1")
        XCTAssertEqual(upserted.first?.folderId, folder.id)
    }

    /// Signed out while the upload ran: the file is on the server, but no
    /// row of the previous account may appear locally.
    func test_uploadFinishingAfterSignOut_storesNoRow() async throws {
        let repo = SpyFileRefRepository()
        let epoch = SessionEpoch()
        let client = self.makeStubClient()
        let answer = try XCTUnwrap(MockURLProtocol.handler)
        MockURLProtocol.handler = { req in
            epoch.advance()
            return try answer(req)
        }
        let service = self.makeService(client: client, fileRefRepository: repo, sessionEpoch: epoch)
        let fileURL = try writeTempFile(name: "Probe.pdf", bytes: 12)

        _ = try await service.upload(
            fileURL: fileURL,
            to: self.makeFolder(isWritable: true),
            mimeType: "application/pdf"
        )

        let upserted = await repo.upsertedRecords
        XCTAssertTrue(upserted.isEmpty)
    }

    func test_upload_mapsServerErrorToUploadError() async throws {
        let errorBody = #"""
        {"errors":[{"status":"422","code":"validation_failed","title":"Unprocessable Entity","detail":"file too large"}]}
        """#
        MockURLProtocol.handler = { req in
            (MockURLProtocol.jsonApiResponse(url: req.url!, status: 422), Data(errorBody.utf8))
        }

        let service = self.makeService(client: self.makeStubClient(handlerAlreadySet: true))
        let folder = self.makeFolder(isWritable: true)
        let fileURL = try writeTempFile(name: "Probe.pdf", bytes: 12)

        do {
            _ = try await service.upload(
                fileURL: fileURL,
                to: folder,
                mimeType: "application/pdf"
            )
            XCTFail("Expected `.server`")
        } catch let error as FileUploadService.UploadError {
            guard case let .server(jsonApiError) = error else {
                return XCTFail("Wrong UploadError variant: \(error)")
            }
            XCTAssertEqual(jsonApiError.status, 422)
            XCTAssertEqual(jsonApiError.code, "validation_failed")
        }
    }

    // MARK: - Lost answers

    func test_lostAnswer_findsTheFileInTheFolder() async throws {
        self.serveFolder(postStatus: 504, listedAfterPosts: 1)
        let service = self.makeService(client: self.makeStubClient(handlerAlreadySet: true))

        let fileRef = try await self.uploadProbe(with: service)

        XCTAssertEqual(fileRef.id, "fr-lost")
        XCTAssertEqual(self.posts, 1)
    }

    /// The file shows up only later: the repeated upload finds it.
    func test_retryAfterALostAnswer_sendsNothingTwice() async throws {
        self.serveFolder(postStatus: 504, listedAfterPosts: nil)
        let service = self.makeService(client: self.makeStubClient(handlerAlreadySet: true))
        do {
            _ = try await self.uploadProbe(with: service)
            XCTFail("nobody knows yet whether the file arrived")
        } catch is FileUploadService.UploadError {}

        self.serveFolder(postStatus: 201, listedAfterPosts: 0)
        let fileRef = try await self.uploadProbe(with: service)

        XCTAssertEqual(fileRef.id, "fr-lost")
        XCTAssertEqual(self.posts, 1)
    }

    /// The same file was there before: it says nothing about this upload.
    func test_lostAnswer_doesNotTakeAnEarlierFileForTheUpload() async throws {
        self.serveFolder(postStatus: 504, listedAfterPosts: 0)
        let earlier = FileRef(
            id: "fr-lost", orgId: Self.orgId, folderId: "folder-1", name: "Probe.pdf", filesize: 12,
            mimeType: "application/pdf", mkdate: Date(timeIntervalSince1970: 0), chdate: Date(timeIntervalSince1970: 0)
        )
        let service = self.makeService(
            client: self.makeStubClient(handlerAlreadySet: true),
            fileRefRepository: SpyFileRefRepository(folder: [earlier])
        )

        do {
            _ = try await self.uploadProbe(with: service)
            XCTFail("the listed file is an older one")
        } catch is FileUploadService.UploadError {}
    }

    /// A file provider that names no size does not get around the limit.
    func test_readFileBytes_countsForItself() throws {
        let fileURL = try writeTempFile(name: "Big.pdf", bytes: 64)
        XCTAssertEqual(try FileUploadService.readFileBytes(fileURL, limit: 64).count, 64)
        XCTAssertThrowsError(try FileUploadService.readFileBytes(fileURL, limit: 16)) { error in
            XCTAssertEqual(error as? FileUploadService.UploadError, .fileTooLarge(bytes: 17, limit: 16))
        }
    }

    private var posts: Int {
        MockURLProtocol.recordedRequests.count { $0.httpMethod == "POST" }
    }

    private func uploadProbe(with service: FileUploadService) async throws -> FileRef {
        let fileURL = try writeTempFile(name: "Probe.pdf", bytes: 12)
        return try await service.upload(
            fileURL: fileURL, to: self.makeFolder(isWritable: true), mimeType: "application/pdf"
        )
    }

    /// Answers uploads with `postStatus` and lists `Probe.pdf` in the folder
    /// once `listedAfterPosts` uploads came in; `nil` never lists it.
    private func serveFolder(postStatus: Int, listedAfterPosts: Int?) {
        let resource = #"""
        {"type":"file-refs","id":"fr-lost","attributes":{"name":"Probe.pdf","filesize":12,
        "mime-type":"application/pdf","downloads":0,"is-readable":true,"is-downloadable":true,
        "mkdate":"2026-05-04T10:00:00+00:00","chdate":"2026-05-04T10:00:00+00:00"}}
        """#
        let posts = LockedValue(0)
        MockURLProtocol.handler = { req in
            if req.httpMethod == "POST" {
                posts.mutate { $0 += 1 }
                return (MockURLProtocol.jsonApiResponse(url: req.url!, status: postStatus), Data())
            }
            let isListed = listedAfterPosts.map { posts.value >= $0 } ?? false
            let body = #"{"data":[\#(isListed ? resource : "")]}"#
            return (MockURLProtocol.jsonApiResponse(url: req.url!, status: 200), Data(body.utf8))
        }
    }

    // MARK: - Helpers

    private func makeService(
        client: JsonApiClient,
        fileRefRepository: (any FileRefRepository)? = nil,
        maxFileSize: Int64 = FileUploadService.defaultMaxFileSize,
        sessionEpoch: SessionEpoch = SessionEpoch()
    ) -> FileUploadService {
        FileUploadService(
            clientProvider: { _ in client },
            fileRefRepository: fileRefRepository,
            matomoClient: nil,
            maxFileSize: maxFileSize,
            sessionEpoch: sessionEpoch
        )
    }

    /// Stubs a JsonApiClient that returns the typical FileRef creation
    /// response. If `handlerAlreadySet == true`, the MockURLProtocol
    /// handler is left untouched (for error-path tests).
    private func makeStubClient(handlerAlreadySet: Bool = false) -> JsonApiClient {
        if !handlerAlreadySet {
            MockURLProtocol.handler = { req in
                let json = #"""
                {
                  "data": {
                    "type": "file-refs",
                    "id": "fr-new-1",
                    "attributes": {
                      "name": "Skript.pdf",
                      "filesize": 12,
                      "mime-type": "application/pdf",
                      "downloads": 0,
                      "is-readable": true,
                      "is-downloadable": true,
                      "mkdate": "2026-05-04T10:00:00+00:00",
                      "chdate": "2026-05-04T10:00:00+00:00"
                    }
                  }
                }
                """#
                return (MockURLProtocol.jsonApiResponse(url: req.url!, status: 201), Data(json.utf8))
            }
        }
        return JsonApiClient(
            baseURL: Self.baseURL,
            tokenProvider: { "test-token" },
            session: MockURLProtocol.makeSession()
        )
    }

    @discardableResult
    private func runHappyPathUpload(
        mimeType: String,
        filename: String
    ) async throws -> URLRequest {
        let service = self.makeService(client: self.makeStubClient())
        let folder = self.makeFolder(isWritable: true)
        let fileURL = try writeTempFile(name: "tmp.bin", bytes: 12)

        _ = try await service.upload(
            fileURL: fileURL,
            to: folder,
            filename: filename,
            mimeType: mimeType
        )

        return try XCTUnwrap(MockURLProtocol.recordedRequests.first)
    }

    private func makeFolder(isWritable: Bool) -> Folder {
        Folder(
            id: "folder-1",
            orgId: Self.orgId,
            parentId: nil,
            rangeId: "course-1",
            rangeType: "courses",
            folderType: "StandardFolder",
            name: "Material",
            description: "",
            isReadable: true,
            isWritable: isWritable,
            isEmpty: false,
            mkdate: Date(timeIntervalSince1970: 1_700_000_000),
            chdate: Date(timeIntervalSince1970: 1_700_000_000)
        )
    }

    private func writeTempFile(name: String, bytes: Int) throws -> URL {
        let url = self.tmpRoot.appendingPathComponent(name)
        let data = Data(repeating: 0x41, count: bytes) // 'A'
        try data.write(to: url)
        return url
    }
}

// MARK: - Spy

private actor SpyFileRefRepository: FileRefRepository {
    var upsertedRecords: [FileRef] = []
    private let folder: [FileRef]

    init(folder: [FileRef] = []) {
        self.folder = folder
    }

    func upsert(_ fileRef: FileRef) async throws {
        self.upsertedRecords.append(fileRef)
    }

    func upsertAll(_ fileRefs: [FileRef]) async throws {
        self.upsertedRecords.append(contentsOf: fileRefs)
    }

    func find(id: String, orgId: String) async throws -> FileRef? {
        nil
    }

    func forFolder(_ folderId: String, orgId: String) async throws -> [FileRef] {
        self.folder
    }

    func markOpened(id: String, orgId: String) async throws {}
    func recentlyOpened(orgId: String, limit: Int) async throws -> [FileRef] {
        []
    }

    func recentlyProvided(orgId: String, limit: Int) async throws -> [FileRef] {
        []
    }

    func uploadedByMe(userId: String, orgId: String, limit: Int) async throws -> [FileRef] {
        []
    }

    func personalFiles(userId: String, orgId: String, limit: Int) async throws -> [FileRef] {
        []
    }

    func deleteAll(forOrgId orgId: String) async throws {}
    func pruneFolder(
        _ folderId: String,
        orgId: String,
        keepingIds: Set<String>
    ) async throws {}
}
