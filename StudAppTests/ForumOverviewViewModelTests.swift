//
//  ForumOverviewViewModelTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The forums of all current courses in one list: what is mixed, narrowed
//  down and counted, and what stays when a course does not answer.
//

@testable import StudApp
import StudIpCore
import XCTest

@MainActor
final class ForumOverviewViewModelTests: XCTestCase {
    private let orgId = "forum-overview-tests"

    override func tearDown() async throws {
        for author in HiddenAuthorsStore.all(forOrgId: self.orgId) {
            HiddenAuthorsStore.unhide(id: author.id, orgId: self.orgId)
        }
    }

    func test_discussionsOfAllCourses_mixByActivity_withTheirCourse() async {
        let server = Server()
        let viewModel = self.viewModel(server, [
            self.discussion("old", course: "a", activity: 1, sticky: true),
            self.discussion("new", course: "b", activity: 9),
            self.discussion("elsewhere", course: "earlier", activity: 99)
        ])

        await viewModel.appear()

        XCTAssertEqual(viewModel.visibleDiscussions.map(\.id), ["new", "old"])
        XCTAssertEqual(viewModel.visibleDiscussions.compactMap(viewModel.courseTitle(of:)), ["Kurs b", "Kurs a"])
        let asked = await server.asked
        XCTAssertEqual(asked.sorted(), ["a", "b", "c", "d", "e", "f"])
        let most = await server.mostAtOnce
        XCTAssertLessThanOrEqual(most, 4)
    }

    func test_scopeSearchAndFilter_eachNameWhyNothingIsLeft() async {
        let viewModel = self.viewModel(Server(), [
            self.discussion("mine", course: "a", mine: true),
            self.discussion("subscribed", course: "b", subscribed: true, unread: 1)
        ])
        await viewModel.appear()

        viewModel.scope = .mine
        XCTAssertEqual(viewModel.visibleDiscussions.map(\.id), ["mine"])
        viewModel.onlyUnread = true
        XCTAssertEqual(viewModel.visibleDiscussions, [])
        XCTAssertEqual(viewModel.emptyReason, .allRead)
        viewModel.scope = .subscribed
        viewModel.searchText = " kurs B "
        XCTAssertEqual(viewModel.visibleDiscussions.map(\.id), ["subscribed"])
        viewModel.searchText = "nirgends"
        XCTAssertEqual(viewModel.emptyReason, .noMatch)
    }

    func test_emptyScopes_haveTheirOwnWords() async {
        let viewModel = self.viewModel(Server(), [self.discussion("other", course: "a")])
        await viewModel.appear()
        viewModel.scope = .mine
        XCTAssertEqual(viewModel.emptyReason, .nothingMine)
        viewModel.scope = .subscribed
        XCTAssertEqual(viewModel.emptyReason, .nothingSubscribed)

        let empty = self.viewModel(Server(), [])
        await empty.appear()
        XCTAssertEqual(empty.viewState, .loaded)
        XCTAssertEqual(empty.emptyReason, .noDiscussions)
    }

    func test_webOnlyCourses_areCounted_andAllOfThemSaySo() async {
        let some = self.viewModel(Server(status: ["a": 403, "b": 404]), [self.discussion("d", course: "c")])
        await some.appear()
        XCTAssertEqual(some.webOnlyCount, 2)
        XCTAssertEqual(some.viewState, .loaded)

        let all = self.viewModel(Server(status: Dictionary(uniqueKeysWithValues: Self.courses.map { ($0, 403) })), [])
        await all.appear()
        XCTAssertEqual(all.viewState, .webOnly)
    }

    func test_withoutAnAnswer_theStoredListStaysAndSaysSo() async {
        let stored = self.viewModel(Server(status: ["a": 500]), [self.discussion("d", course: "a")])
        await stored.appear()
        XCTAssertEqual(stored.visibleDiscussions.map(\.id), ["d"])
        XCTAssertTrue(stored.isStale)

        let nothing = self.viewModel(Server(status: ["a": 500]), [])
        await nothing.appear()
        XCTAssertEqual(nothing.viewState, .error)
    }

    func test_hiddenPeople_stayOut() async {
        HiddenAuthorsStore.hide(id: "other", name: nil, orgId: self.orgId)
        let viewModel = self.viewModel(Server(), [
            self.discussion("theirs", course: "a", author: "other"), self.discussion("open", course: "a")
        ])
        await viewModel.appear()
        XCTAssertEqual(viewModel.visibleDiscussions.map(\.id), ["open"])

        let only = self.viewModel(Server(), [self.discussion("theirs", course: "a", author: "other")])
        await only.appear()
        XCTAssertEqual(only.emptyReason, .onlyHidden)
    }

    func test_comingBackFromADiscussion_asksItsCourseOnly() async {
        let server = Server()
        let discussion = self.discussion("d", course: "b")
        let viewModel = self.viewModel(server, [discussion])
        await viewModel.appear()
        await server.forget()

        viewModel.willOpen(discussion)
        await viewModel.appear()

        let asked = await server.asked
        XCTAssertEqual(asked, ["b"])
    }

    // MARK: - Home widget

    func test_widget_asksAgainOnlyAfterAWhile() async {
        let server = Server()
        let viewModel = self.viewModel(server, [self.discussion("d", course: "b")])
        await viewModel.appearAsWidget()
        XCTAssertEqual(viewModel.visibleDiscussions.map(\.id), ["d"])
        await server.forget()

        await viewModel.appearAsWidget()
        var asked = await server.asked
        XCTAssertEqual(asked, [])

        await viewModel.appearAsWidget(now: Date().addingTimeInterval(600))
        asked = await server.asked
        XCTAssertEqual(asked.sorted(), Self.courses)
    }

    func test_widget_asksTheCourseOfTheOpenedDiscussion() async {
        let server = Server()
        let discussion = self.discussion("d", course: "b")
        let viewModel = self.viewModel(server, [discussion])
        await viewModel.appearAsWidget()
        await server.forget()

        viewModel.willOpen(discussion)
        await viewModel.appearAsWidget()

        let asked = await server.asked
        XCTAssertEqual(asked, ["b"])
    }

    func test_widget_asksAgainAtOnce_whenACourseDidNotAnswer() async {
        let server = Server(status: ["a": 500])
        let viewModel = self.viewModel(server, [self.discussion("d", course: "b")])
        await viewModel.appearAsWidget()
        await server.forget()

        await viewModel.appearAsWidget()

        let asked = await server.asked
        XCTAssertEqual(asked.sorted(), Self.courses)
    }

    // MARK: - Fixtures

    private static let courses = ["a", "b", "c", "d", "e", "f"]

    private func viewModel(_ server: Server, _ stored: [ForumDiscussion]) -> ForumOverviewViewModel {
        let orgId = self.orgId
        return ForumOverviewViewModel(source: ForumOverviewSource(
            orgId: { orgId },
            courses: { _ in Self.courses.map { ForumOverviewCourse(id: $0, title: "Kurs \($0)") } },
            ownUserId: { _ in "me" },
            sync: { courseId, _ in try await server.answer(courseId) },
            discussions: ForumDiscussionStore(stored),
            postings: ForumPostingStore()
        ))
    }

    private func discussion(
        _ id: String,
        course: String,
        activity: TimeInterval = 0,
        sticky: Bool = false,
        author: String? = nil,
        mine: Bool = false,
        subscribed: Bool = false,
        unread: Int = 0
    ) -> ForumDiscussion {
        let date = Date(timeIntervalSince1970: 1_790_000_000 + activity)
        return ForumDiscussion(
            id: id, orgId: self.orgId, courseId: course, topicId: nil, title: id, isSticky: sticky, isClosed: false,
            author: author.map { ForumAuthor(id: $0, name: $0) }, postingsCount: 1, unreadPostingsCount: unread,
            recentActivity: date, mkdate: date, chdate: date, isMine: mine, isSubscribed: subscribed
        )
    }
}

/// Answers each course with a status and notes who asked.
private actor Server {
    private let status: [String: Int]
    private(set) var asked: [String] = []
    private(set) var mostAtOnce = 0
    private var running = 0

    init(status: [String: Int] = [:]) {
        self.status = status
    }

    func answer(_ courseId: String) async throws {
        self.asked.append(courseId)
        self.running += 1
        self.mostAtOnce = max(self.mostAtOnce, self.running)
        defer { self.running -= 1 }
        try await Task.sleep(for: .milliseconds(5))
        if let status = self.status[courseId] { throw JsonApiError(status: status, title: "x") }
    }

    func forget() {
        self.asked = []
    }
}
