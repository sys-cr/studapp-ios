//
// BlubberChannelViewModel.swift
// App / Features / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// One open channel: renders the local window immediately, syncs the tail
// on open, polls while visible, backfills on demand and sends through the
// outbox. The unread divider is frozen at the read marker seen on open.
//

import Foundation
import Observation
import StudIpCore
import StudIpUI

/// A comment's display, parsed once per version when the rows are
/// refreshed – never while `body` runs.
struct BlubberRenderedComment {
    let body: AttributedString
    let images: [URL]
}

/// An action in a channel that did not work.
enum BlubberChannelFailure {
    /// A new message could not be queued; the text stays in the composer.
    case send
    case edit
    case delete
    case follow

    var titleKey: String {
        switch self {
        case .send: "feat.blubber.channel.send_failed.title"
        case .edit: "feat.blubber.channel.edit_failed.title"
        case .delete: "feat.blubber.channel.delete_failed.title"
        case .follow: "feat.blubber.channel.follow_failed.title"
        }
    }

    var messageKey: String {
        switch self {
        case .send: "feat.blubber.channel.send_failed.message"
        case .edit: "feat.blubber.channel.edit_failed.message"
        case .delete: "feat.blubber.channel.delete_failed.message"
        case .follow: "feat.blubber.channel.follow_failed.message"
        }
    }
}

@Observable
@MainActor
final class BlubberChannelViewModel {
    let thread: BlubberThread
    private(set) var rows: [BlubberTimelineRow] = []
    private(set) var isLoadingOlder = false
    private(set) var historyExhausted = false
    private(set) var isUnavailable = false
    private(set) var hasLoadedOnce = false
    /// Notifications for this channel.
    private(set) var isFollowed: Bool
    /// Result of the in-channel search; `nil` while not searching.
    private(set) var searchResults: [BlubberComment]?
    /// The last search got no answer.
    private(set) var searchFailed = false
    /// Row the view should scroll to after a search hit was chosen.
    private(set) var scrollTarget: String?
    var searchText = ""
    var draft = ""
    /// The own comment currently being edited; the composer shows its text.
    private(set) var editingComment: BlubberComment?
    /// The draft that was in the composer before the edit began.
    private var draftBeforeEdit = ""
    /// What did not work last; the timeline shows the state on the server.
    var failure: BlubberChannelFailure?
    /// Recipient of reports (institution, else app support); `nil` until loaded.
    private(set) var reportRecipient: ContentReport.Recipient?

    private let orgId: String
    /// Empty while the profile has not been stored; see ``resolveCurrentUser()``.
    private var currentUserId: String
    private let intervals: BlubberPollIntervals
    private let syncService: BlubberSyncService
    private let outboxWorker: BlubberOutboxWorker
    private let commentEditor: BlubberCommentEditor
    private let conversationService: BlubberConversationService
    private let threadRepository: any BlubberThreadRepository
    private let commentRepository: any BlubberCommentRepository
    private let outboxRepository: any BlubberOutboxRepository
    private let sessionRepository: any SessionStateRepository
    private let drafts: SessionDrafts<String>
    private var dividerMarker: Date?
    /// Rendered comments keyed by id and edit time. Filled in
    /// `refreshRows()` right before `rows` changes, so observing `rows`
    /// covers it.
    @ObservationIgnored private var renderedComments: [String: BlubberRenderedComment] = [:]
    /// Authors the user hid in this org; their comments are left out.
    private var hiddenAuthorIds: Set<String> = []
    private var isQueueing = false
    /// Whether the channel is on screen; polling only runs while it is.
    private var isOpen = false
    private var pollTask: Task<Void, Never>?
    private var consecutiveFailures = 0

    /// The services a channel talks to.
    struct Services {
        let syncService: BlubberSyncService
        let outboxWorker: BlubberOutboxWorker
        let commentEditor: BlubberCommentEditor
        let conversationService: BlubberConversationService
        let threadRepository: any BlubberThreadRepository
        let commentRepository: any BlubberCommentRepository
        let outboxRepository: any BlubberOutboxRepository
        let sessionRepository: any SessionStateRepository
        let drafts: SessionDrafts<String>

        init(dependencies: AppDependencies) {
            self.init(
                syncService: dependencies.blubberSyncService,
                outboxWorker: dependencies.blubberOutboxWorker,
                commentEditor: dependencies.blubberCommentEditor,
                conversationService: dependencies.blubberConversationService,
                threadRepository: dependencies.blubberThreadRepository,
                commentRepository: dependencies.blubberCommentRepository,
                outboxRepository: dependencies.blubberOutboxRepository,
                sessionRepository: dependencies.sessionStateRepository,
                drafts: UnsentDrafts.blubber
            )
        }

        init(
            syncService: BlubberSyncService,
            outboxWorker: BlubberOutboxWorker,
            commentEditor: BlubberCommentEditor,
            conversationService: BlubberConversationService,
            threadRepository: any BlubberThreadRepository,
            commentRepository: any BlubberCommentRepository,
            outboxRepository: any BlubberOutboxRepository,
            sessionRepository: any SessionStateRepository,
            drafts: SessionDrafts<String>
        ) {
            self.syncService = syncService
            self.outboxWorker = outboxWorker
            self.commentEditor = commentEditor
            self.conversationService = conversationService
            self.threadRepository = threadRepository
            self.commentRepository = commentRepository
            self.outboxRepository = outboxRepository
            self.sessionRepository = sessionRepository
            self.drafts = drafts
        }
    }

    convenience init(
        thread: BlubberThread,
        orgId: String,
        currentUserId: String,
        pollIntervals: BlubberPollIntervals,
        dependencies: AppDependencies
    ) {
        self.init(
            thread: thread,
            orgId: orgId,
            currentUserId: currentUserId,
            pollIntervals: pollIntervals,
            services: Services(dependencies: dependencies)
        )
    }

    init(
        thread: BlubberThread,
        orgId: String,
        currentUserId: String,
        pollIntervals: BlubberPollIntervals,
        services: Services
    ) {
        self.thread = thread
        self.isFollowed = thread.isFollowed
        self.orgId = orgId
        self.currentUserId = currentUserId
        self.intervals = pollIntervals
        self.syncService = services.syncService
        self.outboxWorker = services.outboxWorker
        self.commentEditor = services.commentEditor
        self.conversationService = services.conversationService
        self.threadRepository = services.threadRepository
        self.commentRepository = services.commentRepository
        self.outboxRepository = services.outboxRepository
        self.sessionRepository = services.sessionRepository
        self.drafts = services.drafts
        self.draft = services.drafts[thread.id, orgId: orgId] ?? ""
    }

    /// Whether the user may write into this channel.
    var canSend: Bool {
        self.thread.isCommentable
    }

    /// Marks own messages in the timeline.
    var currentUserIdForDisplay: String {
        self.currentUserId
    }

    /// Institution the channel belongs to.
    var orgIdForDisplay: String {
        self.orgId
    }

    // MARK: - Lifecycle

    var isPolling: Bool {
        self.pollTask != nil
    }

    func open() async {
        self.isOpen = true
        let stored = try? await self.threadRepository.find(id: self.thread.id, orgId: self.orgId)
        self.dividerMarker = stored?.localVisitedAt
        self.reportRecipient = await ContentReport.recipient(from: self.sessionRepository)
        await self.refreshRows()
        _ = await self.resolveCurrentUser()
        await self.sync(.open)
        self.hasLoadedOnce = true
        guard self.isOpen, self.isUnavailable == false else { return }
        self.startPolling()
    }

    /// Keeps the unsent text for the next visit; the text of an edit is not
    /// part of it.
    private func keepDraft() {
        let unsent = self.editingComment == nil ? self.draft : self.draftBeforeEdit
        self.drafts[self.thread.id, orgId: self.orgId] = unsent.isEmpty ? nil : unsent
    }

    /// Asks the server who is signed in when the stored profile did not say.
    /// Returns whether it is known now.
    private func resolveCurrentUser() async -> Bool {
        if self.currentUserId.isEmpty {
            self.currentUserId = await (try? self.syncService.currentUserId(orgId: self.orgId)) ?? ""
        }
        return self.currentUserId.isEmpty == false
    }

    func close() {
        self.isOpen = false
        self.keepDraft()
        self.pollTask?.cancel()
        self.pollTask = nil
        let service = self.syncService
        let threadId = self.thread.id
        let orgId = self.orgId
        Task {
            // Reading the channel marks it read even when the last bubble
            // never became visible, then retention trims the window.
            await service.markVisited(threadId: threadId, orgId: orgId)
            await service.closeChannel(threadId: threadId, orgId: orgId)
        }
    }

    /// The newest message is on screen: move the read marker.
    func reachedEnd() async {
        await self.syncService.markVisited(threadId: self.thread.id, orgId: self.orgId)
    }

    // MARK: - History

    func loadOlder() async {
        guard self.isLoadingOlder == false, self.historyExhausted == false else { return }
        await self.backfill(.loadOlder)
    }

    func fillGap(_ range: BlubberRange) async {
        guard self.isLoadingOlder == false else { return }
        await self.backfill(.fillGap(before: range.to))
    }

    private func backfill(_ trigger: BlubberSyncTrigger) async {
        self.isLoadingOlder = true
        await self.sync(trigger)
        self.isLoadingOlder = false
    }

    // MARK: - Sending

    /// The draft is cleared only once the text is safe – queued in the
    /// outbox or accepted as an edit – so a failure leaves it in the
    /// composer for another try.
    func send() async {
        let text = self.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        // The draft stays in place while queueing, so a second tap must
        // not queue it twice.
        guard text.isEmpty == false, self.canSend, self.isQueueing == false else { return }
        // Only until the text is safe: the delivery can take as long as the
        // connection does, and the next message must not wait for it.
        guard await self.queue(text) else { return }
        await self.outboxWorker.drain(orgId: self.orgId)
        await self.refreshRows()
    }

    /// Returns whether a new message is waiting for its delivery.
    private func queue(_ text: String) async -> Bool {
        self.isQueueing = true
        defer { self.isQueueing = false }
        if let editingComment {
            guard await self.commit(edit: editingComment, content: text) else { return false }
            self.clearDraft(ifStill: text)
            self.endEdit()
            return false
        }
        // Without its author the message could not be recognised on the server.
        guard await self.resolveCurrentUser() else {
            self.failure = .send
            return false
        }
        do {
            _ = try await self.outboxWorker.enqueue(
                threadId: self.thread.id, orgId: self.orgId, authorId: self.currentUserId, content: text
            )
        } catch {
            self.failure = .send
            return false
        }
        self.clearDraft(ifStill: text)
        if self.isOpen == false { self.keepDraft() }
        await self.refreshRows()
        return true
    }

    /// Keeps whatever the user typed while the send was in flight.
    private func clearDraft(ifStill text: String) {
        if self.draft.trimmingCharacters(in: .whitespacesAndNewlines) == text {
            self.draft = ""
        }
    }

    /// Display of `comment`, prepared by the last refresh. A comment the
    /// refresh has not seen yet is rendered on the spot, without caching.
    func rendered(_ comment: BlubberComment) -> BlubberRenderedComment {
        self.renderedComments[Self.renderKey(comment)] ?? Self.render(comment)
    }

    private static func renderKey(_ comment: BlubberComment) -> String {
        "\(comment.id)|\(comment.chdate.timeIntervalSince1970)"
    }

    private static func render(_ comment: BlubberComment) -> BlubberRenderedComment {
        BlubberRenderedComment(
            body: BlubberBodyRenderer.render(comment.bodyHtml, imagePlaceholders: false),
            images: BlubberMediaPolicy.imageSources(inHtml: comment.bodyHtml)
        )
    }

    // MARK: - Report, hide

    /// The report draft for `comment`; `nil` until the recipient is loaded.
    func reportRequest(for comment: BlubberComment) -> ContentReportRequest? {
        guard let reportRecipient else { return nil }
        return ContentReportRequest(
            recipient: reportRecipient,
            subject: .blubberComment(threadId: self.thread.id, commentId: comment.id)
        )
    }

    /// The report draft for the whole chat; `nil` until the recipient is loaded.
    var threadReportRequest: ContentReportRequest? {
        guard let reportRecipient else { return nil }
        return ContentReportRequest(recipient: reportRecipient, subject: .blubberThread(threadId: self.thread.id))
    }

    /// Whether `comment` offers report and hide: someone else wrote it. Not
    /// while the own user is unknown.
    func isForeign(_ comment: BlubberComment) -> Bool {
        guard let authorId = comment.authorId, self.currentUserId.isEmpty == false else { return false }
        return authorId != self.currentUserId
    }

    /// Stops showing the author's comments on this device.
    func hideAuthor(of comment: BlubberComment) async {
        guard let authorId = comment.authorId, self.isForeign(comment) else { return }
        HiddenAuthorsStore.hide(id: authorId, name: comment.authorName, orgId: self.orgId)
        await self.refreshRows()
    }

    // MARK: - Follow, search, jump

    /// Turns notifications for this channel on or off.
    func toggleFollow() async {
        let wanted = self.isFollowed == false
        self.isFollowed = wanted
        do {
            let thread = try await self.conversationService.setFollowed(
                wanted, threadId: self.thread.id, orgId: self.orgId
            )
            self.isFollowed = thread.isFollowed
        } catch {
            self.isFollowed = wanted == false
            self.failure = .follow
        }
    }

    /// Searches this channel on the server; the results are a view, not a sync.
    func search() async {
        let term = self.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term.count >= 3 else {
            self.clearResults()
            return
        }
        try? await Task.sleep(for: .milliseconds(300))
        guard Task.isCancelled == false else { return }
        let results = try? await self.syncService.searchComments(
            threadId: self.thread.id, orgId: self.orgId, query: term
        )
        guard Task.isCancelled == false else { return }
        self.searchFailed = results == nil
        self.searchResults = results?.filter { self.isHidden($0) == false }
    }

    func clearSearch() {
        self.searchText = ""
        self.clearResults()
    }

    private func clearResults() {
        self.searchResults = nil
        self.searchFailed = false
    }

    /// Brings `comment` on screen, loading the window around it if the
    /// local history does not reach that far back yet.
    func jump(to comment: BlubberComment) async {
        self.clearSearch()
        if self.rows.contains(where: { $0.id == "c-\(comment.id)" }) == false {
            await self.sync(.fillGap(before: comment.mkdate.addingTimeInterval(1)))
        }
        self.scrollTarget = "c-\(comment.id)"
    }

    func consumeScrollTarget() {
        self.scrollTarget = nil
    }

    // MARK: - Own messages

    func beginEdit(_ comment: BlubberComment) {
        if self.editingComment == nil { self.draftBeforeEdit = self.draft }
        self.editingComment = comment
        self.draft = comment.contentRaw
    }

    func cancelEdit() {
        self.draft = ""
        self.endEdit()
    }

    /// Brings back what was in the composer before, unless something new is.
    private func endEdit() {
        self.editingComment = nil
        if self.draft.isEmpty { self.draft = self.draftBeforeEdit }
        self.draftBeforeEdit = ""
    }

    func delete(_ comment: BlubberComment) async {
        do {
            try await self.commentEditor.delete(comment)
        } catch {
            self.failure = .delete
        }
        await self.refreshRows()
    }

    private func commit(edit comment: BlubberComment, content: String) async -> Bool {
        let committed: Bool
        do {
            try await self.commentEditor.edit(comment, content: content)
            committed = true
        } catch {
            self.failure = .edit
            committed = false
        }
        await self.refreshRows()
        return committed
    }

    func retry(_ item: BlubberOutboxItem) async {
        try? await self.outboxWorker.retry(id: item.id, orgId: self.orgId)
        await self.outboxWorker.drain(orgId: self.orgId)
        await self.refreshRows()
    }

    func discard(_ item: BlubberOutboxItem) async {
        try? await self.outboxWorker.discard(id: item.id, orgId: self.orgId)
        await self.refreshRows()
    }

    // MARK: - Internals

    private func sync(_ trigger: BlubberSyncTrigger) async {
        let outcome = await self.syncService.syncChannel(threadId: self.thread.id, orgId: self.orgId, trigger: trigger)
        switch outcome {
        case .synced: self.consecutiveFailures = 0
        case .failed: self.consecutiveFailures += 1
        case .unavailable:
            self.isUnavailable = true
            self.pollTask?.cancel()
            self.pollTask = nil
        }
        await self.refreshRows()
    }

    private func refreshRows() async {
        let comments = await (try? self.commentRepository.all(threadId: self.thread.id, orgId: self.orgId)) ?? []
        let storedState = try? await self.threadRepository.syncState(forId: self.thread.id, orgId: self.orgId)
        let state = storedState ?? BlubberChannelSyncState()
        let queued = await (try? self.outboxRepository.all(forOrgId: self.orgId)) ?? []
        let outbox = queued.filter { $0.threadId == self.thread.id }
        self.hiddenAuthorIds = HiddenAuthorsStore.hiddenIds(forOrgId: self.orgId)
        let visible = comments.filter { self.isHidden($0) == false }
        var rendered: [String: BlubberRenderedComment] = [:]
        for comment in visible {
            let key = Self.renderKey(comment)
            rendered[key] = self.renderedComments[key] ?? Self.render(comment)
        }
        self.renderedComments = rendered
        self.historyExhausted = state.historyExhausted
        self.rows = BlubberTimeline.rows(
            comments: visible,
            ranges: state.ranges,
            outbox: outbox,
            visitedAt: self.dividerMarker,
            currentUserId: self.currentUserId
        )
    }

    private func isHidden(_ comment: BlubberComment) -> Bool {
        guard let authorId = comment.authorId, authorId != self.currentUserId else { return false }
        return self.hiddenAuthorIds.contains(authorId)
    }

    private func startPolling() {
        self.pollTask?.cancel()
        self.pollTask = Task { [weak self] in
            while Task.isCancelled == false {
                guard let self else { return }
                let delay = BlubberPollBackoff.delay(
                    base: self.intervals.channelOpen,
                    consecutiveFailures: self.consecutiveFailures,
                    jitter: Double.random(in: 0 ... 1),
                    maxDelay: self.intervals.maxBackoff
                )
                try? await Task.sleep(for: .seconds(delay))
                guard Task.isCancelled == false else { return }
                await self.outboxWorker.drain(orgId: self.orgId)
                // The next round asks again; a failed one is no news.
                await ServerProblemHold.silently { await self.sync(.poll) }
            }
        }
    }
}
