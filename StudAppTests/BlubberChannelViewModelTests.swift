//
//  BlubberChannelViewModelTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The channel keeps the user's text until it is safe, renders comments
//  outside `body`, and leaves hidden authors out.
//

import Observation
@testable import StudApp
import StudIpCore
import XCTest

@MainActor
final class BlubberChannelViewModelTests: XCTestCase {
    private let orgId = "blubber-vm-tests"

    override func tearDown() async throws {
        HiddenAuthorsStore.unhide(id: "u-other", orgId: self.orgId)
    }

    // MARK: - Draft

    func test_failedEnqueue_keepsTheDraft() async {
        let viewModel = self.makeViewModel(outbox: InMemoryOutbox(failSave: true))
        viewModel.draft = "Hallo zusammen"

        await viewModel.send()

        XCTAssertEqual(viewModel.draft, "Hallo zusammen")
        XCTAssertEqual(viewModel.failure, .send)
    }

    func test_queuedMessage_clearsTheDraft() async {
        let outbox = InMemoryOutbox()
        let viewModel = self.makeViewModel(outbox: outbox)
        viewModel.draft = "Hallo zusammen"

        await viewModel.send()

        XCTAssertEqual(viewModel.draft, "")
        let queued = await outbox.items
        XCTAssertEqual(queued.map(\.content), ["Hallo zusammen"])
    }

    func test_secondMessage_isQueuedWhileTheFirstIsOnItsWay() async {
        CannedServer.reset()
        defer { CannedServer.reset() }
        CannedServer.hold("POST")
        let client = CannedServer.client()
        let outbox = InMemoryOutbox()
        let viewModel = self.makeViewModel(outbox: outbox, clientProvider: { _ in client })
        viewModel.draft = "A"
        let first = Task { await viewModel.send() }
        await CannedServer.waitForRequest(containing: "POST")

        viewModel.draft = "B"
        await viewModel.send()

        XCTAssertEqual(viewModel.draft, "")
        let queued = await outbox.items
        XCTAssertEqual(queued.map(\.content).sorted(), ["A", "B"])
        CannedServer.release("POST")
        await first.value
    }

    func test_rejectedEdit_keepsTextAndEditMode() async throws {
        let comments = InMemoryComments()
        let own = self.comment(id: "c1", author: "me", html: "alt")
        try await comments.upsertAll([own])
        let viewModel = self.makeViewModel(comments: comments)
        viewModel.beginEdit(own)
        viewModel.draft = "neu"

        await viewModel.send()

        XCTAssertEqual(viewModel.draft, "neu")
        XCTAssertEqual(viewModel.editingComment?.id, "c1")
        XCTAssertEqual(viewModel.failure, .edit)
    }

    func test_cancelledEdit_bringsTheUnsentTextBack() {
        let viewModel = self.makeViewModel()
        viewModel.draft = "halb fertig"
        viewModel.beginEdit(self.comment(id: "c1", author: "me", html: "alt"))
        XCTAssertEqual(viewModel.draft, "alt")

        viewModel.cancelEdit()

        XCTAssertEqual(viewModel.draft, "halb fertig")
        XCTAssertNil(viewModel.editingComment)
    }

    func test_unsentText_isThereOnTheNextVisit_withoutTheTextOfAnEdit() {
        let drafts = SessionDrafts<String>(sessionEpoch: SessionEpoch())
        let viewModel = self.makeViewModel(drafts: drafts)
        viewModel.draft = "halb fertig"
        viewModel.beginEdit(self.comment(id: "c1", author: "me", html: "alt"))

        viewModel.close()

        XCTAssertEqual(self.makeViewModel(drafts: drafts).draft, "halb fertig")
    }

    func test_drafts_endWithTheSession() {
        let epoch = SessionEpoch()
        let drafts = SessionDrafts<String>(sessionEpoch: epoch)
        drafts["t1", orgId: "org"] = "privat"
        XCTAssertNil(drafts["t1", orgId: "other"])

        epoch.advance()

        XCTAssertNil(drafts["t1", orgId: "org"])
    }

    func test_failure_namesTheActionThatFailed() async {
        let viewModel = self.makeViewModel()

        await viewModel.toggleFollow()
        XCTAssertEqual(viewModel.failure, .follow)
        XCTAssertFalse(viewModel.isFollowed)

        await viewModel.delete(self.comment(id: "c1", author: "me", html: "alt"))
        XCTAssertEqual(viewModel.failure, .delete)
    }

    // MARK: - Polling

    func test_openChannel_polls_untilItIsClosed() async {
        let viewModel = self.makeViewModel()
        await viewModel.open()
        XCTAssertTrue(viewModel.isPolling)
        viewModel.close()
        XCTAssertFalse(viewModel.isPolling)
    }

    func test_leavingDuringTheFirstSync_startsNoPolling() async {
        let gate = Gate()
        let entered = Gate()
        let viewModel = self.makeViewModel(clientProvider: { _ in
            await entered.open()
            await gate.wait()
            throw URLError(.notConnectedToInternet)
        })
        let open = Task { await viewModel.open() }
        await entered.wait()

        viewModel.close()
        await gate.open()
        await open.value

        XCTAssertFalse(viewModel.isPolling)
    }

    func test_unavailableChannel_isNotPolled() async {
        CannedServer.reset()
        CannedServer.respond { _ in .init(status: 404, json: #"{"errors":[{"status":"404"}]}"#) }
        let client = CannedServer.client()
        let viewModel = self.makeViewModel(clientProvider: { _ in client })

        await viewModel.open()

        XCTAssertTrue(viewModel.isUnavailable)
        XCTAssertFalse(viewModel.isPolling)
    }

    func test_leavingTheListDuringTheFirstSync_startsNoPolling() async {
        let viewModel = BlubberListViewModel(
            orgId: self.orgId, currentUserId: "me", pollIntervals: .defaults,
            dependencies: AppDependencies.makeDefault()
        )
        var hasBegun = false
        let start = Task {
            hasBegun = true
            await viewModel.start()
        }
        while hasBegun == false {
            await Task.yield()
        }

        viewModel.stop()
        await start.value

        XCTAssertFalse(viewModel.isPolling)
    }

    // MARK: - Search

    func test_clearedSearch_dropsTheLateAnswer() async {
        CannedServer.reset()
        CannedServer.hold("search")
        let client = CannedServer.client()
        let viewModel = self.makeViewModel(clientProvider: { _ in client })
        viewModel.searchText = "Klausur"
        let search = Task { await viewModel.search() }
        await CannedServer.waitForRequest(containing: "search")

        search.cancel()
        viewModel.clearSearch()
        CannedServer.release("search")
        await search.value

        XCTAssertNil(viewModel.searchResults)
    }

    func test_searchWithoutAnAnswer_isAnError_notAnEmptyResult() async {
        let viewModel = self.makeViewModel()
        viewModel.searchText = "Klausur"

        await viewModel.search()

        XCTAssertTrue(viewModel.searchFailed)
        XCTAssertNil(viewModel.searchResults)
        viewModel.clearSearch()
        XCTAssertFalse(viewModel.searchFailed)
    }

    // MARK: - Rendering

    func test_rowsRefresh_preparesBodyAndImages() async throws {
        let comments = InMemoryComments()
        let html = "Hallo <img src=\"https://studip.example/pic.png\">"
        try await comments.upsertAll([self.comment(id: "c1", author: "u-other", html: html)])
        let viewModel = self.makeViewModel(comments: comments)

        await viewModel.open()
        viewModel.close()

        let comment = try XCTUnwrap(Self.comments(in: viewModel).first)
        let rendered = viewModel.rendered(comment)
        XCTAssertEqual(rendered.images, [URL(string: "https://studip.example/pic.png")])
        XCTAssertTrue(String(rendered.body.characters).contains("Hallo"))
    }

    /// `body` asks for a comment's display; answering must not change
    /// observed state, or every render schedules the next one.
    func test_renderingInBody_changesNoObservedState() async throws {
        let comments = InMemoryComments()
        try await comments.upsertAll([self.comment(id: "c1", author: "u-other", html: "a")])
        let viewModel = self.makeViewModel(comments: comments)
        await viewModel.open()
        viewModel.close()
        let known = try XCTUnwrap(Self.comments(in: viewModel).first)
        let unseen = self.comment(id: "c2", author: "u-other", html: "<b>neu</b>")
        let later = self.comment(id: "c3", author: "u-other", html: "<i>später</i>")

        let invalidated = Flag()
        withObservationTracking {
            _ = viewModel.rendered(known)
            _ = viewModel.rendered(unseen)
        } onChange: {
            invalidated.value = true
        }
        // Next render pass: the same comments, and one no refresh saw yet.
        _ = viewModel.rendered(unseen)
        _ = viewModel.rendered(known)
        _ = viewModel.rendered(later)

        XCTAssertFalse(invalidated.value)
    }

    // MARK: - Hide

    func test_hiddenAuthor_leavesTheTimeline_ownCommentsStay() async throws {
        let comments = InMemoryComments()
        let foreign = self.comment(id: "c1", author: "u-other", html: "x")
        try await comments.upsertAll([foreign, self.comment(id: "c2", author: "me", html: "y")])
        let viewModel = self.makeViewModel(comments: comments)
        await viewModel.open()
        viewModel.close()
        XCTAssertEqual(Self.comments(in: viewModel).map(\.id), ["c1", "c2"])
        XCTAssertTrue(viewModel.isForeign(foreign))

        await viewModel.hideAuthor(of: foreign)

        XCTAssertEqual(Self.comments(in: viewModel).map(\.id), ["c2"])
        XCTAssertEqual(HiddenAuthorsStore.all(forOrgId: self.orgId).first?.name, "Name u-other")
    }

    // MARK: - Own user

    /// Opened before the profile was stored, such as right after signing in.
    func test_unknownOwnUser_isAskedFor_beforeAnythingIsQueuedOrOffered() async {
        CannedServer.reset()
        defer { CannedServer.reset() }
        let own = self.comment(id: "c1", author: "me", html: "x")
        let outbox = InMemoryOutbox()
        let offline = self.makeViewModel(outbox: outbox, currentUserId: "")
        offline.draft = "Hallo"
        await offline.send()
        XCTAssertFalse(offline.isForeign(own))
        XCTAssertEqual(offline.failure, .send)
        XCTAssertEqual(offline.draft, "Hallo")
        let queued = await outbox.items
        XCTAssertTrue(queued.isEmpty)

        CannedServer.respond { request in
            CannedServer.text(request).hasSuffix("/users/me")
                ? .init(json: #"{"data":{"type":"users","id":"me","attributes":{"username":"me"}}}"#)
                : .offline
        }
        let client = CannedServer.client()
        let online = self.makeViewModel(outbox: outbox, currentUserId: "", clientProvider: { _ in client })
        online.draft = "Hallo"
        await online.send()

        XCTAssertFalse(online.isForeign(own))
        XCTAssertTrue(online.isForeign(self.comment(id: "c2", author: "u-other", html: "y")))
        let sent = await outbox.items
        XCTAssertEqual(sent.map(\.authorId), ["me"])
    }

    // MARK: - Fixtures

    private static func comments(in viewModel: BlubberChannelViewModel) -> [BlubberComment] {
        viewModel.rows.compactMap { row in
            if case let .comment(comment) = row { return comment }
            return nil
        }
    }

    private func makeViewModel(
        outbox: InMemoryOutbox = InMemoryOutbox(),
        comments: InMemoryComments = InMemoryComments(),
        drafts: SessionDrafts<String>? = nil,
        currentUserId: String = "me",
        clientProvider: (@Sendable (String) async throws -> JsonApiClient)? = nil
    ) -> BlubberChannelViewModel {
        let threads = EmptyThreads()
        let offline: @Sendable (String) async throws -> JsonApiClient = { _ in throw URLError(.notConnectedToInternet) }
        let services = BlubberChannelViewModel.Services(
            syncService: BlubberSyncService(
                clientProvider: clientProvider ?? offline, threadRepository: threads, commentRepository: comments
            ),
            outboxWorker: BlubberOutboxWorker(
                clientProvider: clientProvider ?? offline, outboxRepository: outbox, commentRepository: comments
            ),
            commentEditor: BlubberCommentEditor(clientProvider: offline, commentRepository: comments),
            conversationService: BlubberConversationService(
                clientProvider: offline, threadRepository: threads, commentRepository: comments,
                draftStore: StubDraftStore()
            ),
            threadRepository: threads,
            commentRepository: comments,
            outboxRepository: outbox,
            sessionRepository: NoSession(),
            drafts: drafts ?? SessionDrafts()
        )
        let thread = BlubberThread(
            id: "t1", orgId: self.orgId, contextType: .public, contextId: nil, name: "Chat", bodyHtml: nil,
            isCommentable: true, isWritable: false, isFollowed: false, latestActivity: nil,
            mkdate: Date(), chdate: Date(), serverUnseenCount: nil, localVisitedAt: nil
        )
        return BlubberChannelViewModel(
            thread: thread, orgId: self.orgId, currentUserId: currentUserId,
            pollIntervals: .defaults, services: services
        )
    }

    private func comment(id: String, author: String, html: String) -> BlubberComment {
        BlubberComment(
            id: id, orgId: self.orgId, threadId: "t1", authorId: author, authorName: "Name \(author)",
            bodyHtml: html, bodyPlain: html, contentRaw: html, isWritable: author == "me",
            mkdate: Date(timeIntervalSince1970: 1_000_000 + (Double(id.dropFirst()) ?? 0)),
            chdate: Date(timeIntervalSince1970: 1_000_000)
        )
    }
}

private final class Flag: @unchecked Sendable {
    var value = false
}

// MARK: - In-memory repositories

actor InMemoryOutbox: BlubberOutboxRepository {
    struct SaveFailed: Error {}

    private let failSave: Bool
    private(set) var items: [BlubberOutboxItem] = []

    init(failSave: Bool = false) {
        self.failSave = failSave
    }

    func save(_ item: BlubberOutboxItem) async throws {
        if self.failSave { throw SaveFailed() }
        self.items.removeAll { $0.id == item.id }
        self.items.append(item)
    }

    func all(forOrgId orgId: String) async throws -> [BlubberOutboxItem] {
        self.items.filter { $0.orgId == orgId }
    }

    func remove(id: String, orgId: String) async throws {
        self.items.removeAll { $0.id == id }
    }

    func deleteAll(forOrgId orgId: String) async throws {
        self.items.removeAll { $0.orgId == orgId }
    }
}

actor InMemoryComments: BlubberCommentRepository {
    private var comments: [String: BlubberComment] = [:]

    func upsertAll(_ comments: [BlubberComment]) async throws {
        for comment in comments {
            self.comments[comment.id] = comment
        }
    }

    func delete(ids: Set<String>, orgId: String) async throws {
        for id in ids {
            self.comments[id] = nil
        }
    }

    func window(threadId: String, orgId: String, before: Date?, limit: Int) async throws -> [BlubberComment] {
        try await Array(self.all(threadId: threadId, orgId: orgId).suffix(limit))
    }

    func all(threadId: String, orgId: String) async throws -> [BlubberComment] {
        self.comments.values.filter { $0.threadId == threadId && $0.orgId == orgId }.sortedByTimeline()
    }

    func count(threadId: String, orgId: String) async throws -> Int {
        try await self.all(threadId: threadId, orgId: orgId).count
    }

    func deleteAll(threadId: String, orgId: String) async throws {
        self.comments = self.comments.filter { $0.value.threadId != threadId }
    }

    func deleteAll(forOrgId orgId: String) async throws {
        self.comments = self.comments.filter { $0.value.orgId != orgId }
    }
}

actor EmptyThreads: BlubberThreadRepository {
    func upsertAll(_ threads: [BlubberThread]) async throws {}
    func reconcileAll(_ threads: [BlubberThread], orgId: String) async throws {}
    func find(id: String, orgId: String) async throws -> BlubberThread? {
        nil
    }

    func all(forOrgId orgId: String) async throws -> [BlubberThread] {
        []
    }

    func thread(forCourseId courseId: String, orgId: String) async throws -> BlubberThread? {
        nil
    }

    func setLocalVisitedAt(_ date: Date, forId id: String, orgId: String) async throws {}
    func syncState(forId id: String, orgId: String) async throws -> BlubberChannelSyncState? {
        nil
    }

    func setSyncState(_ state: BlubberChannelSyncState, forId id: String, orgId: String) async throws {}
    func delete(id: String, orgId: String) async throws {}
    func deleteAll(forOrgId orgId: String) async throws {}
}

private actor NoSession: SessionStateRepository {
    func loadCurrentSession() async throws -> SessionState? {
        nil
    }

    func save(_ state: SessionState) async throws {}
    func updateLastForegroundAt(_ date: Date) async throws {}
    func updateLastBackgroundedAt(_ date: Date) async throws {}
    func updateLastSessionDidShowHomeAt(_ date: Date) async throws {}
    func clearCurrentSession() async throws {}
}
