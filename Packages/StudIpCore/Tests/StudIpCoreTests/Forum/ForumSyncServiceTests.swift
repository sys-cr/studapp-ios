//
//  ForumSyncServiceTests.swift
//  StudIpCoreTests / Forum
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Decoding, caching and writing of the forum against recorded responses:
//  authors and reactions from `included`, who a discussion belongs to,
//  losing access, a reply whose answer cannot be stored, and the stop at
//  sign-out.
//

@testable import StudIpCore
import XCTest

final class ForumSyncServiceTests: StudIpTestCase {
    private typealias F = ForumFixtures
    private let baseURL = URL(string: "https://hs.example/jsonapi.php/v1/")!

    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
    }

    override func tearDown() {
        MockURLProtocol.reset()
        super.tearDown()
    }

    // MARK: - Discussions

    func test_discussions_areDecodedWithTypeStateAndCounts() async throws {
        let discussions = InMemoryForumDiscussionRepository()
        try self.serve("forum-discussions")

        try await self.service(discussions: discussions).syncDiscussions(courseId: "course-1", orgId: F.orgId)

        let request = try XCTUnwrap(MockURLProtocol.recordedRequests.first?.url)
        XCTAssertTrue(request.path.hasSuffix("courses/course-1/forum-discussions"))
        XCTAssertFalse(request.query?.contains("user") == true)
        let stored = try await discussions.all(forCourseId: "course-1", orgId: F.orgId)
        XCTAssertEqual(stored.map(\.id), ["discussion-1", "discussion-2"])
        XCTAssertEqual(stored[0].title, "Frage zu [Blatt 3](https://example.org)")
        XCTAssertEqual(stored[0].discussionType, ForumDiscussionType(id: "1", name: "Fragen", icon: "question"))
        XCTAssertEqual(stored[0].postingsCount, 2)
        XCTAssertEqual(stored[0].unreadPostingsCount, 1)
        XCTAssertEqual(stored[0].sortDate, ISO8601DateFormatter().date(from: "2026-12-19T11:26:13+01:00"))
        XCTAssertFalse(stored[0].isClosed)
        XCTAssertNil(stored[0].author, "the relationship alone must not name whoever opened the discussion")
        XCTAssertTrue(stored[1].isClosed)
        XCTAssertTrue(stored[1].isSticky)
        XCTAssertNil(stored[1].recentActivity)
    }

    func test_discussions_keepTheKnownAuthor_andDropVanishedOnesWithTheirPostings() async throws {
        let author = ForumAuthor(id: "user-other", name: "Maxi Muster")
        let discussions = InMemoryForumDiscussionRepository([
            F.discussion("discussion-1", author: author), F.discussion("gone"),
            F.discussion("elsewhere", courseId: "course-2")
        ])
        let postings = InMemoryForumPostingRepository([
            F.posting("a", discussionId: "discussion-1"), F.posting("b", discussionId: "gone"),
            F.posting("c", discussionId: "elsewhere")
        ])
        try self.serve("forum-discussions")

        try await self.service(discussions: discussions, postings: postings)
            .syncDiscussions(courseId: "course-1", orgId: F.orgId)

        let kept = try await discussions.find(id: "discussion-1", orgId: F.orgId)
        XCTAssertEqual(kept?.author, author)
        let remaining = try await postings.all(forOrgId: F.orgId)
        XCTAssertEqual(Set(remaining.map(\.id)), ["a", "c"])
    }

    // MARK: - Marks

    /// The fixture's first discussion belongs to `topic`, see ``serveMarks``.
    func test_marks_nameOwnAndSubscribedDiscussions_andSurviveTheCourseList() async throws {
        let discussions = InMemoryForumDiscussionRepository()
        try self.serveMarks(mine: ["discussion-1"], subscriptions: [("discussion-2", "all")])
        let service = self.service(discussions: discussions)

        try await service.syncMarkedDiscussions(courseId: "course-1", orgId: F.orgId)

        var stored = try await discussions.all(forOrgId: F.orgId)
        XCTAssertEqual(stored.map(\.isMine), [true, false])
        XCTAssertEqual(stored.map(\.isSubscribed), [false, true])
        let queries = MockURLProtocol.recordedRequests.compactMap { $0.url?.query?.removingPercentEncoding }
        XCTAssertTrue(queries.contains { $0.contains("filter[user-ids]=user-me") })
        XCTAssertTrue(queries.contains { $0.contains("include=subject") })

        try self.serve("forum-discussions")
        try await service.syncDiscussions(courseId: "course-1", orgId: F.orgId)
        stored = try await discussions.all(forOrgId: F.orgId)
        XCTAssertEqual(stored.map(\.isMine), [true, false])
        XCTAssertEqual(stored.map(\.isSubscribed), [false, true])
    }

    func test_marks_discussionOutweighsItsTopic() async throws {
        let topic = try XCTUnwrap(self.topicOfTheFirstDiscussion())
        for (own, expected) in [(nil, true), ("none", false)] as [(String?, Bool)] {
            let discussions = InMemoryForumDiscussionRepository()
            let subscriptions = [(topic, "replies_only")] + (own.map { [("discussion-1", $0)] } ?? [])
            try self.serveMarks(mine: [], subscriptions: subscriptions)
            try await self.service(discussions: discussions)
                .syncMarkedDiscussions(courseId: "course-1", orgId: F.orgId)
            let first = try await discussions.find(id: "discussion-1", orgId: F.orgId)
            XCTAssertEqual(first?.isSubscribed, expected)
        }
    }

    func test_marks_theServerDoesNotTell_stayAsTheyWere() async throws {
        let discussions = InMemoryForumDiscussionRepository([
            F.discussion("discussion-1").with(isMine: true, isSubscribed: true)
        ])
        let list = try self.fixture("forum-discussions")
        MockURLProtocol.handler = { request in
            let isMark = request.url!.path.hasSuffix("forum-subscriptions")
                || request.url!.query?.contains("user-ids") == true || request.url!.path.hasSuffix("users/me")
            return isMark
                ? (MockURLProtocol.jsonApiResponse(url: request.url!, status: 403), Data(#"{"errors":[]}"#.utf8))
                : (MockURLProtocol.jsonApiResponse(url: request.url!), list)
        }

        try await self.service(discussions: discussions).syncMarkedDiscussions(courseId: "course-1", orgId: F.orgId)

        let first = try await discussions.find(id: "discussion-1", orgId: F.orgId)
        XCTAssertEqual(first?.title, "Frage zu [Blatt 3](https://example.org)")
        XCTAssertEqual(first?.isMine, true)
        XCTAssertEqual(first?.isSubscribed, true)
    }

    func test_marks_ofAnEmptyForum_costOneRequest() async throws {
        MockURLProtocol.handler = { (MockURLProtocol.jsonApiResponse(url: $0.url!), Data(#"{"data":[]}"#.utf8)) }
        try await self.service().syncMarkedDiscussions(courseId: "course-1", orgId: F.orgId)
        XCTAssertEqual(MockURLProtocol.recordedRequests.count, 1)
    }

    private func topicOfTheFirstDiscussion() throws -> String? {
        let document = try JSONSerialization.jsonObject(with: self.fixture("forum-discussions")) as? [String: Any]
        let first = (document?["data"] as? [[String: Any]])?.first { $0["id"] as? String == "discussion-1" }
        let relationships = first?["relationships"] as? [String: Any]
        let topic = (relationships?["topic"] as? [String: Any])?["data"] as? [String: Any]
        return topic?["id"] as? String
    }

    /// The recorded list, and what the person has to do with its discussions.
    private func serveMarks(mine: [String], subscriptions: [(subject: String, notification: String)]) throws {
        let list = try self.fixture("forum-discussions")
        let own = mine.map { #"{"type":"forum-discussions","id":"\#($0)","attributes":{}}"# }
        let subscribed = subscriptions.map { subject, notification in
            #"{"type":"forum-subscriptions","id":"s-\#(subject)","#
                + #""attributes":{"notification-type":"\#(notification)"},"#
                + #""relationships":{"subject":{"data":{"type":"forum-topics","id":"\#(subject)"}}}}"#
        }
        MockURLProtocol.handler = { request in
            let url = request.url!
            let body = if url.path.hasSuffix("users/me") {
                Data(#"{"data":{"type":"users","id":"user-me","attributes":{}}}"#.utf8)
            } else if url.path.hasSuffix("forum-subscriptions") {
                Data(#"{"data":[\#(subscribed.joined(separator: ","))]}"#.utf8)
            } else if url.query?.contains("user-ids") == true {
                Data(#"{"data":[\#(own.joined(separator: ","))]}"#.utf8)
            } else {
                list
            }
            return (MockURLProtocol.jsonApiResponse(url: url), body)
        }
    }

    func test_lostAccess_clearsTheCachedForum_forbiddenAndMissing() async throws {
        for status in [403, 404] {
            let discussions = InMemoryForumDiscussionRepository([F.discussion("discussion-1")])
            let postings = InMemoryForumPostingRepository([F.posting("a")])
            self.answer(status: status)
            let service = self.service(discussions: discussions, postings: postings)

            await self.assertThrows(status: status) {
                try await service.syncDiscussions(courseId: "course-1", orgId: F.orgId)
            }

            let left = try await discussions.all(forOrgId: F.orgId)
            let leftPostings = try await postings.all(forOrgId: F.orgId)
            XCTAssertTrue(left.isEmpty)
            XCTAssertTrue(leftPostings.isEmpty)
        }
    }

    func test_serverError_keepsTheCache() async throws {
        let postings = InMemoryForumPostingRepository([F.posting("a")])
        self.answer(status: 500)
        let service = self.service(postings: postings)
        await self.assertThrows(status: 500) {
            try await service.syncPostings(discussionId: "discussion-1", orgId: F.orgId)
        }
        let left = try await postings.all(forOrgId: F.orgId)
        XCTAssertEqual(left.map(\.id), ["a"])
    }

    // MARK: - Postings

    func test_postings_resolveAuthorsParentsAndReactions() async throws {
        let discussions = InMemoryForumDiscussionRepository([F.discussion("discussion-1")])
        let postings = InMemoryForumPostingRepository()
        try self.serve("forum-postings")

        try await self.service(discussions: discussions, postings: postings)
            .syncPostings(discussionId: "discussion-1", orgId: F.orgId)

        let stored = try await postings.forDiscussion("discussion-1", orgId: F.orgId)
        XCTAssertEqual(stored.map(\.id), ["posting-1", "posting-2", "posting-3", "posting-4"])
        XCTAssertEqual(stored[0].author?.name, "Maxi Muster")
        XCTAssertEqual(stored[0].bodyPlain, "Hat jemand Aufgabe 2b verstanden?")
        XCTAssertEqual(stored[0].reactions.map(\.userId), ["user-other", "user-me"])
        XCTAssertEqual(stored[1].parentId, "posting-1")
        let opened = try await discussions.find(id: "discussion-1", orgId: F.orgId)
        XCTAssertEqual(opened?.author?.name, "Maxi Muster")
    }

    func test_ownAnonymousPosting_isStoredWithoutTheName() async throws {
        let postings = InMemoryForumPostingRepository()
        try self.serve("forum-postings")
        try await self.service(postings: postings).syncPostings(discussionId: "discussion-1", orgId: F.orgId)

        let stored = try await postings.forDiscussion("discussion-1", orgId: F.orgId)
        let own = try XCTUnwrap(stored.first { $0.id == "posting-3" })
        XCTAssertTrue(own.isAnonymous)
        XCTAssertEqual(own.author, ForumAuthor(id: "user-me", name: ""))
        let foreign = try XCTUnwrap(stored.first { $0.id == "posting-4" })
        XCTAssertNil(foreign.author, "the server's placeholder is nobody")
        let export = try String(decoding: JSONEncoder().encode(stored), as: UTF8.self)
        XCTAssertFalse(export.contains("Eigener Name"))
    }

    func test_anonymouslyOpenedDiscussion_namesNobody() async throws {
        let discussions = InMemoryForumDiscussionRepository([
            F.discussion("discussion-1", author: ForumAuthor(id: "user-other", name: "Maxi Muster"))
        ])
        let body = try self.fixture("forum-postings", replacing: ["\"anonymous\": false": "\"anonymous\": true"])
        MockURLProtocol.handler = { (MockURLProtocol.jsonApiResponse(url: $0.url!), body) }
        try await self.service(discussions: discussions).syncPostings(discussionId: "discussion-1", orgId: F.orgId)
        let discussion = try await discussions.find(id: "discussion-1", orgId: F.orgId)
        XCTAssertNil(discussion?.author)
    }

    // MARK: - Writing

    func test_reply_postsOnce_andReturnsTheUserAsAuthor() async throws {
        let postings = InMemoryForumPostingRepository([F.posting("mine", author: "user-me", offset: -60)])
        try self.serveReply()

        let posting = try await self.service(postings: postings).reply(
            discussionId: "discussion-1", content: "<p>Danke dir</p>", parentId: "posting-1", orgId: F.orgId
        )

        XCTAssertEqual(posting.id, "posting-new")
        XCTAssertEqual(posting.bodyPlain, "Danke dir")
        XCTAssertEqual(posting.author, ForumAuthor(id: "user-me", name: "Name user-me"))
        let stored = try await postings.forDiscussion("discussion-1", orgId: F.orgId)
        XCTAssertTrue(stored.contains { $0.id == "posting-new" })
        XCTAssertEqual(MockURLProtocol.recordedRequests.filter { $0.httpMethod == "POST" }.count, 1)
    }

    func test_reply_thatCannotBeStored_isStillSent() async throws {
        try self.serveReply()
        let postings = InMemoryForumPostingRepository(failsUpsert: true)
        let posting = try await self.service(postings: postings).reply(
            discussionId: "discussion-1", content: "<p>Danke dir</p>", orgId: F.orgId
        )
        XCTAssertEqual(posting.id, "posting-new")
    }

    // MARK: - Sign-out

    func test_reset_stopsARunningSync_andNothingIsWritten() async throws {
        let postings = InMemoryForumPostingRepository()
        let started = self.expectation(description: "request started")
        let body = try self.fixture("forum-postings")
        MockURLProtocol.handler = { request in
            started.fulfill()
            Thread.sleep(forTimeInterval: 0.3)
            return (MockURLProtocol.jsonApiResponse(url: request.url!), body)
        }
        let service = self.service(postings: postings)
        let sync = Task { try await service.syncPostings(discussionId: "discussion-1", orgId: F.orgId) }
        await self.fulfillment(of: [started], timeout: 10)

        await service.reset()

        let result = await sync.result
        XCTAssertThrowsError(try result.get())
        let stored = try await postings.all(forOrgId: F.orgId)
        XCTAssertTrue(stored.isEmpty)
    }

    func test_syncOfAnEndedSession_writesNothing() async throws {
        let postings = InMemoryForumPostingRepository()
        let epoch = SessionEpoch()
        let body = try self.fixture("forum-postings")
        MockURLProtocol.handler = { request in
            epoch.advance()
            return (MockURLProtocol.jsonApiResponse(url: request.url!), body)
        }
        do {
            try await self.service(postings: postings, epoch: epoch)
                .syncPostings(discussionId: "discussion-1", orgId: F.orgId)
            XCTFail("the ended session must stop the sync")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        let stored = try await postings.all(forOrgId: F.orgId)
        XCTAssertTrue(stored.isEmpty)
    }

    // MARK: - Helpers

    private func service(
        discussions: InMemoryForumDiscussionRepository = InMemoryForumDiscussionRepository(),
        postings: InMemoryForumPostingRepository = InMemoryForumPostingRepository(),
        epoch: SessionEpoch = SessionEpoch()
    ) -> ForumSyncService {
        let base = self.baseURL
        return ForumSyncService(
            clientProvider: { _ in
                JsonApiClient(
                    baseURL: base, tokenProvider: { "tok" }, session: MockURLProtocol.makeSession()
                )
            },
            discussionRepository: discussions,
            postingRepository: postings,
            sessionEpoch: epoch
        )
    }

    private func serve(_ name: String) throws {
        let body = try self.fixture(name)
        MockURLProtocol.handler = { (MockURLProtocol.jsonApiResponse(url: $0.url!), body) }
    }

    /// Answers the reply and the lookup of the signed-in person.
    private func serveReply() throws {
        let created = try self.fixture("forum-posting-created")
        let me = Data(#"{"data":{"type":"users","id":"user-me","attributes":{"username":"eigenes"}}}"#.utf8)
        MockURLProtocol.handler = { request in
            let isPost = request.httpMethod == "POST"
            return (
                MockURLProtocol.jsonApiResponse(url: request.url!, status: isPost ? 201 : 200),
                isPost ? created : me
            )
        }
    }

    private func answer(status: Int) {
        MockURLProtocol.handler = { request in
            (
                MockURLProtocol.jsonApiResponse(url: request.url!, status: status),
                Data(#"{"errors":[{"status":"\#(status)","title":"x"}]}"#.utf8)
            )
        }
    }

    private func assertThrows(status: Int, _ work: () async throws -> Void) async {
        do {
            try await work()
            XCTFail("expected HTTP \(status)")
        } catch {
            XCTAssertEqual((error as? JsonApiError)?.status, status)
        }
    }

    private func fixture(_ name: String, replacing: [String: String] = [:]) throws -> Data {
        guard let url = Bundle.module.url(forResource: name, withExtension: "json") else {
            throw MissingFixture(name: name)
        }
        var text = try String(contentsOf: url, encoding: .utf8)
        for (old, new) in replacing {
            text = text.replacingOccurrences(of: old, with: new)
        }
        return Data(text.utf8)
    }
}
