//
//  FileDownloadFaultTests.swift
//  StudIpCoreTests / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The file download under every transport fault. The cache is served
//  offline and never re-fetched once a file is in it, so whatever a failed
//  download leaves there – an HTML error page, an empty file, half a body –
//  is what the user gets to see from then on.
//

@testable import StudIpCore
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
import XCTest

final class FileDownloadFaultTests: StudIpTestCase {
    private static let orgId = "fault-org"
    private static let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!
    private var tmpRoot: URL!

    override func setUp() async throws {
        try await super.setUp()
        self.tmpRoot = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("StudIpCoreFileDownloadFaults-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: self.tmpRoot, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: self.tmpRoot)
        MockURLProtocol.reset()
        try await super.tearDown()
    }

    func test_download_survivesEveryFault_andCachesNothing() async throws {
        let root = try XCTUnwrap(self.tmpRoot)
        try await FaultMatrix.assertSurvivesEveryFault(scopes: [.everyRequest]) {
            let vault = FaultTokenVault()
            // A fresh cache root per run, so one run's leftovers cannot hide
            // behind the next run's idempotent cache hit.
            let cache = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
            let service = FileDownloadService(
                session: MockURLProtocol.makeSession(),
                baseDir: cache,
                tokenProvider: { _ in try vault.current() }
            )
            let fileRef = FileRef(
                id: "r-1", orgId: Self.orgId, folderId: "f-1", name: "Skript.pdf",
                filesize: 2_048, mimeType: "application/pdf",
                mkdate: Date(timeIntervalSince1970: 0), chdate: Date(timeIntervalSince1970: 0)
            )
            return FaultCase(
                operation: {
                    do {
                        let url = try await service.download(fileRef, jsonApiBaseUrl: Self.baseURL)
                        XCTFail("a fault produced a cached file at \(url.lastPathComponent)")
                    } catch is FileDownloadError {} catch {
                        XCTFail("unexpected error type \(type(of: error))")
                    }
                },
                store: { Self.listing(of: cache) },
                vault: vault,
                orgId: Self.orgId
            )
        }
    }

    /// Baseline for the fault run: a complete body of the advertised size is
    /// cached, so the guards above reject faults and not every download.
    func test_download_completeBody_isCached() async throws {
        MockURLProtocol.handler = { request in
            let response = HTTPURLResponse(
                url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/pdf"]
            )!
            return (response, Data(repeating: 0x25, count: 2_048))
        }
        let service = FileDownloadService(session: MockURLProtocol.makeSession(), baseDir: self.tmpRoot)
        let fileRef = FileRef(
            id: "r-1", orgId: Self.orgId, folderId: "f-1", name: "Skript.pdf",
            filesize: 2_048, mimeType: "application/pdf",
            mkdate: Date(timeIntervalSince1970: 0), chdate: Date(timeIntervalSince1970: 0)
        )

        let url = try await service.download(fileRef, jsonApiBaseUrl: Self.baseURL)

        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize
        XCTAssertEqual(size, 2_048)
    }

    /// Stud.IP reports no size for some file types; an unknown size must not
    /// block the download.
    func test_download_unknownSize_isCached() async throws {
        MockURLProtocol.handler = { request in
            let response = HTTPURLResponse(
                url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/pdf"]
            )!
            return (response, Data("%PDF-1.7".utf8))
        }
        let service = FileDownloadService(session: MockURLProtocol.makeSession(), baseDir: self.tmpRoot)
        let fileRef = FileRef(
            id: "r-2", orgId: Self.orgId, folderId: "f-1", name: "Blatt.pdf", mimeType: "application/pdf",
            mkdate: Date(timeIntervalSince1970: 0), chdate: Date(timeIntervalSince1970: 0)
        )

        let url = try await service.download(fileRef, jsonApiBaseUrl: Self.baseURL)

        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    /// Every file below `directory`, relative, sorted.
    private static func listing(of directory: URL) -> String {
        let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)
        let prefix = directory.standardizedFileURL.path
        let paths = (enumerator?.allObjects as? [URL] ?? [])
            .map { $0.standardizedFileURL.path.replacingOccurrences(of: prefix, with: "") }
        return paths.sorted().joined(separator: "\n")
    }
}
