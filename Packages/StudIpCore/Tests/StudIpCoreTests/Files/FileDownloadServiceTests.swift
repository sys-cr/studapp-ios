//
//  FileDownloadServiceTests.swift
//  StudIpCoreTests / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests against ``FileDownloadService``.
//
//  Verifies the server-authority checks, path construction, and cache
//  idempotency. Real network traffic is intercepted via `MockURLProtocol`
//  (same pattern as ``JsonApiClientTests``).
//

@testable import StudIpCore
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
import XCTest

final class FileDownloadServiceTests: StudIpTestCase {
    private var tmpRoot: URL!

    override func setUp() async throws {
        try await super.setUp()
        self.tmpRoot = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent(
                "StudIpCoreFileDownloadTests-\(UUID().uuidString)",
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

    private func makeService(
        maxCacheSize: Int64 = FileDownloadService.defaultMaxCacheSize,
        tokenProvider: (@Sendable (String) async throws -> String)? = nil,
        onUnauthorized: (@Sendable (String) async throws -> Void)? = nil,
        sessionEpoch: SessionEpoch = SessionEpoch()
    ) -> FileDownloadService {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self] + (config.protocolClasses ?? [])
        let session = URLSession(configuration: config)
        return FileDownloadService(
            session: session,
            baseDir: self.tmpRoot,
            tokenProvider: tokenProvider,
            onUnauthorized: onUnauthorized,
            maxCacheSize: maxCacheSize,
            sessionEpoch: sessionEpoch,
            appVersion: "1.4.0"
        )
    }

    // MARK: - Server authority

    func test_download_throwsNotDownloadable_whenServerForbids() async {
        let service = self.makeService()
        let fileRef = self.makeFileRef(isDownloadable: false)

        do {
            _ = try await service.download(fileRef, jsonApiBaseUrl: Self.jsonApiBaseUrl)
            XCTFail("Expected `.notDownloadable`")
        } catch let error as FileDownloadError {
            XCTAssertEqual(error, .notDownloadable)
        } catch {
            XCTFail("Wrong error type: \(error)")
        }
    }

    // (No test for a missing `downloadUrl` –
    //  the service ignores `fileRef.downloadUrl` entirely and builds
    //  the route from `<jsonApiBaseUrl>/file-refs/<id>/content`. The
    //  `noDownloadUrl` case is kept in the enum for compiler-switch
    //  completeness but is unreachable on the current path.)

    // MARK: - Cache + idempotency

    func test_localUrl_returnsNilWhenNotDownloaded() async {
        let service = self.makeService()
        let fileRef = self.makeFileRef()

        let cached = await service.localUrl(for: fileRef)

        XCTAssertNil(cached)
    }

    func test_download_thenLocalUrl_returnsPath() async throws {
        let service = self.makeService()
        let fileRef = self.makeFileRef()
        MockURLProtocol.handler = { req in
            (
                Self.makeResponse(url: req.url!),
                Data("Hallo Welt".utf8)
            )
        }

        let downloadUrl = try await service.download(fileRef, jsonApiBaseUrl: Self.jsonApiBaseUrl)
        let cachedUrl = await service.localUrl(for: fileRef)

        XCTAssertEqual(cachedUrl, downloadUrl)
        XCTAssertTrue(FileManager.default.fileExists(atPath: downloadUrl.path))
        let bytes = try Data(contentsOf: downloadUrl)
        XCTAssertEqual(String(data: bytes, encoding: .utf8), "Hallo Welt")
    }

    /// A sign-out while the request runs: the finished download belongs
    /// to the previous account and must not land in the cache.
    func test_download_finishingAfterLogout_writesNothing() async throws {
        let epoch = SessionEpoch()
        let service = self.makeService(
            tokenProvider: { _ in
                epoch.advance()
                return "token"
            },
            sessionEpoch: epoch
        )
        let fileRef = self.makeFileRef()
        MockURLProtocol.handler = { req in (Self.makeResponse(url: req.url!), Data("Hallo Welt".utf8)) }

        do {
            _ = try await service.download(fileRef, jsonApiBaseUrl: Self.jsonApiBaseUrl)
            XCTFail("Expected the download to be dropped")
        } catch is CancellationError {}

        let cached = await service.localUrl(for: fileRef)
        XCTAssertNil(cached)
    }

    /// Repeat opens of an unchanged file cost no request.
    func test_download_isIdempotent_whileChdateIsUnchanged() async throws {
        let service = self.makeService()
        let fileRef = self.makeFileRef()
        let hits = LockedValue(0)
        MockURLProtocol.handler = { req in
            hits.mutate { $0 += 1 }
            return (Self.makeResponse(url: req.url!), Data("x".utf8))
        }

        let url1 = try await service.download(fileRef, jsonApiBaseUrl: Self.jsonApiBaseUrl)
        let url2 = try await service.download(fileRef, jsonApiBaseUrl: Self.jsonApiBaseUrl)

        XCTAssertEqual(url1, url2)
        XCTAssertEqual(hits.value, 1, "an unchanged file must not be fetched a second time")
    }

    /// The lecturer replaces the slides under the same id and name. The
    /// sync brings the new `chdate`; the next open must fetch the new version
    /// instead of serving the old copy forever.
    func test_download_fetchesAgain_whenServerChdateChanged() async throws {
        let service = self.makeService()
        let old = self.makeFileRef(chdate: Date(timeIntervalSince1970: 1_700_000_000))
        let replaced = self.makeFileRef(chdate: Date(timeIntervalSince1970: 1_700_086_400))
        let body = LockedValue("version 1")
        MockURLProtocol.handler = { req in
            (Self.makeResponse(url: req.url!), Data(body.value.utf8))
        }

        _ = try await service.download(old, jsonApiBaseUrl: Self.jsonApiBaseUrl)
        body.mutate { $0 = "version 2" }
        let url = try await service.download(replaced, jsonApiBaseUrl: Self.jsonApiBaseUrl)

        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "version 2")
    }

    /// Without a connection the outdated copy is still served – offline
    /// availability wins over freshness when there is no choice.
    func test_download_servesOutdatedCopy_whenOffline() async throws {
        let service = self.makeService()
        let old = self.makeFileRef(chdate: Date(timeIntervalSince1970: 1_700_000_000))
        let replaced = self.makeFileRef(chdate: Date(timeIntervalSince1970: 1_700_086_400))
        MockURLProtocol.handler = { req in
            (Self.makeResponse(url: req.url!), Data("version 1".utf8))
        }
        _ = try await service.download(old, jsonApiBaseUrl: Self.jsonApiBaseUrl)
        MockURLProtocol.handler = { _ in throw URLError(.notConnectedToInternet) }

        let url = try await service.download(replaced, jsonApiBaseUrl: Self.jsonApiBaseUrl)

        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "version 1")
    }

    /// Updated and removed ids of a sync run drop their cached copies.
    func test_evict_removesCachedCopies() async throws {
        let service = self.makeService()
        let kept = self.makeFileRef(id: "fr-kept")
        let replaced = self.makeFileRef(id: "fr-replaced")
        MockURLProtocol.handler = { req in
            (Self.makeResponse(url: req.url!), Data("x".utf8))
        }
        _ = try await service.download(kept, jsonApiBaseUrl: Self.jsonApiBaseUrl)
        _ = try await service.download(replaced, jsonApiBaseUrl: Self.jsonApiBaseUrl)

        await service.evict(fileRefIds: ["fr-replaced"], orgId: "dev")

        let keptUrl = await service.localUrl(for: kept)
        let replacedUrl = await service.localUrl(for: replaced)
        XCTAssertNotNil(keptUrl)
        XCTAssertNil(replacedUrl)
    }

    // MARK: - Expired token

    /// A 401 refreshes the token once and repeats the download with it.
    func test_download_refreshesAndRetriesOnce_after401() async throws {
        let token = LockedValue("stale")
        let refreshes = LockedValue(0)
        let service = self.makeService(
            tokenProvider: { _ in token.value },
            onUnauthorized: { _ in
                refreshes.mutate { $0 += 1 }
                token.mutate { $0 = "fresh" }
            }
        )
        MockURLProtocol.handler = { req in
            XCTAssertEqual(req.value(forHTTPHeaderField: "X-App-Version"), "1.4.0")
            let authorized = req.value(forHTTPHeaderField: "Authorization") == "Bearer fresh"
            return (Self.makeResponse(url: req.url!, status: authorized ? 200 : 401), Data("x".utf8))
        }

        let url = try await service.download(self.makeFileRef(), jsonApiBaseUrl: Self.jsonApiBaseUrl)

        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "x")
        XCTAssertEqual(refreshes.value, 1)
    }

    /// A second 401 after the refresh is final – no loop.
    func test_download_givesUp_afterSecond401() async {
        let refreshes = LockedValue(0)
        let service = self.makeService(
            tokenProvider: { _ in "token" },
            onUnauthorized: { _ in refreshes.mutate { $0 += 1 } }
        )
        MockURLProtocol.handler = { req in
            (Self.makeResponse(url: req.url!, status: 401), Data())
        }

        do {
            _ = try await service.download(self.makeFileRef(), jsonApiBaseUrl: Self.jsonApiBaseUrl)
            XCTFail("expected httpError(401)")
        } catch {
            XCTAssertEqual(error as? FileDownloadError, .httpError(status: 401))
        }
        XCTAssertEqual(refreshes.value, 1)
    }

    // MARK: - HTTP errors

    func test_download_propagatesHttpError() async {
        let service = self.makeService()
        let fileRef = self.makeFileRef()
        MockURLProtocol.handler = { req in
            (Self.makeResponse(url: req.url!, status: 404), Data())
        }

        do {
            _ = try await service.download(fileRef, jsonApiBaseUrl: Self.jsonApiBaseUrl)
            XCTFail("Expected `.httpError(404)`")
        } catch let error as FileDownloadError {
            XCTAssertEqual(error, .httpError(status: 404))
        } catch {
            XCTFail("Wrong error type: \(error)")
        }
    }

    // MARK: - Path logic

    func test_localPath_organizesAsOrgIdSlashIdSlashName() {
        // Path convention:
        // `<baseDir>/<orgId>/<fileRefId>/<sanitizedName>` – a subfolder
        // per FileRef ID instead of an `<id>__<name>` prefix. Uniqueness
        // is preserved, but iOS metadata / Spotlight / QuickLook layers
        // prefer the clean filename without a double underscore
        // (otherwise `getxattr` EINVAL → cover mode instead of render).
        let service = self.makeService()
        let fileRef = self.makeFileRef(id: "fr1", name: "Skript.pdf")

        let path = service.localPath(for: fileRef)
        let components = path.pathComponents

        XCTAssertTrue(
            path.path.contains("/dev/"),
            "Path must contain the tenant folder"
        )
        XCTAssertEqual(
            path.lastPathComponent,
            "Skript.pdf",
            "Filename appears without `<id>__` prefix as the last component"
        )
        XCTAssertTrue(
            components.contains("fr1"),
            "FileRef ID appears as its own path segment (subfolder per ID)"
        )
    }

    func test_localPath_isPathTraversalSafe() throws {
        // The domain mapper sanitizes on `Folder.from` / `FileRef.from` –
        // here we test the end-to-end path.
        let service = self.makeService()
        let resource = FileRefResource(
            id: "evil",
            name: "../../../etc/passwd",
            mkdate: Date(),
            chdate: Date(),
            parentId: "f"
        )
        let fileRef = try? XCTUnwrap(FileRef.from(resource: resource, orgId: "dev"))

        let path = try service.localPath(for: XCTUnwrap(fileRef))

        XCTAssertFalse(path.path.contains("/etc/passwd"))
        XCTAssertNil(path.path.range(of: ".."))
    }

    // MARK: - Cache cleanup

    // MARK: - Cache auto-trim

    func test_trimCache_belowLimitIsNoOp() async throws {
        // Cache contains 10 bytes, limit 1 KB → trim deletes nothing.
        let service = self.makeService(maxCacheSize: 1_024)
        let fileRef = self.makeFileRef()
        MockURLProtocol.handler = { req in
            (Self.makeResponse(url: req.url!), Data("x".utf8))
        }
        _ = try await service.download(fileRef, jsonApiBaseUrl: Self.jsonApiBaseUrl)

        try await service.trimCache(forOrgId: "dev")

        let cached = await service.localUrl(for: fileRef)
        XCTAssertNotNil(cached, "trim should have deleted nothing – cache is below the limit")
    }

    func test_trimCache_evictsOldestFiles() async throws {
        // Three files of 1 KB each, limit 2 KB → oldest must go.
        let service = self.makeService(maxCacheSize: 2 * 1_024)
        // Actual on-disk size per file = 1024 (see the MockURLProtocol
        // handler below); `FileRef.filesize` (model field) is irrelevant
        // to trim – it measures the real bytes.
        let oldFile = self.makeFileRef(id: "old")
        let midFile = self.makeFileRef(id: "mid")
        let newFile = self.makeFileRef(id: "new")

        MockURLProtocol.handler = { req in
            (Self.makeResponse(url: req.url!), Data(repeating: 0x41, count: 1_024))
        }

        // Sequential downloads with explicit, strictly ordered access dates
        // (the newest keeps its real "now" stamp), so the LRU order does not
        // depend on wall-clock resolution.
        let oldUrl = try await service.download(oldFile, jsonApiBaseUrl: Self.jsonApiBaseUrl)
        try Self.stampAccess(oldUrl, Date(timeIntervalSince1970: 1_000_000))
        let midUrl = try await service.download(midFile, jsonApiBaseUrl: Self.jsonApiBaseUrl)
        try Self.stampAccess(midUrl, Date(timeIntervalSince1970: 2_000_000))
        _ = try await service.download(newFile, jsonApiBaseUrl: Self.jsonApiBaseUrl)

        // Auto-trim was already triggered on the download path. Trigger
        // again manually for a deterministic outcome.
        try await service.trimCache(forOrgId: "dev")

        let oldCached = await service.localUrl(for: oldFile)
        let midCached = await service.localUrl(for: midFile)
        let newCached = await service.localUrl(for: newFile)

        // 3 × 1 KB = 3 KB > 2 KB limit → oldest (oldFile) must go.
        // mid + new stay (exactly 2 KB = limit).
        XCTAssertNil(oldCached, "Oldest file should have been deleted")
        XCTAssertNotNil(midCached, "Middle file may stay")
        XCTAssertNotNil(newCached, "Newest file may stay")

        let size = try await service.cacheSize(forOrgId: "dev")
        XCTAssertLessThanOrEqual(size, 2 * 1_024)
    }

    /// A file above the limit on its own stays for the caller that opens it;
    /// the next download evicts it.
    func test_download_largerThanTheLimit_isNotEvictedAtOnce() async throws {
        let service = self.makeService(maxCacheSize: 1_024)
        let bigFile = self.makeFileRef(id: "big")
        let nextFile = self.makeFileRef(id: "next")
        MockURLProtocol.handler = { req in
            let count = req.url!.path.contains("/big/") ? 4_096 : 512
            return (Self.makeResponse(url: req.url!), Data(repeating: 0x41, count: count))
        }

        let bigUrl = try await service.download(bigFile, jsonApiBaseUrl: Self.jsonApiBaseUrl)
        XCTAssertTrue(FileManager.default.fileExists(atPath: bigUrl.path))

        let nextUrl = try await service.download(nextFile, jsonApiBaseUrl: Self.jsonApiBaseUrl)
        XCTAssertFalse(FileManager.default.fileExists(atPath: bigUrl.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: nextUrl.path))
    }

    /// Sets the access and modification date the LRU trim sorts by.
    private static func stampAccess(_ url: URL, _ date: Date) throws {
        var values = URLResourceValues()
        values.contentAccessDate = date
        values.contentModificationDate = date
        var target = url
        try target.setResourceValues(values)
    }

    func test_cacheSize_emptyOrg_returnsZero() async throws {
        let service = self.makeService()
        let size = try await service.cacheSize(forOrgId: "nord-empty")
        XCTAssertEqual(size, 0)
    }

    func test_purgeCache_removesOrgDirectory() async throws {
        let service = self.makeService()
        let fileRef = self.makeFileRef()
        MockURLProtocol.handler = { req in
            (Self.makeResponse(url: req.url!), Data("x".utf8))
        }

        _ = try await service.download(fileRef, jsonApiBaseUrl: Self.jsonApiBaseUrl)
        let beforeUrl = await service.localUrl(for: fileRef)
        XCTAssertNotNil(beforeUrl)

        try await service.purgeCache(forOrgId: "dev")

        let afterUrl = await service.localUrl(for: fileRef)
        XCTAssertNil(afterUrl)
    }

    /// Purge, size and trim resolve the org directory like the
    /// download does – an org id with path segments stays inside the cache.
    func test_purgeCache_withTraversingOrgId_staysInsideCache() async throws {
        let sibling = self.tmpRoot.appendingPathComponent("sibling", isDirectory: true)
        try FileManager.default.createDirectory(at: sibling, withIntermediateDirectories: true)
        let nested = self.tmpRoot.appendingPathComponent("cache", isDirectory: true)
        let nestedService = FileDownloadService(baseDir: nested)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)

        try await nestedService.purgeCache(forOrgId: "..")
        _ = try await nestedService.cacheSize(forOrgId: "../sibling")
        try await nestedService.trimCache(forOrgId: "..")

        XCTAssertTrue(FileManager.default.fileExists(atPath: sibling.path), "the purge left the cache directory")
        XCTAssertTrue(FileManager.default.fileExists(atPath: nested.path))
    }

    // MARK: - URL build

    /// The service builds the download URL from `<jsonApiBaseUrl>/file-refs/<id>/content`
    /// instead of `meta.download-url` – `/sendfile.php` does not accept an
    /// OAuth2 bearer token. `MockURLProtocol` verifies that exactly this
    /// route is hit.
    func test_download_targetsJsonApiContentRoute() async {
        let service = self.makeService()
        let fileRef = self.makeFileRef(id: "fr-abc", isDownloadable: true)

        MockURLProtocol.handler = { req in
            (
                MockURLProtocol.jsonApiResponse(url: req.url!, status: 200),
                Data("%PDF-1.4\nfake".utf8)
            )
        }

        _ = try? await service.download(fileRef, jsonApiBaseUrl: Self.jsonApiBaseUrl)

        let recorded = MockURLProtocol.recordedRequests.first
        XCTAssertEqual(
            recorded?.url?.path,
            "/jsonapi.php/v1/file-refs/fr-abc/content",
            "Service muss die OAuth2-fähige JSON:API-Content-Route ansprechen"
        )
    }

    // MARK: - Helpers

    private static let jsonApiBaseUrl = URL(string: "https://studip.example/jsonapi.php/v1/")!

    private static func makeResponse(
        url: URL,
        status: Int = 200,
        headers: [String: String] = [:]
    ) -> HTTPURLResponse {
        HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        )!
    }

    private func makeFileRef(
        id: String = "fr1",
        name: String = "skript.pdf",
        isDownloadable: Bool = true,
        downloadUrl: String? = "https://studip.example/sendfile.php/fr1",
        chdate: Date = Date(timeIntervalSince1970: 1_700_000_000)
    ) -> FileRef {
        FileRef(
            id: id,
            orgId: "dev",
            folderId: "folder-1",
            name: name,
            description: "",
            filesize: 11,
            mimeType: "text/plain",
            isReadable: true,
            isDownloadable: isDownloadable,
            downloadUrl: downloadUrl,
            mkdate: Date(),
            chdate: chdate
        )
    }
}
