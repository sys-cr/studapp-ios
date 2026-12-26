//
//  FileDownloadServerOutputTests.swift
//  StudIpCoreTests / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  PHP warnings in front of a downloaded file. Stud.IP's core route
//  `file-refs/{id}/content` reads `metadata['access_type']` of a file whose
//  `metadata` is `NULL`; with `display_errors` on, PHP 8 writes two warnings
//  in front of the picture while `Content-Length` keeps the picture's size.
//  Such a body was cached as the picture, and ImageIO could not read it.
//

@testable import StudIpCore
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
import XCTest

final class FileDownloadServerOutputTests: StudIpTestCase {
    private static let baseURL = URL(string: "https://studip.example.org/jsonapi.php/v1/")!
    private static let route = "/var/www/studip/lib/classes/JsonApi/Routes/Files/FileRefsContentShow.php"

    /// PHP 8 output with `html_errors` on (the default), as the route
    /// writes it for an ordinary upload.
    static let htmlWarnings = """
    <br />
    <b>Warning</b>:  Trying to access array offset on value of type null in <b>\(route)</b> on line <b>54</b><br />
    <br />
    <b>Warning</b>:  Trying to access array offset on value of type null in <b>\(route)</b> on line <b>82</b><br />

    """

    /// The same with `html_errors` off.
    static let textWarnings = """

    Warning: Trying to access array offset on value of type null in \(route) on line 54

    Warning: Trying to access array offset on value of type null in \(route) on line 82

    """

    /// A 1×1 PNG.
    static let png = Data(base64Encoded:
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=="
    )!

    private var tmpRoot: URL!

    override func setUp() async throws {
        try await super.setUp()
        self.tmpRoot = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("StudIpCoreServerOutput-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: self.tmpRoot, withIntermediateDirectories: true)
        MockURLProtocol.reset()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: self.tmpRoot)
        MockURLProtocol.reset()
        try await super.tearDown()
    }

    private func service() -> FileDownloadService {
        FileDownloadService(session: MockURLProtocol.makeSession(), baseDir: self.tmpRoot)
    }

    private func picture(mimeType: String = "image/png", filesize: Int64 = Int64(png.count)) -> FileRef {
        FileRef(
            id: "a605e05fe4ad18233b5dff033dd1128e", orgId: "org", folderId: "f", name: "Aufbau_Courseware.png",
            filesize: filesize, mimeType: mimeType,
            mkdate: Date(timeIntervalSince1970: 0), chdate: Date(timeIntervalSince1970: 0)
        )
    }

    private static func serve(_ body: Data, contentType: String = "image/png", contentLength: Int? = nil) {
        MockURLProtocol.handler = { request in
            var headers = ["Content-Type": contentType]
            if let contentLength { headers["Content-Length"] = String(contentLength) }
            let response = try HTTPURLResponse(
                url: XCTUnwrap(request.url), statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers
            )!
            return (response, body)
        }
    }

    // MARK: - Detection

    func test_preamble_isFoundInBothDisplayFormats() {
        for warnings in [Self.htmlWarnings, Self.textWarnings] {
            let body = Data(warnings.utf8) + Self.png
            XCTAssertEqual(ServerOutputPreamble.length(in: body), warnings.utf8.count)
        }
    }

    func test_fileWithoutWarnings_hasNoPreamble() {
        XCTAssertNil(ServerOutputPreamble.length(in: Self.png))
        XCTAssertNil(ServerOutputPreamble.length(in: Data("%PDF-1.7\n".utf8)))
        XCTAssertNil(ServerOutputPreamble.length(in: Data("Warning: no line number here\n".utf8)))
        XCTAssertNil(ServerOutputPreamble.length(in: Data()))
    }

    // MARK: - Download

    /// `Content-Length` announces the picture's size, so the end of the
    /// picture never arrives: refused, nothing cached.
    func test_cutShortBody_isRefused_andNotCached() async throws {
        // A picture of realistic size: signature and header, then data.
        let picture = Self.png + Data(repeating: 0x5A, count: 40_000)
        let file = self.picture(filesize: Int64(picture.count))
        let warnings = Data(Self.htmlWarnings.utf8)
        let body = warnings + picture.prefix(picture.count - warnings.count)
        Self.serve(body, contentLength: picture.count)
        let service = self.service()
        do {
            _ = try await service.download(file, jsonApiBaseUrl: Self.baseURL)
            XCTFail("a body with PHP warnings must not be taken as the picture")
        } catch let error as FileDownloadError {
            XCTAssertEqual(error, .serverOutput)
        }
        let cached = await service.localUrl(for: file)
        XCTAssertNil(cached)
    }

    /// Without `Content-Length` the whole picture follows the warnings: it
    /// is cut out and cached byte for byte.
    func test_completeFileAfterWarnings_isKept_withoutThem() async throws {
        Self.serve(Data(Self.textWarnings.utf8) + Self.png)
        let local = try await self.service().download(self.picture(), jsonApiBaseUrl: Self.baseURL)
        XCTAssertEqual(try Data(contentsOf: local), Self.png)
    }

    /// A copy cached before the check is not served again.
    func test_spoiltCachedCopy_isFetchedAgain() async throws {
        let service = self.service()
        Self.serve(Self.png)
        let local = try await service.download(self.picture(), jsonApiBaseUrl: Self.baseURL)
        try (Data(Self.htmlWarnings.utf8) + Self.png).write(to: local)
        let again = try await service.download(self.picture(), jsonApiBaseUrl: Self.baseURL)
        XCTAssertEqual(try Data(contentsOf: again), Self.png)
        XCTAssertEqual(MockURLProtocol.recordedRequests.count, 2)
    }

    /// A log file the server knows no type for starts with such lines on its
    /// own. Lines that name the server's JSON:API code are still not the file.
    func test_unspecificType_isTakenAsItIs_unlessTheLinesNameTheRoute() async throws {
        let log = Data("Warning: Undefined variable $x in /srv/homework/index.php on line 3\ndone\n".utf8)
        Self.serve(log, contentType: "application/octet-stream")
        let file = self.picture(mimeType: "application/octet-stream", filesize: Int64(log.count))
        let local = try await self.service().download(file, jsonApiBaseUrl: Self.baseURL)
        XCTAssertEqual(try Data(contentsOf: local), log)

        let body = Data(Self.textWarnings.utf8)
        XCTAssertEqual(ServerOutputPreamble.length(in: body, mimeType: "application/octet-stream"), body.count)
    }

    /// A text file may start with such lines on its own.
    func test_textFile_isTakenAsItIs() async throws {
        let text = Data(Self.textWarnings.utf8)
        Self.serve(text, contentType: "text/plain")
        let file = self.picture(mimeType: "text/plain", filesize: Int64(text.count))
        let local = try await self.service().download(file, jsonApiBaseUrl: Self.baseURL)
        XCTAssertEqual(try Data(contentsOf: local), text)
    }
}
