//
//  FileProviderCatalogTests.swift
//  StudIpPlatformTests / FileProvider
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The JSON:API side of the Files-app integration against a stubbed
//  Stud.IP: which routes a listing costs, how the course folder tree maps
//  onto items, and how content is fetched.
//

import FileProvider
@testable import StudIpCore
@testable import StudIpPlatform
import XCTest

final class FileProviderCatalogTests: XCTestCase {
    private let base = URL(string: "https://studip.example/jsonapi.php/v1/")!
    private var downloads: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        CatalogStubProtocol.reset()
        self.downloads = FileManager.default.temporaryDirectory
            .appendingPathComponent("fp-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: self.downloads, withIntermediateDirectories: true)
    }

    override func tearDown() {
        CatalogStubProtocol.reset()
        try? FileManager.default.removeItem(at: self.downloads)
        super.tearDown()
    }

    private func makeCatalog(token: @escaping @Sendable () async throws -> String = { "tok" }) -> FileProviderCatalog {
        let context = FileProviderContext(orgId: "org", jsonApiBaseURL: self.base)!
        let session = CatalogStubProtocol.makeSession()
        return FileProviderCatalog(
            context: context,
            tokenProvider: token,
            apiSession: session,
            downloadSession: session,
            appVersion: "1.4.0",
            now: { Date(timeIntervalSince1970: 1_780_000_000) }
        )
    }

    // MARK: - Root

    func test_rootListsTheCurrentSemestersCourses() async throws {
        CatalogStubProtocol.routes = [
            "/users/me": (200, Fixture.me),
            "/semesters": (200, Fixture.semesters),
            "/users/u1/courses": (200, Fixture.courses)
        ]
        let items = try await self.makeCatalog().children(of: .root)
        XCTAssertEqual(items.map(\.filename), ["Algebra", "Vorlesung: Logik"])
        XCTAssertTrue(CatalogStubProtocol.queries(for: "/users/u1/courses")
            .allSatisfy { $0.contains("filter%5Bsemester%5D=s2") || $0.contains("filter[semester]=s2") })
    }

    func test_rootFallsBackToAllCoursesWithoutACurrentSemester() async throws {
        CatalogStubProtocol.routes = [
            "/users/me": (200, Fixture.me),
            "/semesters": (200, #"{"data":[]}"#),
            "/users/u1/courses": (200, Fixture.courses)
        ]
        _ = try await self.makeCatalog().children(of: .root)
        XCTAssertFalse(CatalogStubProtocol.queries(for: "/users/u1/courses").contains { $0.contains("semester") })
    }

    // MARK: - Course and folder tree

    func test_courseShowsTheRootFoldersContentWithoutTheRootFolderItself() async throws {
        CatalogStubProtocol.routes = [
            "/courses/c1/folders": (200, Fixture.courseFolders),
            "/folders/root1/file-refs": (200, Fixture.rootFiles)
        ]
        let items = try await self.makeCatalog().children(of: .course("c1"))
        XCTAssertEqual(items.map(\.filename), ["Skripte", "Blatt.pdf"])
        XCTAssertTrue(items.allSatisfy { $0.parentItemIdentifier == FileProviderNode.course("c1").identifier })
    }

    func test_courseWithoutFileAccessIsEmpty() async throws {
        CatalogStubProtocol.routes = ["/courses/c1/folders": (403, #"{"errors":[{"status":"403"}]}"#)]
        let items = try await self.makeCatalog().children(of: .course("c1"))
        XCTAssertTrue(items.isEmpty)
    }

    func test_folderListsSubfoldersAndFiles() async throws {
        CatalogStubProtocol.routes = [
            "/folders/f1/folders": (200, #"{"data":[]}"#),
            "/folders/f1/file-refs": (200, Fixture.folderFiles)
        ]
        let items = try await self.makeCatalog().children(of: .folder("f1"))
        XCTAssertEqual(items.map(\.filename), ["Kapitel 1.pdf"])
        XCTAssertEqual(items.first?.parentItemIdentifier, FileProviderNode.folder("f1").identifier)
    }

    func test_folderBelowTheCourseRootReportsTheCourseAsParent() async throws {
        CatalogStubProtocol.routes = [
            "/folders/f1": (200, Fixture.folder(id: "f1", parent: "root1", name: "Skripte")),
            "/folders/root1": (200, Fixture.folder(id: "root1", parent: nil, name: ""))
        ]
        let item = try await self.makeCatalog().item(for: .folder("f1"))
        XCTAssertEqual(item.parentItemIdentifier, FileProviderNode.course("c1").identifier)
    }

    func test_courseRootFolderIsNotAnItem() async {
        CatalogStubProtocol.routes = ["/folders/root1": (200, Fixture.folder(id: "root1", parent: nil, name: ""))]
        do {
            _ = try await self.makeCatalog().item(for: .folder("root1"))
            XCTFail("expected noSuchItem")
        } catch {
            XCTAssertEqual((error as? NSFileProviderError)?.code, .noSuchItem)
        }
    }

    func test_expiredSessionAsksForSignIn() async {
        CatalogStubProtocol.routes = ["/folders/f1/folders": (401, "")]
        do {
            _ = try await self.makeCatalog().children(of: .folder("f1"))
            XCTFail("expected notAuthenticated")
        } catch {
            XCTAssertEqual((error as? NSFileProviderError)?.code, .notAuthenticated)
        }
    }

    // MARK: - Content

    func test_contentIsDownloadedFromTheOrgsOwnHost() async throws {
        CatalogStubProtocol.routes = [
            "/file-refs/r1": (200, Fixture.fileRef),
            "/folders/f1": (200, Fixture.folder(id: "f1", parent: "root1", name: "Skripte")),
            "/folders/root1": (200, Fixture.folder(id: "root1", parent: nil, name: "")),
            "/file-refs/r1/content": (200, "%PDF-1.7")
        ]
        let (url, item) = try await self.makeCatalog().downloadContent(fileId: "r1", into: self.downloads)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "%PDF-1.7")
        XCTAssertTrue(url.path.hasPrefix(self.downloads.path))
        XCTAssertEqual(item.parentItemIdentifier, FileProviderNode.folder("f1").identifier)
        XCTAssertEqual(CatalogStubProtocol.hosts(for: "/file-refs/r1/content"), ["studip.example"])
        XCTAssertEqual(CatalogStubProtocol.authorization(for: "/file-refs/r1/content"), "Bearer tok")
        for path in ["/file-refs/r1", "/file-refs/r1/content"] {
            let versions = CatalogStubProtocol.matching(path).map { $0.value(forHTTPHeaderField: "X-App-Version") }
            XCTAssertEqual(versions, ["1.4.0"], path)
        }
    }

    func test_redirects_stayOnTheSite() throws {
        let content = try XCTUnwrap(URL(string: "https://uni.example/studip/jsonapi.php/v1/file-refs/r1/content"))
        for (target, follows) in [
            ("https://uni.example/studip/jsonapi.php/v1/other", true),
            ("https://uni.example:443/studip/jsonapi.php/v1/other", true),
            ("https://uni.example:8443/studip/jsonapi.php/v1/other", false),
            ("https://uni.example/other/jsonapi.php/v1/x", false),
            ("https://cdn.example/studip/jsonapi.php/v1/x", false)
        ] {
            let url = try XCTUnwrap(URL(string: target))
            XCTAssertEqual(SameOriginRedirectPolicy.follows(url, from: content), follows, target)
        }
    }

    func test_htmlInsteadOfTheFileMeansTheSessionIsGone() async {
        CatalogStubProtocol.routes = [
            "/file-refs/r1": (200, Fixture.fileRef),
            "/folders/f1": (200, Fixture.folder(id: "f1", parent: "root1", name: "Skripte")),
            "/folders/root1": (200, Fixture.folder(id: "root1", parent: nil, name: "")),
            "/file-refs/r1/content": (200, "<html>login</html>")
        ]
        CatalogStubProtocol.contentTypes["/file-refs/r1/content"] = "text/html; charset=utf-8"
        do {
            _ = try await self.makeCatalog().downloadContent(fileId: "r1", into: self.downloads)
            XCTFail("expected notAuthenticated")
        } catch {
            XCTAssertEqual((error as? NSFileProviderError)?.code, .notAuthenticated)
        }
    }

    func test_responseFromAnotherHostIsRejected() throws {
        let response = try XCTUnwrap(try HTTPURLResponse(
            url: XCTUnwrap(URL(string: "https://cdn.elsewhere.example/file")), statusCode: 200, httpVersion: nil,
            headerFields: nil
        ))
        XCTAssertThrowsError(
            try FileProviderCatalog.validateContentResponse(
                response,
                origin: self.base,
                expectedMimeType: "application/pdf"
            )
        )
    }
}

// MARK: - Fixtures

private enum Fixture {
    static let me = #"{"data":{"type":"users","id":"u1","attributes":{}}}"#

    static let semesters = """
    {"data":[
      {"type":"semesters","id":"s1","attributes":{"title":"WS","token":"","start":0,"end":1000,
        "start-of-lectures":0,"end-of-lectures":1000,"visible":true,"is-current":false}},
      {"type":"semesters","id":"s2","attributes":{"title":"SS","token":"","start":1770000000,"end":1790000000,
        "start-of-lectures":1770000000,"end-of-lectures":1790000000,"visible":true,"is-current":true}}
    ]}
    """

    static let courses = """
    {"data":[
      {"type":"courses","id":"c2","attributes":{"title":"Vorlesung: INF.2 Logik","course-type":1}},
      {"type":"courses","id":"c1","attributes":{"title":"Algebra","course-type":1}}
    ]}
    """

    static func folderJSON(id: String, parent: String?, name: String, readable: Bool = true) -> String {
        let parentData = parent.map { #"{"type":"folders","id":"\#($0)"}"# } ?? "null"
        return """
        {"type":"folders","id":"\(id)","attributes":{"folder-type":"StandardFolder","name":"\(name)",
          "is-readable":\(readable),"is-writable":false,"is-empty":false,"mkdate":0,"chdate":0},
         "relationships":{"parent":{"data":\(parentData)},"range":{"data":{"type":"courses","id":"c1"}}}}
        """
    }

    static func folder(id: String, parent: String?, name: String) -> String {
        #"{"data":\#(self.folderJSON(id: id, parent: parent, name: name))}"#
    }

    static let courseFolders = """
    {"data":[
      \(folderJSON(id: "root1", parent: nil, name: "")),
      \(folderJSON(id: "f1", parent: "root1", name: "Skripte")),
      \(folderJSON(id: "f2", parent: "f1", name: "Tief")),
      \(folderJSON(id: "f3", parent: "root1", name: "Gesperrt", readable: false))
    ]}
    """

    static func fileJSON(id: String, name: String, parent: String) -> String {
        """
        {"type":"file-refs","id":"\(id)","attributes":{"name":"\(name)","filesize":10,"mime-type":"application/pdf",
          "downloads":0,"is-downloadable":true,"mkdate":0,"chdate":0},
         "relationships":{"parent":{"data":{"type":"folders","id":"\(parent)"}}}}
        """
    }

    static let rootFiles = #"{"data":[\#(fileJSON(id: "r0", name: "Blatt.pdf", parent: "root1"))]}"#
    static let folderFiles = #"{"data":[\#(fileJSON(id: "r1", name: "Kapitel 1.pdf", parent: "f1"))]}"#
    static let fileRef = #"{"data":\#(fileJSON(id: "r1", name: "Kapitel 1.pdf", parent: "f1"))}"#
}

// MARK: - URLProtocol stub routed by path

private final class CatalogStubProtocol: URLProtocol {
    nonisolated(unsafe) static var routes: [String: (Int, String)] = [:]
    nonisolated(unsafe) static var contentTypes: [String: String] = [:]
    nonisolated(unsafe) static var requests: [URLRequest] = []
    private static let lock = NSLock()

    static func reset() {
        self.lock.withLock {
            self.routes = [:]
            self.contentTypes = [:]
            self.requests = []
        }
    }

    static func makeSession() -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [CatalogStubProtocol.self]
        return URLSession(configuration: config)
    }

    static func relativePath(_ url: URL) -> String {
        url.path.replacingOccurrences(of: "/jsonapi.php/v1", with: "")
    }

    static func matching(_ path: String) -> [URLRequest] {
        self.lock.withLock { self.requests.filter { $0.url.map(self.relativePath) == path } }
    }

    static func queries(for path: String) -> [String] {
        self.matching(path).map { $0.url?.query ?? "" }
    }

    static func hosts(for path: String) -> [String] {
        self.matching(path).compactMap { $0.url?.host }
    }

    static func authorization(for path: String) -> String? {
        self.matching(path).first?.value(forHTTPHeaderField: "Authorization")
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = self.request.url else { return }
        let path = Self.relativePath(url)
        let (status, body, contentType) = Self.lock.withLock { () -> (Int, String, String) in
            Self.requests.append(self.request)
            let route = Self.routes[path] ?? (404, #"{"errors":[{"status":"404"}]}"#)
            return (route.0, route.1, Self.contentTypes[path] ?? "application/vnd.api+json")
        }
        let response = HTTPURLResponse(
            url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": contentType]
        )!
        self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        self.client?.urlProtocol(self, didLoad: Data(body.utf8))
        self.client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
