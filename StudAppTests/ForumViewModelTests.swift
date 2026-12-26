//
//  ForumViewModelTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The forum pages against a canned server: replies are never lost, never
//  reported as failed once the server took them and never posted twice;
//  anonymous authors stay anonymous; hidden people stay out.
//

@testable import StudApp
import StudIpCore
import XCTest

@MainActor
final class ForumViewModelTests: XCTestCase {
    private let orgId = "forum-vm-tests"

    override func setUp() async throws {
        ForumServer.reset()
    }

    override func tearDown() async throws {
        ForumServer.reset()
        for author in HiddenAuthorsStore.all(forOrgId: self.orgId) {
            HiddenAuthorsStore.unhide(id: author.id, orgId: self.orgId)
        }
    }

    // MARK: - Replies

    func test_sentReply_isShownAndClearsTheComposer_evenIfTheReloadFails() async {
        ForumServer.postings = [.init(id: "p1", author: "other", text: "Frage")]
        let viewModel = self.discussionViewModel()
        await viewModel.load()
        viewModel.draft = "Antwort"
        ForumServer.failsReads = true

        await viewModel.send()

        XCTAssertNil(viewModel.notice)
        XCTAssertEqual(viewModel.draft, "")
        XCTAssertEqual(self.texts(viewModel), ["Frage", "Antwort"])
        XCTAssertEqual(ForumServer.replyCount, 1)
    }

    func test_sentReply_thatCannotBeStored_isNotReportedAsFailed() async {
        let viewModel = self.discussionViewModel(postings: ForumPostingStore(failsWrites: true))
        await viewModel.load()
        viewModel.draft = "Antwort"

        await viewModel.send()

        XCTAssertNil(viewModel.notice)
        XCTAssertEqual(viewModel.draft, "")
        XCTAssertEqual(self.texts(viewModel), ["Antwort"])
    }

    func test_rejectedReply_keepsTextAndQuote() async throws {
        ForumServer.postings = [.init(id: "p1", author: "other", text: "Frage")]
        ForumServer.replyMode = .reject
        let viewModel = self.discussionViewModel()
        await viewModel.load()
        try viewModel.startQuote(XCTUnwrap(self.postings(viewModel).first))
        viewModel.draft = "Antwort"

        await viewModel.send()

        XCTAssertEqual(viewModel.notice, .replyFailed)
        XCTAssertEqual(viewModel.draft, "Antwort")
        XCTAssertNotNil(viewModel.quoteTarget)
    }

    func test_lostAnswer_ofAStoredReply_countsAsSent() async {
        ForumServer.replyMode = .storeWithoutAnswer
        let viewModel = self.discussionViewModel()
        await viewModel.load()
        viewModel.draft = "Antwort"

        await viewModel.send()

        XCTAssertNil(viewModel.notice)
        XCTAssertEqual(viewModel.draft, "")
        XCTAssertEqual(self.texts(viewModel), ["Antwort"])
        XCTAssertEqual(ForumServer.replyCount, 1)
    }

    func test_lostAnswer_withoutReload_isCheckedBeforeTheRetry() async {
        ForumServer.replyMode = .storeWithoutAnswer
        let viewModel = self.discussionViewModel()
        await viewModel.load()
        viewModel.draft = "Antwort"
        ForumServer.failsReads = true
        await viewModel.send()
        XCTAssertEqual(viewModel.notice, .replyUnconfirmed)
        XCTAssertEqual(viewModel.draft, "Antwort")

        // Still offline: the retry must not post blindly.
        await viewModel.send()
        XCTAssertEqual(ForumServer.replyCount, 1)

        viewModel.notice = nil
        ForumServer.failsReads = false
        ForumServer.replyMode = .accept
        await viewModel.send()

        XCTAssertNil(viewModel.notice)
        XCTAssertEqual(viewModel.draft, "")
        XCTAssertEqual(ForumServer.replyCount, 1, "the reply was there already")
    }

    func test_lostAnswer_ofAReplyThatNeverArrived_isSentAgainOnRetry() async {
        ForumServer.replyMode = .drop
        let viewModel = self.discussionViewModel()
        await viewModel.load()
        viewModel.draft = "Antwort"
        await viewModel.send()
        XCTAssertEqual(viewModel.notice, .replyFailed)
        XCTAssertEqual(viewModel.draft, "Antwort")

        viewModel.notice = nil
        ForumServer.replyMode = .accept
        await viewModel.send()

        XCTAssertNil(viewModel.notice)
        XCTAssertEqual(self.texts(viewModel), ["Antwort"])
        XCTAssertEqual(ForumServer.replyCount, 2)
    }

    /// Leaving the discussion loses neither the text nor the knowledge that
    /// an answer is missing, so the reply is not posted twice.
    func test_leavingTheDiscussion_keepsTextQuoteAndTheMissingAnswer() async {
        let drafts = SessionDrafts<ForumReplyDraft>(sessionEpoch: SessionEpoch())
        ForumServer.postings = [.init(id: "p1", author: "u-other", text: "Frage")]
        ForumServer.replyMode = .storeWithoutAnswer
        let first = self.discussionViewModel(drafts: drafts)
        await first.load()
        if let quoted = self.postings(first).first { first.startQuote(quoted) }
        first.draft = "Bin dabei"
        ForumServer.failsReads = true
        await first.send()
        XCTAssertEqual(first.notice, .replyUnconfirmed)
        first.keepDraft()

        let second = self.discussionViewModel(drafts: drafts)
        XCTAssertEqual(second.draft, "Bin dabei")
        XCTAssertEqual(second.quoteTarget?.id, "p1")
        ForumServer.failsReads = false
        ForumServer.replyMode = .accept
        await second.load()
        await second.send()

        XCTAssertEqual(ForumServer.replyCount, 1)
        XCTAssertEqual(second.draft, "")
        XCTAssertNil(drafts["d1", orgId: self.orgId])
    }

    func test_changedTextAfterALostAnswer_isKeptAndNotSent() async {
        ForumServer.replyMode = .storeWithoutAnswer
        let viewModel = self.discussionViewModel()
        await viewModel.load()
        viewModel.draft = "Antwort"
        ForumServer.failsReads = true
        await viewModel.send()
        ForumServer.failsReads = false
        ForumServer.replyMode = .accept
        viewModel.draft = "Andere Antwort"

        await viewModel.send()

        XCTAssertEqual(viewModel.notice, .earlierReplyArrived)
        XCTAssertEqual(viewModel.draft, "Andere Antwort")
        XCTAssertEqual(self.texts(viewModel), ["Antwort"])
        XCTAssertEqual(ForumServer.replyCount, 1)
    }

    func test_textTypedWhileSending_isKept() async {
        ForumServer.delay = 0.3
        let viewModel = self.discussionViewModel()
        await viewModel.load()
        viewModel.draft = "Antwort"

        let sending = Task { await viewModel.send() }
        while viewModel.isSending == false {
            await Task.yield()
        }
        viewModel.draft = "Antwort und mehr"
        await sending.value

        XCTAssertEqual(viewModel.draft, "Antwort und mehr")
        XCTAssertNil(viewModel.notice)
    }

    // MARK: - Reactions

    func test_reaction_staysPlaced_whenOnlyTheReloadFails() async throws {
        ForumServer.postings = [.init(id: "p1", author: "other", text: "Frage")]
        let viewModel = self.discussionViewModel()
        await viewModel.load()
        ForumServer.failsReads = true

        try await viewModel.toggleReaction("👍", on: XCTUnwrap(self.postings(viewModel).first))
        XCTAssertNil(viewModel.notice)
        XCTAssertEqual(
            try viewModel.tallies(for: XCTUnwrap(self.postings(viewModel).first)),
            [ForumReactionTally(emoji: "👍", count: 1, mine: true)]
        )

        try await viewModel.toggleReaction("👍", on: XCTUnwrap(self.postings(viewModel).first))
        XCTAssertNil(viewModel.notice)
        XCTAssertEqual(try viewModel.tallies(for: XCTUnwrap(self.postings(viewModel).first)), [])
    }

    // MARK: - Anonymous

    func test_quoteOfAnAnonymousPosting_neverNamesTheAuthor() async throws {
        ForumServer.postings = [
            .init(id: "p1", author: "me", text: "Geheim", anonymous: true),
            .init(id: "p2", author: "", text: "Auch geheim", anonymous: true)
        ]
        let viewModel = self.discussionViewModel()
        await viewModel.load()
        let anonymous = String(localized: "feat.forum.anonymous")

        for posting in self.postings(viewModel) {
            XCTAssertEqual(viewModel.authorName(of: posting), anonymous)
            viewModel.startQuote(posting)
            XCTAssertEqual(viewModel.quoteTarget?.authorName, anonymous, "the banner shows this name")
            viewModel.draft = "Zitat"
            await viewModel.send()
            let sent = try XCTUnwrap(ForumServer.lastReplyContent)
            XCTAssertTrue(sent.contains("<strong>\(anonymous):</strong>"), sent)
            XCTAssertFalse(sent.contains("Name me"), sent)
        }
    }

    /// Even a posting that somehow carries a name with the anonymous flag.
    func test_quote_ignoresANameOnAnAnonymousPosting() {
        let viewModel = ForumDiscussionViewModel(discussion: self.discussion("d1"), currentUserId: "me")
        viewModel.startQuote(self.posting("p1", author: "me", anonymous: true))
        XCTAssertEqual(viewModel.quoteTarget?.authorName, String(localized: "feat.forum.anonymous"))
    }

    func test_quote_leavesNestedQuotesOut() {
        let viewModel = ForumDiscussionViewModel(discussion: self.discussion("d1"))
        viewModel.startQuote(self.posting("p1", html: "<blockquote>alt</blockquote><p>neu</p>"))
        XCTAssertEqual(viewModel.quoteTarget?.plainText, "neu")
    }

    // MARK: - Hidden people

    func test_hidingAPerson_removesPostingsReactionsAndCounts() async throws {
        ForumServer.postings = [
            .init(id: "p1", author: "me", text: "Meins", reactions: ["other", "third"]),
            .init(id: "p2", author: "other", text: "Fremd"),
            .init(id: "p3", author: "", text: "Anonym", anonymous: true)
        ]
        let postings = ForumPostingStore()
        let viewModel = self.discussionViewModel(postings: postings)
        await viewModel.load()
        let shown = self.postings(viewModel)
        XCTAssertEqual(shown.map { viewModel.canHideAuthor(of: $0) }, [false, true, false])
        XCTAssertEqual(viewModel.tallies(for: shown[0]).map(\.count), [2])

        viewModel.hideAuthor(of: shown[1])

        XCTAssertEqual(self.texts(viewModel), ["Meins", "Anonym"])
        XCTAssertEqual(viewModel.tallies(for: self.postings(viewModel)[0]).map(\.count), [1])
        XCTAssertEqual(HiddenAuthorsStore.all(forOrgId: self.orgId).first?.name, "Name other")

        ForumServer.discussions = [.init(id: "d1", title: "Thema", postings: 3, unread: 3)]
        let list = self.listViewModel(postings: postings)
        await list.load()
        let discussion = try XCTUnwrap(list.visibleDiscussions.first)
        XCTAssertEqual(list.postingsCount(of: discussion), 2)
        XCTAssertEqual(list.unreadCount(of: discussion), 2)
    }

    func test_discussionOfAHiddenPerson_leavesTheList() async {
        ForumServer.discussions = [
            .init(id: "d1", title: "Fremd", postings: 1, unread: 0), .init(
                id: "d2",
                title: "Offen",
                postings: 1,
                unread: 0
            )
        ]
        let store = ForumDiscussionStore([self.discussion("d1", author: "other")])
        HiddenAuthorsStore.hide(id: "other", name: nil, orgId: self.orgId)
        let list = self.listViewModel(discussions: store)

        await list.load()

        XCTAssertEqual(list.visibleDiscussions.map(\.id), ["d2"])
    }

    func test_onlyHiddenPostings_saySo() async {
        ForumServer.postings = [.init(id: "p1", author: "other", text: "Fremd")]
        HiddenAuthorsStore.hide(id: "other", name: nil, orgId: self.orgId)
        let viewModel = self.discussionViewModel()
        await viewModel.load()
        XCTAssertEqual(viewModel.viewState, .loaded([]))
        XCTAssertTrue(viewModel.showsOnlyHidden)
    }

    // MARK: - Access

    func test_forbiddenOrMissingForum_offersTheWeb_alsoOverACachedCopy() async {
        for status in [403, 404] {
            ForumServer.readStatus = status
            let postings = ForumPostingStore([self.posting("p1", author: "other")])
            let thread = self.discussionViewModel(postings: postings)
            await thread.load()
            XCTAssertEqual(thread.viewState, .webFallback)
            XCTAssertFalse(thread.canReply)

            let list = self.listViewModel(discussions: ForumDiscussionStore([self.discussion("d1")]))
            await list.load()
            XCTAssertEqual(list.viewState, .webFallback)
        }
    }

    func test_offline_keepsTheCachedCopy_andWithoutOneShowsTheError() async {
        ForumServer.failsReads = true
        let cached = self.listViewModel(discussions: ForumDiscussionStore([self.discussion("d1")]))
        await cached.load()
        XCTAssertEqual(cached.visibleDiscussions.map(\.id), ["d1"])
        let empty = self.listViewModel()
        await empty.load()
        XCTAssertEqual(empty.viewState, .error("feat.forum.error.network"))
    }

    // MARK: - List

    func test_search_findsTitlesAndAuthors_andNamesTheEmptyReason() {
        let discussions = [self.discussion("Übung", author: "other"), self.discussion("Klausur", author: nil)]
        let list = ForumDiscussionsViewModel(initialState: .loaded(discussions))
        list.searchText = "name oth"
        XCTAssertEqual(list.visibleDiscussions.map(\.id), ["Übung"])
        list.searchText = "ubung"
        XCTAssertEqual(list.visibleDiscussions.map(\.id), ["Übung"])
        list.searchText = "xyz"
        XCTAssertEqual(list.emptyReason, .noMatch)
        list.searchText = ""
        list.onlyUnread = true
        XCTAssertTrue(list.visibleDiscussions.isEmpty)
        XCTAssertEqual(list.emptyReason, .allRead)
        XCTAssertEqual(ForumDiscussionsViewModel(initialState: .loaded([])).emptyReason, .noDiscussions)
    }

    func test_closedDiscussion_takesNoReplies() {
        let closed = self.discussionViewModel(discussion: self.discussion("d1", closed: true))
        XCTAssertFalse(closed.canReply)
        XCTAssertTrue(self.discussionViewModel().canReply)
    }

    // MARK: - Fixtures

    private func postings(_ viewModel: ForumDiscussionViewModel) -> [ForumPosting] {
        if case let .loaded(postings) = viewModel.viewState { return postings }
        return []
    }

    private func texts(_ viewModel: ForumDiscussionViewModel) -> [String] {
        self.postings(viewModel).map(\.bodyPlain)
    }

    private func discussionViewModel(
        discussion: ForumDiscussion? = nil,
        postings: ForumPostingStore = ForumPostingStore(),
        drafts: SessionDrafts<ForumReplyDraft>? = nil
    ) -> ForumDiscussionViewModel {
        ForumDiscussionViewModel(
            discussion: discussion ?? self.discussion("d1"),
            repository: postings,
            syncService: self.syncService(discussions: ForumDiscussionStore(), postings: postings),
            sessionStateRepository: FixedSession(orgId: self.orgId),
            drafts: drafts ?? SessionDrafts()
        )
    }

    private func listViewModel(
        discussions: ForumDiscussionStore = ForumDiscussionStore(),
        postings: ForumPostingStore = ForumPostingStore()
    ) -> ForumDiscussionsViewModel {
        ForumDiscussionsViewModel(
            courseId: "c1",
            repository: discussions,
            postingRepository: postings,
            syncService: self.syncService(discussions: discussions, postings: postings),
            sessionStateRepository: FixedSession(orgId: self.orgId)
        )
    }

    private func syncService(discussions: ForumDiscussionStore, postings: ForumPostingStore) -> ForumSyncService {
        ForumSyncService(
            clientProvider: { _ in ForumServer.client() },
            discussionRepository: discussions,
            postingRepository: postings,
            sessionEpoch: SessionEpoch()
        )
    }

    private func discussion(_ id: String, author: String? = nil, closed: Bool = false) -> ForumDiscussion {
        ForumDiscussion(
            id: id, orgId: self.orgId, courseId: "c1", topicId: nil, title: id, isSticky: false, isClosed: closed,
            author: author.map { ForumAuthor(id: $0, name: "Name \($0)") }, postingsCount: 1,
            unreadPostingsCount: 0, mkdate: ForumServer.start, chdate: ForumServer.start
        )
    }

    private func posting(
        _ id: String,
        author: String? = nil,
        html: String = "<p>Text</p>",
        anonymous: Bool = false
    ) -> ForumPosting {
        ForumPosting(
            id: id, orgId: self.orgId, discussionId: "d1", bodyHtml: html, bodyPlain: "Text", isAnonymous: anonymous,
            author: author.map { ForumAuthor(id: $0, name: "Name \($0)") }, mkdate: ForumServer.start,
            chdate: ForumServer.start
        )
    }
}

// MARK: - Canned server

/// Answers the forum routes from memory. `nonisolated(unsafe)` state behind
/// a lock: requests arrive on URL-loading threads.
private final class ForumServer: URLProtocol, @unchecked Sendable {
    struct Posting {
        var id: String
        var author: String
        var text: String
        var anonymous = false
        /// Users who placed a 👍.
        var reactions: [String] = []
    }

    struct Discussion {
        var id: String
        var title: String
        var postings: Int
        var unread: Int
    }

    enum ReplyMode {
        case accept, reject, storeWithoutAnswer, drop
    }

    static let start = Date(timeIntervalSince1970: 1_790_000_000)

    private struct State {
        var postings: [Posting] = []
        var discussions: [Discussion] = []
        var replyMode: ReplyMode = .accept
        var failsReads = false
        var readStatus = 200
        var delay: TimeInterval = 0
        var replyCount = 0
        var lastReplyContent: String?
    }

    private static let lock = NSLock()
    private nonisolated(unsafe) static var state = State()

    private static func with<T>(_ body: (inout State) -> T) -> T {
        self.lock.lock()
        defer { self.lock.unlock() }
        return body(&self.state)
    }

    static func reset() {
        self.with { $0 = State() }
    }

    static var postings: [Posting] {
        get { self.with(\.postings) }
        set { self.with { $0.postings = newValue } }
    }

    static var discussions: [Discussion] {
        get { self.with(\.discussions) }
        set { self.with { $0.discussions = newValue } }
    }

    static var replyMode: ReplyMode {
        get { self.with(\.replyMode) }
        set { self.with { $0.replyMode = newValue } }
    }

    static var failsReads: Bool {
        get { self.with(\.failsReads) }
        set { self.with { $0.failsReads = newValue } }
    }

    static var readStatus: Int {
        get { self.with(\.readStatus) }
        set { self.with { $0.readStatus = newValue } }
    }

    static var delay: TimeInterval {
        get { self.with(\.delay) }
        set { self.with { $0.delay = newValue } }
    }

    static var replyCount: Int {
        self.with(\.replyCount)
    }

    static var lastReplyContent: String? {
        self.with(\.lastReplyContent)
    }

    static func client() -> JsonApiClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ForumServer.self]
        return JsonApiClient(
            baseURL: URL(string: "https://hs.example/jsonapi.php/v1/") ?? URL(fileURLWithPath: "/"),
            tokenProvider: { "tok" },
            session: URLSession(configuration: configuration)
        )
    }

    // MARK: URLProtocol

    override class func canInit(with _: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func stopLoading() {}

    override func startLoading() {
        guard let url = self.request.url else { return }
        let path = url.path
        switch self.request.httpMethod {
        case "POST" where path.hasSuffix("forum-postings"):
            self.answerReply(url)
        case "POST":
            self.finish(url, 201, [
                "data": [
                    "type": "forum-posting-reactions", "id": "new-reaction", "attributes": ["emoji": "👍"]
                ]
            ])
        case "DELETE":
            self.finish(url, 204, nil)
        default:
            self.answerRead(url, path: path)
        }
    }

    private func answerRead(_ url: URL, path: String) {
        if path.hasSuffix("users/me") {
            return self.finish(url, 200, ["data": ["type": "users", "id": "me", "attributes": ["username": "me"]]])
        }
        let state = Self.with { $0 }
        if state.failsReads { return self.drop() }
        guard state.readStatus == 200 else {
            return self.finish(url, state.readStatus, ["errors": [["status": "\(state.readStatus)", "title": "x"]]])
        }
        if path.hasSuffix("forum-discussions") {
            self.finish(url, 200, ["data": state.discussions.map(Self.json(discussion:))])
        } else {
            self.finish(url, 200, Self.document(postings: state.postings))
        }
    }

    private func answerReply(_ url: URL) {
        let content = self.replyContent()
        let (mode, delay, posting) = Self.with { state -> (ReplyMode, TimeInterval, Posting) in
            state.replyCount += 1
            state.lastReplyContent = content
            let posting = Posting(
                id: "sent-\(state.replyCount)", author: "me", text: HtmlBodySanitizer.plainText(content)
            )
            if state.replyMode == .accept || state.replyMode == .storeWithoutAnswer { state.postings.append(posting) }
            return (state.replyMode, state.delay, posting)
        }
        if delay > 0 { Thread.sleep(forTimeInterval: delay) }
        switch mode {
        case .accept: self.finish(url, 201, ["data": Self.json(posting: posting, at: 99, withAuthor: false)])
        case .reject: self.finish(url, 403, ["errors": [["status": "403", "title": "x"]]])
        case .storeWithoutAnswer, .drop: self.drop()
        }
    }

    /// The body arrives as a stream inside a `URLProtocol`.
    private func replyContent() -> String {
        var data = self.request.httpBody ?? Data()
        if let stream = self.request.httpBodyStream {
            stream.open()
            defer { stream.close() }
            var buffer = [UInt8](repeating: 0, count: 4_096)
            while true {
                let count = stream.read(&buffer, maxLength: buffer.count)
                guard count > 0 else { break }
                data.append(buffer, count: count)
            }
        }
        let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        let attributes = (json?["data"] as? [String: Any])?["attributes"] as? [String: Any]
        return attributes?["content"] as? String ?? ""
    }

    private func drop() {
        self.client?.urlProtocol(self, didFailWithError: URLError(.networkConnectionLost))
    }

    private func finish(_ url: URL, _ status: Int, _ json: [String: Any]?) {
        guard let response = HTTPURLResponse(
            url: url, statusCode: status, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/vnd.api+json"]
        ) else { return }
        self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        if let json, let body = try? JSONSerialization.data(withJSONObject: json) {
            self.client?.urlProtocol(self, didLoad: body)
        }
        self.client?.urlProtocolDidFinishLoading(self)
    }

    // MARK: JSON

    private static func stamp(_ offset: Int) -> String {
        ISO8601DateFormatter().string(from: self.start.addingTimeInterval(Double(offset)))
    }

    private static func json(discussion: Discussion) -> [String: Any] {
        [
            "type": "forum-discussions", "id": discussion.id,
            "attributes": [
                "title": discussion.title, "sticky": false, "mkdate": self.stamp(0), "chdate": self.stamp(0)
            ],
            "meta": ["postings-count": discussion.postings, "unread-postings-count": discussion.unread]
        ]
    }

    private static func json(posting: Posting, at offset: Int, withAuthor: Bool = true) -> [String: Any] {
        var relationships: [String: Any] = [:]
        if withAuthor { relationships["author"] = ["data": ["type": "forum-members", "id": posting.author]] }
        return [
            "type": "forum-postings", "id": posting.id,
            "attributes": [
                "content-html": "<p>\(posting.text)</p>", "anonymous": posting.anonymous,
                "mkdate": self.stamp(offset), "chdate": self.stamp(offset)
            ],
            "relationships": relationships
        ]
    }

    private static func document(postings: [Posting]) -> [String: Any] {
        let authors = Set(postings.map(\.author)).map { id -> [String: Any] in
            ["type": "forum-members", "id": id, "attributes": ["name": id.isEmpty ? "" : "Name \(id)"]]
        }
        let reactions = postings.flatMap { posting in
            posting.reactions.map { user -> [String: Any] in
                [
                    "type": "forum-posting-reactions", "id": "\(posting.id)-\(user)", "attributes": ["emoji": "👍"],
                    "relationships": [
                        "posting": ["data": ["type": "forum-postings", "id": posting.id]],
                        "user": ["data": ["type": "users", "id": user]]
                    ]
                ]
            }
        }
        return [
            "data": postings.enumerated().map { self.json(posting: $1, at: $0) },
            "included": authors + reactions
        ]
    }
}

// MARK: - In-memory repositories

actor ForumDiscussionStore: ForumDiscussionRepository {
    private var rows: [ForumDiscussion]

    init(_ rows: [ForumDiscussion] = []) {
        self.rows = rows
    }

    func upsertAll(_ discussions: [ForumDiscussion]) async throws {
        let ids = Set(discussions.map(\.id))
        self.rows = self.rows.filter { ids.contains($0.id) == false } + discussions
    }

    func reconcile(_ discussions: [ForumDiscussion], courseId _: String, orgId _: String) async throws {
        self.rows = discussions
    }

    func find(id: String, orgId _: String) async throws -> ForumDiscussion? {
        self.rows.first { $0.id == id }
    }

    func all(forCourseId _: String, orgId _: String) async throws -> [ForumDiscussion] {
        self.rows
    }

    func all(forOrgId _: String) async throws -> [ForumDiscussion] {
        self.rows
    }

    func deleteAll(forOrgId _: String) async throws {
        self.rows = []
    }
}

actor ForumPostingStore: ForumPostingRepository {
    struct WriteFailed: Error {}

    private var rows: [ForumPosting]
    private let failsWrites: Bool

    init(_ rows: [ForumPosting] = [], failsWrites: Bool = false) {
        self.rows = rows
        self.failsWrites = failsWrites
    }

    func upsertAll(_ postings: [ForumPosting]) async throws {
        if self.failsWrites { throw WriteFailed() }
        let ids = Set(postings.map(\.id))
        self.rows = self.rows.filter { ids.contains($0.id) == false } + postings
    }

    func reconcile(_ postings: [ForumPosting], discussionId _: String, orgId _: String) async throws {
        if self.failsWrites { throw WriteFailed() }
        self.rows = postings
    }

    func forDiscussion(_: String, orgId _: String) async throws -> [ForumPosting] {
        self.rows.sorted { $0.mkdate < $1.mkdate }
    }

    func all(forOrgId _: String) async throws -> [ForumPosting] {
        self.rows
    }

    func deleteAll(forOrgId _: String) async throws {
        self.rows = []
    }
}

private actor FixedSession: SessionStateRepository {
    private let orgId: String

    init(orgId: String) {
        self.orgId = orgId
    }

    func loadCurrentSession() async throws -> SessionState? {
        SessionState(orgId: self.orgId, loggedInAt: Date(), lastForegroundAt: Date(), orgSnapshot: Data())
    }

    func save(_: SessionState) async throws {}
    func updateLastForegroundAt(_: Date) async throws {}
    func updateLastBackgroundedAt(_: Date) async throws {}
    func updateLastSessionDidShowHomeAt(_: Date) async throws {}
    func clearCurrentSession() async throws {}
}
