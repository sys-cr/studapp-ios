//
//  FileCacheFreshnessTests.swift
//  StudIpCoreTests / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The freshness contract of the offline file cache in
//  ``FileDownloadService``:
//
//    - a hidden `.chdate` stamp next to each cached copy records the server
//      `chdate` it was fetched for;
//    - the same `chdate` is served from the cache without a request, any
//      other `chdate` (newer, older, missing or unreadable stamp) fetches
//      again and replaces copy and stamp;
//    - the outdated copy is served when the server cannot deliver right
//      now (offline, 5xx, a rejected body) and there is one – otherwise the
//      error is thrown; when access is gone (401, login redirect, 403, 404)
//      it is never served, and a 403/404 also evicts copy and stamp;
//    - `evict` (wired to the sync's `onFileRefsChanged`) removes copy and
//      stamp, so an evicted file is not offered offline any more;
//    - the stamp never counts as cached content (size, trim, local URL),
//      and a trimmed file takes its stamp and entry folder with it.
//

@testable import StudIpCore
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
import XCTest

final class FileCacheFreshnessTests: StudIpTestCase {
    private static let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!
    private static let orgId = "fresh-org"
    private static let v1Date = Date(timeIntervalSince1970: 1_700_000_000)
    private static let v2Date = Date(timeIntervalSince1970: 1_700_086_400)

    private var tmpRoot: URL!

    override func setUp() async throws {
        try await super.setUp()
        self.tmpRoot = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("StudIpCoreFileCacheFreshness-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: self.tmpRoot, withIntermediateDirectories: true)
        MockURLProtocol.reset()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: self.tmpRoot)
        MockURLProtocol.reset()
        try await super.tearDown()
    }

    // MARK: - Same chdate

    func test_sameChdate_isServedFromCache_withoutRequest() async throws {
        let service = self.makeService()
        let fileRef = Self.fileRef(chdate: Self.v1Date)
        Self.serve("version 1")
        let first = try await service.download(fileRef, jsonApiBaseUrl: Self.baseURL)
        MockURLProtocol.recordedRequests = []
        MockURLProtocol.handler = { _ in
            XCTFail("an unchanged file must not be requested again")
            throw URLError(.notConnectedToInternet)
        }

        let second = try await service.download(fileRef, jsonApiBaseUrl: Self.baseURL)

        XCTAssertEqual(second, first)
        XCTAssertEqual(try String(contentsOf: second, encoding: .utf8), "version 1")
        XCTAssertTrue(MockURLProtocol.recordedRequests.isEmpty)
    }

    /// The size from the last sync is not part of the freshness check – only
    /// `chdate` is (the size is stale as soon as the file is replaced).
    func test_sameChdate_differentFilesize_isServedFromCache() async throws {
        let service = self.makeService()
        Self.serve("version 1")
        _ = try await service.download(Self.fileRef(chdate: Self.v1Date, filesize: 9), jsonApiBaseUrl: Self.baseURL)
        MockURLProtocol.recordedRequests = []

        let url = try await service.download(
            Self.fileRef(chdate: Self.v1Date, filesize: 4_096),
            jsonApiBaseUrl: Self.baseURL
        )

        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "version 1")
        XCTAssertTrue(MockURLProtocol.recordedRequests.isEmpty)
    }

    // MARK: - Different chdate

    func test_newerChdate_refetches_andReplacesContentAndStamp() async throws {
        let service = self.makeService()
        Self.serve("version 1")
        _ = try await service.download(Self.fileRef(chdate: Self.v1Date), jsonApiBaseUrl: Self.baseURL)
        Self.serve("version 2")
        MockURLProtocol.recordedRequests = []

        let replaced = Self.fileRef(chdate: Self.v2Date)
        let url = try await service.download(replaced, jsonApiBaseUrl: Self.baseURL)

        XCTAssertEqual(MockURLProtocol.recordedRequests.count, 1)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "version 2")
        XCTAssertEqual(try self.stampText(for: replaced), String(Self.v2Date.timeIntervalSinceReferenceDate))

        // The new stamp makes the next open a cache hit again.
        MockURLProtocol.recordedRequests = []
        let again = try await service.download(replaced, jsonApiBaseUrl: Self.baseURL)
        XCTAssertEqual(again, url)
        XCTAssertTrue(MockURLProtocol.recordedRequests.isEmpty)
    }

    /// Any other `chdate` counts as a different version – a server restoring
    /// an older revision is fetched just like a newer one.
    func test_olderChdate_refetches() async throws {
        let service = self.makeService()
        Self.serve("version 2")
        _ = try await service.download(Self.fileRef(chdate: Self.v2Date), jsonApiBaseUrl: Self.baseURL)
        Self.serve("version 1")

        let url = try await service.download(Self.fileRef(chdate: Self.v1Date), jsonApiBaseUrl: Self.baseURL)

        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "version 1")
    }

    /// Stud.IP's `chdate` has second resolution; one second is a new version.
    func test_chdateOneSecondLater_refetches() async throws {
        let service = self.makeService()
        Self.serve("version 1")
        _ = try await service.download(Self.fileRef(chdate: Self.v1Date), jsonApiBaseUrl: Self.baseURL)
        Self.serve("version 2")

        let url = try await service.download(
            Self.fileRef(chdate: Self.v1Date.addingTimeInterval(1)),
            jsonApiBaseUrl: Self.baseURL
        )

        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "version 2")
    }

    // MARK: - Missing or unreadable stamp

    /// A copy cached before stamps existed counts as outdated: it is fetched
    /// once more and stamped, after which it is a cache hit.
    func test_legacyCopyWithoutStamp_isRefetched_andStamped() async throws {
        let service = self.makeService()
        let fileRef = Self.fileRef(chdate: Self.v1Date)
        try self.plantCopy("legacy", for: fileRef, service: service)
        Self.serve("version 1")

        let url = try await service.download(fileRef, jsonApiBaseUrl: Self.baseURL)

        XCTAssertEqual(MockURLProtocol.recordedRequests.count, 1)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "version 1")
        XCTAssertEqual(try self.stampText(for: fileRef), String(Self.v1Date.timeIntervalSinceReferenceDate))
    }

    func test_legacyCopyWithoutStamp_offline_isServed() async throws {
        let service = self.makeService()
        let fileRef = Self.fileRef(chdate: Self.v1Date)
        try self.plantCopy("legacy", for: fileRef, service: service)
        Self.goOffline()

        let url = try await service.download(fileRef, jsonApiBaseUrl: Self.baseURL)

        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "legacy")
    }

    /// A new version that cannot be stored must not cost the old copy.
    func test_failingMove_keepsTheOldCopy_andCleansUp() async throws {
        let files = StuckFileManager()
        let service = FileDownloadService(
            session: MockURLProtocol.makeSession(), baseDir: self.tmpRoot, fileManager: files
        )
        Self.serve("version 1")
        let fileRef = Self.fileRef(chdate: Self.v1Date)
        _ = try await service.download(fileRef, jsonApiBaseUrl: Self.baseURL)

        files.isStuck = true
        Self.serve("version 2")
        do {
            _ = try await service.download(Self.fileRef(chdate: Self.v2Date), jsonApiBaseUrl: Self.baseURL)
            XCTFail("the new version was not stored")
        } catch let error as FileDownloadError {
            guard case .localStorage = error else { return XCTFail("unexpected error \(error)") }
        }

        let copy = await service.localUrl(for: fileRef)
        XCTAssertEqual(try copy.map { try String(contentsOf: $0, encoding: .utf8) }, "version 1")
        XCTAssertEqual(try self.stampText(for: fileRef), String(Self.v1Date.timeIntervalSinceReferenceDate))
        let source = try XCTUnwrap(files.refused)
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path), "the download stays behind")
        let orgDir = service.orgDirectory(for: fileRef.orgId)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: orgDir.path), [fileRef.id])
    }

    func test_unreadableStamp_refetches() async throws {
        let service = self.makeService()
        let fileRef = Self.fileRef(chdate: Self.v1Date)
        try self.plantCopy("legacy", for: fileRef, service: service)
        try Data("not a date".utf8).write(to: self.stampURL(for: fileRef))
        Self.serve("version 1")

        let url = try await service.download(fileRef, jsonApiBaseUrl: Self.baseURL)

        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "version 1")
        XCTAssertEqual(try self.stampText(for: fileRef), String(Self.v1Date.timeIntervalSinceReferenceDate))
    }

    // MARK: - Offline

    /// Offline the outdated copy is served. `download` returns only a URL,
    /// so the caller cannot tell it apart from a current one; the stamp
    /// stays at the old version, so the next online open fetches again.
    func test_offline_servesStaleCopy_andRefetchesOnceOnline() async throws {
        let service = self.makeService()
        let replaced = Self.fileRef(chdate: Self.v2Date)
        Self.serve("version 1")
        _ = try await service.download(Self.fileRef(chdate: Self.v1Date), jsonApiBaseUrl: Self.baseURL)
        Self.goOffline()

        let stale = try await service.download(replaced, jsonApiBaseUrl: Self.baseURL)

        XCTAssertEqual(try String(contentsOf: stale, encoding: .utf8), "version 1")
        XCTAssertEqual(try self.stampText(for: replaced), String(Self.v1Date.timeIntervalSinceReferenceDate))

        Self.serve("version 2")
        let fresh = try await service.download(replaced, jsonApiBaseUrl: Self.baseURL)
        XCTAssertEqual(try String(contentsOf: fresh, encoding: .utf8), "version 2")
    }

    func test_offline_withoutCopy_throwsTransport() async {
        let service = self.makeService()
        Self.goOffline()

        await self.assertDownloadFails(service, Self.fileRef(chdate: Self.v1Date)) { error in
            guard case .transport = error as? FileDownloadError else {
                return XCTFail("expected .transport, got \(error)")
            }
        }
    }

    /// A missing token (refresh impossible offline) is a transport error too.
    func test_tokenUnavailable_servesStaleCopy() async throws {
        let tokenAvailable = LockedValue(true)
        let service = self.makeService(tokenProvider: { _ in
            guard tokenAvailable.value else { throw URLError(.notConnectedToInternet) }
            return "token"
        })
        Self.serve("version 1")
        _ = try await service.download(Self.fileRef(chdate: Self.v1Date), jsonApiBaseUrl: Self.baseURL)
        tokenAvailable.mutate { $0 = false }

        let url = try await service.download(Self.fileRef(chdate: Self.v2Date), jsonApiBaseUrl: Self.baseURL)

        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "version 1")
    }

    /// A cancelled refetch is a cancellation, not "offline" – no stale copy.
    func test_cancelledRefetch_isNotAnsweredWithStaleCopy() async throws {
        let service = self.makeService()
        Self.serve("version 1")
        _ = try await service.download(Self.fileRef(chdate: Self.v1Date), jsonApiBaseUrl: Self.baseURL)
        MockURLProtocol.handler = { _ in throw URLError(.cancelled) }

        await self.assertDownloadFails(service, Self.fileRef(chdate: Self.v2Date)) { error in
            XCTAssertTrue(error is CancellationError, "expected CancellationError, got \(error)")
        }
    }

    // MARK: - Server cannot deliver right now

    /// A server error is temporary: the outdated copy is served and keeps its
    /// old stamp, so the next open tries again.
    func test_serverError5xx_withStaleCopy_servesStaleCopy() async throws {
        for status in [500, 502, 503] {
            MockURLProtocol.reset()
            let service = self.makeService()
            let replaced = Self.fileRef(id: "fr-\(status)", chdate: Self.v2Date)
            try await self.cacheVersion1(of: replaced, service: service)
            Self.serve("<html>error</html>", status: status)

            let url = try await service.download(replaced, jsonApiBaseUrl: Self.baseURL)

            XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "version 1", "status \(status)")
            XCTAssertEqual(
                try self.stampText(for: replaced),
                String(Self.v1Date.timeIntervalSinceReferenceDate),
                "status \(status)"
            )
        }
    }

    func test_serverError5xx_withoutCopy_throws() async {
        let service = self.makeService()
        Self.serve("<html>error</html>", status: 503)

        await self.assertDownloadFails(service, Self.fileRef(chdate: Self.v1Date)) { error in
            XCTAssertEqual(error as? FileDownloadError, .httpError(status: 503))
        }
    }

    /// A 200 whose body is rejected (error envelope, empty, cut short) is a
    /// failed delivery like a 5xx: the outdated copy is served.
    func test_rejectedBody_withStaleCopy_servesStaleCopy() async throws {
        for (index, fault) in Self.rejectedBodies.enumerated() {
            MockURLProtocol.reset()
            let service = self.makeService()
            let replaced = Self.fileRef(id: "fr-body-\(index)", chdate: Self.v2Date, filesize: 2_048)
            try await self.cacheVersion1(of: replaced, service: service)
            Self.serve(fault.body, headers: fault.headers)

            let url = try await service.download(replaced, jsonApiBaseUrl: Self.baseURL)

            XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "version 1", fault.label)
        }
    }

    func test_rejectedBody_withoutCopy_throwsAndCachesNothing() async {
        for (index, fault) in Self.rejectedBodies.enumerated() {
            MockURLProtocol.reset()
            let service = self.makeService()
            let fileRef = Self.fileRef(id: "fr-body-\(index)", chdate: Self.v1Date, filesize: 2_048)
            Self.serve(fault.body, headers: fault.headers)

            await self.assertDownloadFails(service, fileRef) { error in
                guard case .transport = error as? FileDownloadError else {
                    return XCTFail("\(fault.label): expected .transport, got \(error)")
                }
            }
            let localUrl = await service.localUrl(for: fileRef)
            XCTAssertNil(localUrl, fault.label)
        }
    }

    // MARK: - Access gone

    /// The file was withdrawn (403) or deleted (404): the error is reported
    /// and copy and stamp are evicted, so it is not readable offline either.
    func test_withdrawnOrDeleted_throws_andEvictsCopyAndStamp() async throws {
        for status in [403, 404] {
            MockURLProtocol.reset()
            let service = self.makeService()
            let replaced = Self.fileRef(id: "fr-\(status)", chdate: Self.v2Date)
            let cachedUrl = try await self.cacheVersion1(of: replaced, service: service)
            Self.serve("", status: status)

            await self.assertDownloadFails(service, replaced) { error in
                XCTAssertEqual(error as? FileDownloadError, .httpError(status: status))
            }

            XCTAssertFalse(FileManager.default.fileExists(atPath: cachedUrl.path), "status \(status)")
            XCTAssertFalse(
                FileManager.default.fileExists(atPath: self.stampURL(for: replaced).path),
                "status \(status)"
            )
            XCTAssertFalse(
                FileManager.default.fileExists(atPath: cachedUrl.deletingLastPathComponent().path),
                "status \(status)"
            )

            Self.goOffline()
            await self.assertDownloadFails(service, replaced) { error in
                guard case .transport = error as? FileDownloadError else {
                    return XCTFail("status \(status): expected .transport, got \(error)")
                }
            }
        }
    }

    /// Only the withdrawn file goes; other entries stay.
    func test_withdrawnFile_evictsOnlyItsOwnEntry() async throws {
        let service = self.makeService()
        let kept = Self.fileRef(id: "fr-kept", chdate: Self.v1Date)
        let withdrawn = Self.fileRef(id: "fr-withdrawn", chdate: Self.v2Date)
        Self.serve("x")
        _ = try await service.download(kept, jsonApiBaseUrl: Self.baseURL)
        try await self.cacheVersion1(of: withdrawn, service: service)
        Self.serve("", status: 404)

        await self.assertDownloadFails(service, withdrawn) { _ in }

        let keptUrl = await service.localUrl(for: kept)
        XCTAssertNotNil(keptUrl)
        XCTAssertTrue(FileManager.default.fileExists(atPath: self.stampURL(for: kept).path))
    }

    /// Lost authentication is reported, not hidden behind the outdated copy;
    /// the copy stays on disk – the file itself was not withdrawn.
    func test_unauthorized_withStaleCopy_throws_andKeepsCopy() async throws {
        let service = self.makeService(
            tokenProvider: { _ in "token" },
            onUnauthorized: { _ in throw URLError(.userAuthenticationRequired) }
        )
        let replaced = Self.fileRef(chdate: Self.v2Date)
        try await self.cacheVersion1(of: replaced, service: service)
        Self.serve("", status: 401)

        await self.assertDownloadFails(service, replaced) { error in
            XCTAssertEqual(error as? FileDownloadError, .httpError(status: 401))
        }
        let keptUrl = await service.localUrl(for: replaced)
        let kept = try XCTUnwrap(keptUrl)
        XCTAssertEqual(try String(contentsOf: kept, encoding: .utf8), "version 1")
    }

    func test_authRedirect_withStaleCopy_throwsNotAuthenticated_andKeepsCopy() async throws {
        let service = self.makeService()
        let replaced = Self.fileRef(chdate: Self.v2Date)
        try await self.cacheVersion1(of: replaced, service: service)
        Self.serve("<!DOCTYPE html><html>Login</html>", headers: ["Content-Type": "text/html"])

        await self.assertDownloadFails(service, replaced) { error in
            XCTAssertEqual(error as? FileDownloadError, .notAuthenticated)
        }
        let keptUrl = await service.localUrl(for: replaced)
        let kept = try XCTUnwrap(keptUrl)
        XCTAssertEqual(try String(contentsOf: kept, encoding: .utf8), "version 1")
    }

    /// Any other client error (here 400) neither serves nor evicts the copy.
    func test_otherClientError_withStaleCopy_throws_andKeepsCopy() async throws {
        let service = self.makeService()
        let replaced = Self.fileRef(chdate: Self.v2Date)
        try await self.cacheVersion1(of: replaced, service: service)
        Self.serve("", status: 400)

        await self.assertDownloadFails(service, replaced) { error in
            XCTAssertEqual(error as? FileDownloadError, .httpError(status: 400))
        }
        let keptUrl = await service.localUrl(for: replaced)
        XCTAssertNotNil(keptUrl)
    }

    // MARK: - Eviction

    func test_evict_removesCopyAndStamp_soOfflineHasNothingToServe() async throws {
        let service = self.makeService()
        let fileRef = Self.fileRef(chdate: Self.v1Date)
        Self.serve("version 1")
        let url = try await service.download(fileRef, jsonApiBaseUrl: Self.baseURL)

        await service.evict(fileRefIds: [fileRef.id], orgId: Self.orgId)

        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: self.stampURL(for: fileRef).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.deletingLastPathComponent().path))
        let localUrl = await service.localUrl(for: fileRef)
        XCTAssertNil(localUrl)

        Self.goOffline()
        await self.assertDownloadFails(service, fileRef) { error in
            guard case .transport = error as? FileDownloadError else {
                return XCTFail("expected .transport, got \(error)")
            }
        }
    }

    func test_evict_thenDownload_fetchesAgain() async throws {
        let service = self.makeService()
        let fileRef = Self.fileRef(chdate: Self.v1Date)
        Self.serve("version 1")
        _ = try await service.download(fileRef, jsonApiBaseUrl: Self.baseURL)
        await service.evict(fileRefIds: [fileRef.id], orgId: Self.orgId)
        MockURLProtocol.recordedRequests = []

        _ = try await service.download(fileRef, jsonApiBaseUrl: Self.baseURL)

        XCTAssertEqual(MockURLProtocol.recordedRequests.count, 1)
    }

    func test_evict_leavesOtherIdsAndOtherOrgsUntouched() async throws {
        let service = self.makeService()
        let evicted = Self.fileRef(id: "fr-evicted", chdate: Self.v1Date)
        let kept = Self.fileRef(id: "fr-kept", chdate: Self.v1Date)
        let otherOrg = Self.fileRef(id: "fr-evicted", orgId: "other-org", chdate: Self.v1Date)
        Self.serve("x")
        for fileRef in [evicted, kept, otherOrg] {
            _ = try await service.download(fileRef, jsonApiBaseUrl: Self.baseURL)
        }

        await service.evict(fileRefIds: ["fr-evicted", "fr-never-cached"], orgId: Self.orgId)

        let evictedUrl = await service.localUrl(for: evicted)
        let keptUrl = await service.localUrl(for: kept)
        let otherOrgUrl = await service.localUrl(for: otherOrg)
        XCTAssertNil(evictedUrl)
        XCTAssertNotNil(keptUrl)
        XCTAssertNotNil(otherOrgUrl)
        XCTAssertTrue(FileManager.default.fileExists(atPath: self.stampURL(for: kept).path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: self.stampURL(for: otherOrg).path))
    }

    /// Ids come from the server; a traversing id must not let the eviction
    /// reach the org directory or anything above it.
    func test_evict_withTraversingId_staysInsideEntry() async throws {
        let service = self.makeService()
        let kept = Self.fileRef(id: "fr-kept", chdate: Self.v1Date)
        Self.serve("x")
        _ = try await service.download(kept, jsonApiBaseUrl: Self.baseURL)

        await service.evict(fileRefIds: ["..", "../\(Self.orgId)", "/", ""], orgId: Self.orgId)

        let keptUrl = await service.localUrl(for: kept)
        XCTAssertNotNil(keptUrl)
    }

    // MARK: - Stamp stays invisible

    func test_stamp_isNotCountedInCacheSize() async throws {
        let service = self.makeService()
        Self.serve("0123456789")
        _ = try await service.download(Self.fileRef(chdate: Self.v1Date), jsonApiBaseUrl: Self.baseURL)

        let size = try await service.cacheSize(forOrgId: Self.orgId)

        XCTAssertEqual(size, 10)
    }

    /// A cache exactly at its limit is not trimmed – the stamp does not push
    /// it over.
    func test_stamp_doesNotTriggerTrim() async throws {
        let service = self.makeService(maxCacheSize: 10)
        let fileRef = Self.fileRef(chdate: Self.v1Date)
        Self.serve("0123456789")

        let url = try await service.download(fileRef, jsonApiBaseUrl: Self.baseURL)

        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: self.stampURL(for: fileRef).path))
    }

    /// A file the LRU trim deletes takes its stamp and entry folder with it.
    func test_trim_removesStampAndEntryFolder_ofTrimmedFile() async throws {
        let service = self.makeService(maxCacheSize: 10)
        let old = Self.fileRef(id: "fr-old", chdate: Self.v1Date)
        let new = Self.fileRef(id: "fr-new", chdate: Self.v1Date)
        Self.serve("0123456789")
        let oldUrl = try await service.download(old, jsonApiBaseUrl: Self.baseURL)
        var values = URLResourceValues()
        values.contentAccessDate = Date(timeIntervalSince1970: 1_000_000)
        values.contentModificationDate = Date(timeIntervalSince1970: 1_000_000)
        var target = oldUrl
        try target.setResourceValues(values)

        // Pushes the cache over its limit; the download trims the oldest.
        let newUrl = try await service.download(new, jsonApiBaseUrl: Self.baseURL)

        XCTAssertFalse(FileManager.default.fileExists(atPath: oldUrl.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: self.stampURL(for: old).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: oldUrl.deletingLastPathComponent().path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: newUrl.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: self.stampURL(for: new).path))
    }

    /// A server file literally named like the stamp is stored under a
    /// sanitised name and cannot overwrite it (or be overwritten by it).
    func test_fileNamedLikeStamp_doesNotCollideWithStamp() async throws {
        let service = self.makeService()
        let fileRef = Self.fileRef(name: FileDownloadService.versionStampName, chdate: Self.v1Date)
        Self.serve("payload")

        let url = try await service.download(fileRef, jsonApiBaseUrl: Self.baseURL)

        XCTAssertNotEqual(url, self.stampURL(for: fileRef))
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "payload")
        XCTAssertEqual(try self.stampText(for: fileRef), String(Self.v1Date.timeIntervalSinceReferenceDate))
    }

    /// A file renamed and replaced on the server gets a new entry; the copy
    /// under the former name does not linger next to it.
    func test_renamedFile_replacesEntry_withoutOrphanedCopy() async throws {
        let service = self.makeService()
        let before = Self.fileRef(name: "folien-alt.pdf", chdate: Self.v1Date)
        let after = Self.fileRef(name: "folien-neu.pdf", chdate: Self.v2Date)
        Self.serve("0123456789")
        let oldUrl = try await service.download(before, jsonApiBaseUrl: Self.baseURL)
        Self.serve("abc")

        let newUrl = try await service.download(after, jsonApiBaseUrl: Self.baseURL)

        XCTAssertEqual(try String(contentsOf: newUrl, encoding: .utf8), "abc")
        XCTAssertFalse(FileManager.default.fileExists(atPath: oldUrl.path))
        let size = try await service.cacheSize(forOrgId: Self.orgId)
        XCTAssertEqual(size, 3)
    }

    // MARK: - Helpers

    private func makeService(
        maxCacheSize: Int64 = FileDownloadService.defaultMaxCacheSize,
        tokenProvider: (@Sendable (String) async throws -> String)? = nil,
        onUnauthorized: (@Sendable (String) async throws -> Void)? = nil
    ) -> FileDownloadService {
        FileDownloadService(
            session: MockURLProtocol.makeSession(),
            baseDir: self.tmpRoot,
            tokenProvider: tokenProvider,
            onUnauthorized: onUnauthorized,
            maxCacheSize: maxCacheSize
        )
    }

    /// Bodies a 200 can carry that are rejected as not the file.
    private static let rejectedBodies: [(label: String, body: String, headers: [String: String])] = [
        ("jsonapi envelope", #"{"errors":[{"status":"500"}]}"#, ["Content-Type": "application/vnd.api+json"]),
        ("empty body", "", [:]),
        ("short body", "0123", ["Content-Length": "2048"])
    ]

    /// Caches "version 1" of `fileRef`'s id under an older `chdate`, so a
    /// download of `fileRef` has to refetch.
    @discardableResult
    private func cacheVersion1(of fileRef: FileRef, service: FileDownloadService) async throws -> URL {
        Self.serve("version 1")
        let old = Self.fileRef(id: fileRef.id, orgId: fileRef.orgId, name: fileRef.name, chdate: Self.v1Date)
        return try await service.download(old, jsonApiBaseUrl: Self.baseURL)
    }

    private static func serve(_ body: String, status: Int = 200, headers: [String: String] = [:]) {
        MockURLProtocol.handler = { request in
            let response = HTTPURLResponse(
                url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers
            )!
            return (response, Data(body.utf8))
        }
    }

    private static func goOffline() {
        MockURLProtocol.handler = { _ in throw URLError(.notConnectedToInternet) }
    }

    private static func fileRef(
        id: String = "fr-1",
        orgId: String = FileCacheFreshnessTests.orgId,
        name: String = "folien.pdf",
        chdate: Date,
        filesize: Int64 = 0
    ) -> FileRef {
        FileRef(
            id: id, orgId: orgId, folderId: "folder-1", name: name,
            filesize: filesize, mimeType: "application/pdf",
            mkdate: Date(timeIntervalSince1970: 0), chdate: chdate
        )
    }

    private func stampURL(for fileRef: FileRef) -> URL {
        FileDownloadService(baseDir: self.tmpRoot).localPath(for: fileRef)
            .deletingLastPathComponent()
            .appendingPathComponent(FileDownloadService.versionStampName)
    }

    private func stampText(for fileRef: FileRef) throws -> String {
        try String(contentsOf: self.stampURL(for: fileRef), encoding: .utf8)
    }

    /// A cached copy as an app version without stamps left it.
    private func plantCopy(_ content: String, for fileRef: FileRef, service: FileDownloadService) throws {
        let path = service.localPath(for: fileRef)
        try FileManager.default.createDirectory(
            at: path.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data(content.utf8).write(to: path)
    }

    private func assertDownloadFails(
        _ service: FileDownloadService,
        _ fileRef: FileRef,
        file: StaticString = #filePath,
        line: UInt = #line,
        _ check: (Error) -> Void
    ) async {
        do {
            let url = try await service.download(fileRef, jsonApiBaseUrl: Self.baseURL)
            XCTFail("expected an error, got \(url.lastPathComponent)", file: file, line: line)
        } catch {
            check(error)
        }
    }
}

/// Refuses every move once stuck, as a full device does.
/// `@unchecked Sendable`: written by the test only between downloads.
private final class StuckFileManager: FileManager, @unchecked Sendable {
    var isStuck = false
    private(set) var refused: URL?

    override func moveItem(at srcURL: URL, to dstURL: URL) throws {
        guard self.isStuck else { return try super.moveItem(at: srcURL, to: dstURL) }
        self.refused = srcURL
        throw CocoaError(.fileWriteOutOfSpace)
    }
}
