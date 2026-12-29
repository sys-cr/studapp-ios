//
//  SendOnceTests.swift
//  StudIpCoreTests / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Mass mail and announcement go out once, although Stud.IP carried a
//  request out whose answer never came.
//

import Foundation
@testable import StudIpCore
#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif
import XCTest

final class SendOnceTests: StudIpTestCase {
    /// What the server keeps, and how it answers.
    private final class Server: @unchecked Sendable {
        var sent: [(id: String, title: String)] = [("old", "Klausur")]
        var keepsPosts = true
        var postStatus = 504
        var listStatus = 200
        private(set) var posts = 0

        func answer(_ request: URLRequest) -> (HTTPURLResponse, Data) {
            let path = request.url?.path ?? ""
            if request.httpMethod == "POST" { return self.post(request) }
            if path.hasSuffix("users/me") { return self.reply(request, 200, Self.user) }
            if path.hasSuffix("memberships") { return self.reply(request, 200, Self.membership) }
            return self.reply(request, self.listStatus, self.list(path))
        }

        private func post(_ request: URLRequest) -> (HTTPURLResponse, Data) {
            self.posts += 1
            if self.keepsPosts { self.sent.insert(("new\(self.posts)", "Klausur"), at: 0) }
            return self.reply(request, self.postStatus, #"{"data":\#(Self.item("new", "Klausur", "messages"))}"#)
        }

        private func list(_ path: String) -> String {
            let type = path.hasSuffix("news") ? "news" : "messages"
            return "{\"data\":[\(self.sent.map { Self.item($0.id, $0.title, type) }.joined(separator: ","))]}"
        }

        private func reply(_ request: URLRequest, _ status: Int, _ json: String) -> (HTTPURLResponse, Data) {
            (MockURLProtocol.jsonApiResponse(url: request.url!, status: status), Data(json.utf8))
        }

        private static let user = """
        {"data":{"type":"users","id":"me","attributes":{"username":"u","formatted-name":"U",
        "family-name":"U","given-name":"U","permission":"dozent","email":"u@example.org"}}}
        """
        private static let membership = """
        {"data":[{"type":"course-memberships","id":"m1","attributes":{"permission":"autor","group":0,"label":""},
        "relationships":{"user":{"data":{"type":"users","id":"u1"}}}}]}
        """

        private static func item(_ id: String, _ title: String, _ type: String) -> String {
            """
            {"type":"\(type)","id":"\(id)","attributes":{"subject":"\(title)","message":"Text","is-read":true,
            "title":"\(title)","content":"Text","mkdate":"2026-10-22T14:37:24+02:00",
            "chdate":"2026-10-22T14:37:24+02:00"}}
            """
        }
    }

    private let server = Server()

    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
        MockURLProtocol.handler = { [server] in server.answer($0) }
    }

    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    private func repository() throws -> JsonApiLecturerCommunicationRepository {
        let base = try XCTUnwrap(URL(string: "https://hs.example/jsonapi.php/v1/"))
        return JsonApiLecturerCommunicationRepository(clientProvider: { _ in
            JsonApiClient(baseURL: base, tokenProvider: { "tok" }, session: MockURLProtocol.makeSession())
        })
    }

    private func mail(_ body: String = "Text", earlier: UnansweredSend? = nil) -> LecturerMassMailInput {
        LecturerMassMailInput(courseId: "c1", orgId: "org", subject: "Klausur", body: body, earlier: earlier)
    }

    /// Sends and returns the attempt reported as unconfirmed.
    private func unconfirmed(_ input: LecturerMassMailInput) async throws -> UnansweredSend {
        do {
            _ = try await self.repository().sendMassMail(input)
        } catch let LecturerCommunicationError.unconfirmed(attempt) {
            return attempt
        }
        throw CocoaError(.featureUnsupported)
    }

    func test_massMail_lostAnswer_isFoundInTheOutbox() async throws {
        let result = try await self.repository().sendMassMail(self.mail())

        XCTAssertEqual(result, LecturerSendResult(recipientCount: 1, createdResourceId: "new1"))
        XCTAssertEqual(self.server.posts, 1)
    }

    func test_announcement_lostAnswer_isFoundAmongTheNews() async throws {
        let result = try await self.repository().sendAnnouncement(LecturerAnnouncementInput(
            courseId: "c1", orgId: "org", title: "Klausur", body: "Text", expiresAt: nil
        ))

        XCTAssertEqual(result.createdResourceId, "new1")
        XCTAssertEqual(self.server.posts, 1)
    }

    func test_nothingArrived_theNextTrySends() async throws {
        self.server.keepsPosts = false
        let attempt = try await self.unconfirmed(self.mail())

        self.server.postStatus = 201
        _ = try await self.repository().sendMassMail(self.mail(earlier: attempt))

        XCTAssertEqual(self.server.posts, 2)
    }

    func test_arrivedLate_theNextTryDoesNotSendAgain() async throws {
        self.server.keepsPosts = false
        let attempt = try await self.unconfirmed(self.mail())

        self.server.sent.insert(("late", "Klausur"), at: 0)
        let result = try await self.repository().sendMassMail(self.mail(earlier: attempt))

        XCTAssertEqual(result.createdResourceId, "late")
        XCTAssertEqual(self.server.posts, 1)
    }

    func test_arrivedLate_aChangedTextIsHeldBack() async throws {
        self.server.keepsPosts = false
        let attempt = try await self.unconfirmed(self.mail())
        self.server.sent.insert(("late", "Klausur"), at: 0)

        do {
            _ = try await self.repository().sendMassMail(self.mail("Anderer Text", earlier: attempt))
            XCTFail("expected the changed text to stay here")
        } catch LecturerCommunicationError.earlierArrived {}

        XCTAssertEqual(self.server.posts, 1)
    }

    func test_outboxNotReadable_nothingGoesOutTwice() async throws {
        self.server.listStatus = 500
        let attempt = try await self.unconfirmed(self.mail())

        let again = try await self.unconfirmed(self.mail(earlier: attempt))

        XCTAssertEqual(again, attempt)
        XCTAssertEqual(self.server.posts, 1)
    }

    func test_refusal_isNoLostAnswer() async throws {
        self.server.postStatus = 403

        do {
            _ = try await self.repository().sendMassMail(self.mail())
            XCTFail("expected a refusal")
        } catch LecturerCommunicationError.notALecturer {}
    }
}
