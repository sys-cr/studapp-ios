// LecturerAnnouncementEditingTests.swift
// StudIpCoreTests / Announcements
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Editing and deleting a course announcement: wire shape of GET / PATCH /
// DELETE `news/{id}`, error mapping, and the cache update afterwards.

@testable import StudIpCore
import XCTest

final class LecturerAnnouncementEditingTests: StudIpTestCase {
    private let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!
    private let orgId = "org"
    private let courseId = "course1"
    private var repository: JsonApiLecturerCommunicationRepository!
    private var cache: FaultAnnouncementRepository!
    private var editor: LecturerAnnouncementEditor!

    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
        let base = self.baseURL
        self.repository = JsonApiLecturerCommunicationRepository(clientProvider: { _ in
            JsonApiClient(baseURL: base, tokenProvider: { "tok" }, session: MockURLProtocol.makeSession())
        })
        self.cache = FaultAnnouncementRepository()
        self.editor = LecturerAnnouncementEditor(remote: self.repository, cache: self.cache)
    }

    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    // MARK: - Fixtures

    private let original = EditableAnnouncement(
        id: "n1",
        title: "Ausfall",
        content: "Zeile 1\n\nZeile 2",
        publicationStart: "2026-10-22T00:00:00+02:00",
        publicationEnd: "2026-11-06T00:00:00+01:00"
    )

    private func newsDocument(title: String = "Neu", content: String = "Text") -> Data {
        let attributes: [String: Any] = [
            "title": title, "content": content,
            "mkdate": "2026-10-22T14:37:24+02:00", "chdate": "2026-10-23T09:00:00+02:00",
            "publication-start": "2026-10-22T00:00:00+02:00", "publication-end": "2026-11-06T00:00:00+01:00",
            "comments-allowed": false
        ]
        let document: [String: Any] = ["data": ["type": "news", "id": "n1", "attributes": attributes]]
        return try! JSONSerialization.data(withJSONObject: document)
    }

    private func respond(status: Int, body: Data = Data()) {
        MockURLProtocol.handler = { request in
            (MockURLProtocol.jsonApiResponse(url: request.url!, status: status), body)
        }
    }

    private func respondError(_ status: Int) {
        self.respond(status: status, body: Data(#"{"errors":[{"status":"\#(status)","title":"x"}]}"#.utf8))
    }

    private func sentAttributes() throws -> [String: Any] {
        let request = try XCTUnwrap(MockURLProtocol.recordedRequests.first)
        let body = try XCTUnwrap(request.httpBody ?? request.httpBodyStream.map(Self.read))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let data = try XCTUnwrap(json["data"] as? [String: Any])
        XCTAssertEqual(data["type"] as? String, "news")
        XCTAssertEqual(data["id"] as? String, "n1")
        return try XCTUnwrap(data["attributes"] as? [String: Any])
    }

    private static func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }

    private func update(
        title: String? = nil,
        body: String? = nil,
        lastVisibleDay: Date? = nil
    ) -> LecturerAnnouncementUpdate {
        LecturerAnnouncementUpdate(
            original: self.original, courseId: self.courseId, orgId: self.orgId,
            title: title, body: body, lastVisibleDay: lastVisibleDay
        )
    }

    private func cached(_ id: String = "n1", courses: Set<String> = ["course1", "course2"]) -> Announcement {
        Announcement(
            id: id, orgId: self.orgId, seminarId: "course1", topic: "Alt", bodyHtml: "Alt", bodyPlain: "Alt",
            mkdate: Date(timeIntervalSince1970: 0), chdate: Date(timeIntervalSince1970: 0), courseIds: courses
        )
    }

    // MARK: - Client: GET

    func test_load_keepsRawContentAndServerDates() async throws {
        self.respond(status: 200, body: self.newsDocument(title: "Ausfall", content: "Zeile 1\n\nZeile 2"))

        let loaded = try await self.repository.announcementForEditing(id: "n1", orgId: self.orgId)

        let request = try XCTUnwrap(MockURLProtocol.recordedRequests.first)
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertTrue(request.url?.path.hasSuffix("/news/n1") == true)
        XCTAssertEqual(loaded.content, "Zeile 1\n\nZeile 2")
        XCTAssertEqual(loaded.editableText, "Zeile 1\n\nZeile 2")
        XCTAssertFalse(loaded.isRichText)
        XCTAssertEqual(loaded.publicationStart, "2026-10-22T00:00:00+02:00")
        XCTAssertEqual(loaded.publicationEnd, "2026-11-06T00:00:00+01:00")
    }

    func test_richTextContent_prefillsItsTextWithParagraphs() {
        let html = EditableAnnouncement(
            id: "n1", title: "t",
            content: "<!--HTML--><p>Liebe <strong>Studierende</strong>,</p><p>A &amp; B<br>Ende</p>",
            publicationStart: "", publicationEnd: ""
        )
        XCTAssertTrue(html.isRichText)
        XCTAssertEqual(html.editableText, "Liebe Studierende,\nA & B\nEnde")
    }

    func test_lastVisibleDay_isTheDayBeforeTheStoredEnd() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "Europe/Berlin"))
        let day = try XCTUnwrap(self.original.lastVisibleDay)
        XCTAssertEqual(
            calendar.dateComponents([.year, .month, .day], from: day),
            DateComponents(year: 2_026, month: 11, day: 5)
        )
    }

    // MARK: - Client: PATCH

    func test_patch_sendsOnlyTheChangedTitleAndTheRequiredDates() async throws {
        self.respond(status: 200, body: self.newsDocument())

        _ = try await self.repository.updateAnnouncement(self.update(title: "Neu"))

        let request = try XCTUnwrap(MockURLProtocol.recordedRequests.first)
        XCTAssertEqual(request.httpMethod, "PATCH")
        XCTAssertTrue(request.url?.path.hasSuffix("/news/n1") == true)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/vnd.api+json")
        let attributes = try self.sentAttributes()
        XCTAssertEqual(attributes["title"] as? String, "Neu")
        XCTAssertNil(attributes["content"], "an untouched body keeps the stored content and its formatting")
        XCTAssertEqual(attributes["publication-start"] as? String, "2026-10-22T00:00:00+02:00")
        XCTAssertEqual(
            attributes["publication-end"] as? String, "2026-11-05T23:59:59+01:00",
            "the unchanged end goes back one second early so the server lands on the same midnight"
        )
    }

    func test_patch_sendsAChangedBodyAndTheChosenDay() async throws {
        self.respond(status: 200, body: self.newsDocument())
        let chosen = Date(timeIntervalSince1970: 1_795_000_000)

        _ = try await self.repository.updateAnnouncement(self.update(body: "Neuer Text", lastVisibleDay: chosen))

        let attributes = try self.sentAttributes()
        XCTAssertNil(attributes["title"])
        XCTAssertEqual(attributes["content"] as? String, "Neuer Text")
        let end = try XCTUnwrap(attributes["publication-end"] as? String)
        XCTAssertEqual(AnnouncementEditText.parse(end), chosen)
    }

    func test_patch_errorsMapToTheComposerVocabulary() async {
        let cases: [(Int, LecturerCommunicationError)] = [
            (403, .notALecturer), (404, .notFound), (422, .invalidInput), (429, .rateLimited)
        ]
        for (status, expected) in cases {
            MockURLProtocol.reset()
            self.respondError(status)
            do {
                _ = try await self.repository.updateAnnouncement(self.update(title: "x"))
                XCTFail("HTTP \(status) must throw")
            } catch {
                XCTAssertEqual(error as? LecturerCommunicationError, expected, "HTTP \(status)")
            }
        }
    }

    func test_patch_serverErrorAndOfflineAreRetryableNetworkErrors() async {
        self.respondError(503)
        do {
            _ = try await self.repository.updateAnnouncement(self.update(title: "x"))
            XCTFail("503 must throw")
        } catch LecturerCommunicationError.network {} catch {
            XCTFail("unexpected \(error)")
        }

        MockURLProtocol.reset()
        MockURLProtocol.handler = { _ in throw URLError(.notConnectedToInternet) }
        do {
            _ = try await self.repository.updateAnnouncement(self.update(title: "x"))
            XCTFail("offline must throw")
        } catch LecturerCommunicationError.network {} catch {
            XCTFail("unexpected \(error)")
        }
    }

    // MARK: - Client: DELETE

    func test_delete_sendsDeleteToTheNewsRoute() async throws {
        self.respond(status: 204)

        try await self.repository.deleteAnnouncement(id: "n1", orgId: self.orgId)

        let request = try XCTUnwrap(MockURLProtocol.recordedRequests.first)
        XCTAssertEqual(request.httpMethod, "DELETE")
        XCTAssertTrue(request.url?.path.hasSuffix("/news/n1") == true)
    }

    func test_delete_forbiddenIsNotALecturer() async {
        self.respondError(403)
        do {
            try await self.repository.deleteAnnouncement(id: "n1", orgId: self.orgId)
            XCTFail("403 must throw")
        } catch {
            XCTAssertEqual(error as? LecturerCommunicationError, .notALecturer)
        }
    }

    // MARK: - Cache

    func test_save_writesTheServerAnswerIntoTheCache() async throws {
        try await self.cache.upsert(self.cached())
        self.respond(status: 200, body: self.newsDocument(title: "Neu", content: "Text"))

        let saved = try await self.editor.save(self.update(title: "Neu"))

        XCTAssertEqual(saved.topic, "Neu")
        let stored = try await self.cache.find(id: "n1", orgId: self.orgId)
        XCTAssertEqual(stored?.topic, "Neu")
        XCTAssertEqual(stored?.bodyPlain, "Text")
    }

    /// The answer of a save still in the air at sign-out belongs to the
    /// previous account.
    func test_save_answeredAfterSignOut_writesNothing() async throws {
        let epoch = SessionEpoch()
        let editor = LecturerAnnouncementEditor(remote: self.repository, cache: self.cache, sessionEpoch: epoch)
        let body = self.newsDocument(title: "Neu", content: "Text")
        MockURLProtocol.handler = { request in
            epoch.advance()
            return (MockURLProtocol.jsonApiResponse(url: request.url!, status: 200), body)
        }

        _ = try await editor.save(self.update(title: "Neu"))

        let stored = try await self.cache.find(id: "n1", orgId: self.orgId)
        XCTAssertNil(stored)
    }

    func test_save_rejected_leavesTheCacheAlone() async throws {
        let before = self.cached()
        try await self.cache.upsert(before)
        self.respondError(403)

        do {
            _ = try await self.editor.save(self.update(title: "Neu"))
            XCTFail("403 must throw")
        } catch {}

        let stored = try await self.cache.find(id: "n1", orgId: self.orgId)
        XCTAssertEqual(stored, before)
    }

    func test_save_notFound_dropsTheCachedCopy() async throws {
        try await self.cache.upsert(self.cached())
        self.respondError(404)

        do {
            _ = try await self.editor.save(self.update(title: "Neu"))
            XCTFail("404 must throw")
        } catch {
            XCTAssertEqual(error as? LecturerCommunicationError, .notFound)
        }

        let stored = try await self.cache.find(id: "n1", orgId: self.orgId)
        XCTAssertNil(stored)
    }

    func test_load_notFound_dropsTheCachedCopy() async throws {
        try await self.cache.upsert(self.cached())
        self.respondError(404)

        do {
            _ = try await self.editor.load(id: "n1", orgId: self.orgId)
            XCTFail("404 must throw")
        } catch {}

        let stored = try await self.cache.find(id: "n1", orgId: self.orgId)
        XCTAssertNil(stored)
    }

    func test_delete_removesTheCachedCopyOnly() async throws {
        try await self.cache.upsert(self.cached())
        try await self.cache.upsert(self.cached("n2"))
        self.respond(status: 204)

        try await self.editor.delete(id: "n1", orgId: self.orgId)

        let remaining = try await self.cache.all(forOrgId: self.orgId).map(\.id)
        XCTAssertEqual(remaining, ["n2"])
    }

    func test_delete_alreadyGoneOnTheServer_countsAsDeleted() async throws {
        try await self.cache.upsert(self.cached())
        self.respondError(404)

        try await self.editor.delete(id: "n1", orgId: self.orgId)

        let stored = try await self.cache.find(id: "n1", orgId: self.orgId)
        XCTAssertNil(stored)
    }

    func test_delete_offline_keepsTheCachedCopy() async throws {
        try await self.cache.upsert(self.cached())
        MockURLProtocol.handler = { _ in throw URLError(.notConnectedToInternet) }

        do {
            try await self.editor.delete(id: "n1", orgId: self.orgId)
            XCTFail("offline must throw")
        } catch {}

        let stored = try await self.cache.find(id: "n1", orgId: self.orgId)
        XCTAssertNotNil(stored)
    }
}
