//
//  ForumDiscussionViewModel.swift
//  App / Features / Forum
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  State holder for one forum discussion: its postings as a timeline, an
//  answer composer with optional quote, and emoji reactions.
//
//  Reading a discussion marks it read server-side (the stock forum updates
//  the read point on the postings fetch), so no local read state is kept.
//
//  A reply or reaction counts as done once the server has taken it. The
//  timeline shows it at once and is re-read afterwards; whether that second
//  step works does not change the outcome of the first. When the answer to
//  a reply gets lost, the fresh postings tell whether it arrived, so it is
//  never posted twice.
//
//  `@Observable` (iOS 17), `@MainActor`.
//

import Foundation
import Observation
import OSLog
import StudIpCore
import StudIpPlatform

/// State of the postings timeline.
enum ForumPostingsViewState: Equatable {
    case loading
    /// The postings to show, without those of hidden people.
    case loaded([ForumPosting])
    case error(String)
    /// The API does not offer this discussion (403, 404).
    case webFallback
}

/// The posting the composer is currently quoting.
struct ForumQuoteTarget: Equatable, Identifiable {
    let id: String
    let authorName: String
    let plainText: String
}

/// What the composer of a discussion holds, kept while it is closed.
struct ForumReplyDraft: Equatable {
    var text: String
    var quote: ForumQuoteTarget?
    /// A reply whose answer is missing.
    var unconfirmed: ForumReplyAttempt?
}

/// What a write reports back to the person.
enum ForumActionNotice: Equatable {
    /// The server turned the reply down; nothing was posted.
    case replyFailed
    /// No answer came, and the discussion could not be re-read either.
    case replyUnconfirmed
    /// An earlier reply without an answer did arrive; the text now in the
    /// composer was not sent.
    case earlierReplyArrived
    case reactionFailed

    var titleKey: String {
        switch self {
        case .replyFailed: "feat.forum.error.reply.title"
        case .replyUnconfirmed: "feat.forum.error.reply_unconfirmed.title"
        case .earlierReplyArrived: "feat.forum.notice.reply_arrived.title"
        case .reactionFailed: "feat.forum.error.reaction.title"
        }
    }

    var messageKey: String {
        switch self {
        case .replyFailed: "feat.forum.error.reply"
        case .replyUnconfirmed: "feat.forum.error.reply_unconfirmed"
        case .earlierReplyArrived: "feat.forum.notice.reply_arrived"
        case .reactionFailed: "feat.forum.error.reaction"
        }
    }
}

/// View model for ``ForumDiscussionView``.
@Observable
@MainActor
final class ForumDiscussionViewModel {
    // MARK: - State

    private(set) var viewState: ForumPostingsViewState = .loading
    /// The composer's text.
    var draft: String = ""
    /// The posting being quoted, if any; shown as a banner above the composer.
    private(set) var quoteTarget: ForumQuoteTarget?
    /// Outcome of a write the person has to know about.
    var notice: ForumActionNotice?
    /// True while a reply or reaction write is in flight.
    private(set) var isSending: Bool = false

    /// The discussion being read.
    let discussion: ForumDiscussion
    /// Whether replies are possible: not in a closed discussion, and not
    /// where the API does not offer this one.
    var canReply: Bool {
        self.discussion.isClosed == false && self.syncService != nil && self.viewState != .webFallback
    }

    /// Whether the discussion has postings, all of them by hidden people.
    var showsOnlyHidden: Bool {
        self.viewState == .loaded([]) && self.postings.isEmpty == false
    }

    /// Emojis the reaction picker offers.
    let reactionEmojis = ForumReactions.defaultEmojis

    // MARK: - Dependencies (optional – preview init omits them)

    private let repository: (any ForumPostingRepository)?
    private let syncService: ForumSyncService?
    private let sessionRepository: (any SessionStateRepository)?
    private let drafts: SessionDrafts<ForumReplyDraft>?

    private var cachedOrgId: String?
    /// Every posting, including those of hidden people.
    private var postings: [ForumPosting] = []
    /// People the user hid in this org.
    private var hiddenUserIds: Set<String> = []
    /// A reply whose answer never came. Checked before the next one goes out.
    @ObservationIgnored private var unconfirmedReply: ForumReplyAttempt?
    /// The signed-in user, resolved once on first load so the reaction bar
    /// can mark the current user's own reactions.
    private var currentUserId: String?
    /// Where a content report is addressed: the institution's support
    /// address, or the app's own when the institution names none. Resolved
    /// on first load so reporting is offered only once it is known.
    private(set) var reportRecipient: ContentReport.Recipient?

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "feat.forum"
    )

    // MARK: - Inits

    /// Production init with dependency injection.
    init(
        discussion: ForumDiscussion,
        repository: any ForumPostingRepository,
        syncService: ForumSyncService,
        sessionStateRepository: any SessionStateRepository,
        drafts: SessionDrafts<ForumReplyDraft>
    ) {
        self.discussion = discussion
        self.repository = repository
        self.syncService = syncService
        self.sessionRepository = sessionStateRepository
        self.drafts = drafts
        if let kept = drafts[discussion.id, orgId: discussion.orgId] {
            self.draft = kept.text
            self.quoteTarget = kept.quote
            self.unconfirmedReply = kept.unconfirmed
        }
    }

    /// Preview init for previews and snapshots. `load` is a no-op.
    init(
        discussion: ForumDiscussion,
        initialState: ForumPostingsViewState = .loading,
        currentUserId: String? = nil
    ) {
        self.discussion = discussion
        self.viewState = initialState
        if case let .loaded(postings) = initialState { self.postings = postings }
        self.repository = nil
        self.syncService = nil
        self.sessionRepository = nil
        self.drafts = nil
        self.currentUserId = currentUserId
    }

    // MARK: - Load

    func load() async {
        guard let repository, let syncService, let sessionRepository else { return }

        if case .loaded = self.viewState {} else {
            self.viewState = .loading
        }

        guard let orgId = await self.currentOrgId(sessionRepository) else { return }
        self.cachedOrgId = orgId
        await self.resolveCurrentUser(orgId: orgId)
        if self.reportRecipient == nil {
            self.reportRecipient = await ContentReport.recipient(from: sessionRepository)
        }

        if let cached = try? await repository.forDiscussion(self.discussion.id, orgId: orgId), cached.isNotEmpty {
            self.show(cached)
        }

        await self.sync(orgId: orgId, syncService: syncService, repository: repository)
    }

    /// The signed-in org; without one it shows the reason and returns `nil`.
    private func currentOrgId(_ sessionRepository: any SessionStateRepository) async -> String? {
        do {
            if let session = try await sessionRepository.loadCurrentSession() { return session.orgId }
            self.viewState = .error("feat.forum.error.no_session")
        } catch {
            self.viewState = .error("feat.forum.error.network")
        }
        return nil
    }

    /// Fetches the current state and shows it; a failure keeps what is
    /// already on screen, unless the forum is no longer available.
    private func sync(
        orgId: String,
        syncService: ForumSyncService,
        repository: any ForumPostingRepository
    ) async {
        do {
            try await syncService.syncPostings(discussionId: self.discussion.id, orgId: orgId)
            try await self.show(repository.forDiscussion(self.discussion.id, orgId: orgId))
        } catch {
            Self.logger.error("Forum postings sync failed: \(error.localizedDescription, privacy: .public)")
            // Also over a cached copy: whoever lost access stops reading it.
            if (error as? JsonApiError)?.isForumUnavailable == true {
                self.postings = []
                self.viewState = .webFallback
                return
            }
            if case .loaded = self.viewState { return }
            self.viewState = .error("feat.forum.error.network")
        }
    }

    private func resolveCurrentUser(orgId: String) async {
        guard self.currentUserId == nil else { return }
        self.currentUserId = try? await self.syncService?.currentUserId(orgId: orgId)
    }

    /// Takes over `postings` and shows those of people who are not hidden.
    private func show(_ postings: [ForumPosting]) {
        self.postings = postings
        if let orgId = self.cachedOrgId {
            self.hiddenUserIds = HiddenAuthorsStore.hiddenIds(forOrgId: orgId)
        }
        self.viewState = .loaded(postings.filter {
            $0.isWritten(byAnyOf: self.hiddenUserIds, currentUserId: self.currentUserId) == false
        })
    }

    /// Re-reads the discussion. `false` when that failed; the timeline then
    /// stays as it is.
    private func reload(orgId: String) async -> Bool {
        guard let repository, let syncService else { return false }
        do {
            try await syncService.syncPostings(discussionId: self.discussion.id, orgId: orgId)
            try await self.show(repository.forDiscussion(self.discussion.id, orgId: orgId))
            return true
        } catch {
            Self.logger.error("Forum postings reload failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    // MARK: - Reactions

    /// The reaction tallies for a posting, with the current user's own marked
    /// and hidden people left out.
    func tallies(for posting: ForumPosting) -> [ForumReactionTally] {
        posting.reactionTallies(currentUserId: self.currentUserId, hiddenUserIds: self.hiddenUserIds)
    }

    /// Toggles the current user's reaction of `emoji` on `posting`: removes it
    /// if already placed, otherwise adds it.
    func toggleReaction(_ emoji: String, on posting: ForumPosting) async {
        guard let syncService, let orgId = self.cachedOrgId, self.isSending == false else { return }
        self.isSending = true
        defer { self.isSending = false }
        let mine = self.currentUserId.flatMap { userId in
            posting.reactions.first { $0.emoji == emoji && $0.userId == userId }
        }
        do {
            if let mine {
                try await syncService.removeReaction(id: mine.id, orgId: orgId)
                self.replaceReactions(of: posting.id) { $0.filter { $0.id != mine.id } }
            } else {
                let placed = try await syncService.react(postingId: posting.id, emoji: emoji, orgId: orgId)
                let own = ForumReaction(
                    id: placed.id,
                    orgId: orgId,
                    postingId: posting.id,
                    emoji: emoji,
                    userId: placed.userId ?? self.currentUserId
                )
                self.replaceReactions(of: posting.id) { $0.filter { $0.id != own.id } + [own] }
            }
        } catch {
            self.notice = .reactionFailed
            Self.logger.error("Reaction failed: \(error.localizedDescription, privacy: .public)")
            return
        }
        _ = await self.reload(orgId: orgId)
    }

    private func replaceReactions(of postingId: String, _ change: ([ForumReaction]) -> [ForumReaction]) {
        self.show(self.postings.map { posting in
            posting.id == postingId ? posting.with(reactions: change(posting.reactions)) : posting
        })
    }

    // MARK: - Authors

    /// The name to show for the posting's author.
    func authorName(of posting: ForumPosting) -> String {
        if posting.isAnonymous { return String(localized: "feat.forum.anonymous") }
        if let name = posting.author?.name, name.isEmpty == false { return name }
        if let authorId = posting.author?.id, authorId == self.currentUserId {
            return String(localized: "feat.forum.you")
        }
        return String(localized: "feat.forum.unknown_author")
    }

    /// Whether `posting` offers "hide person": someone else wrote it under
    /// their name. Never on an anonymous posting.
    func canHideAuthor(of posting: ForumPosting) -> Bool {
        guard posting.isAnonymous == false, let authorId = posting.author?.id, self.currentUserId != nil else {
            return false
        }
        return authorId != self.currentUserId
    }

    /// Stops showing the author's postings and reactions on this device.
    func hideAuthor(of posting: ForumPosting) {
        guard let orgId = self.cachedOrgId, let author = posting.author, self.canHideAuthor(of: posting) else {
            return
        }
        HiddenAuthorsStore.hide(id: author.id, name: author.name.isEmpty ? nil : author.name, orgId: orgId)
        if self.quoteTarget?.id == posting.id { self.quoteTarget = nil }
        self.applyHiddenPeople()
    }

    /// Filters the timeline again after the list of hidden people changed.
    func applyHiddenPeople() {
        guard case .loaded = self.viewState else { return }
        self.show(self.postings)
    }

    // MARK: - Report

    /// The report draft for `posting`; `nil` until the support address is
    /// known. Offered for everyone else's postings (reporting your own makes
    /// no sense); if the author is unknown it stays available. The draft
    /// names only the JSON:API ids, never the text (see ``ContentReport``).
    func reportRequest(for posting: ForumPosting) -> ContentReportRequest? {
        guard let reportRecipient else { return nil }
        if let authorId = posting.author?.id, authorId == self.currentUserId { return nil }
        return ContentReportRequest(
            recipient: reportRecipient,
            subject: .forumPosting(discussionId: self.discussion.id, postingId: posting.id)
        )
    }

    // MARK: - Quote + reply

    /// Begins quoting a posting: fills the quote banner above the composer.
    /// The quote goes out to everyone, so an anonymous author stays
    /// anonymous in it, the user included. Quotes inside the posting are
    /// left out.
    func startQuote(_ posting: ForumPosting) {
        let known = posting.author?.name ?? ""
        let name = posting.isAnonymous || known.isEmpty == false
            ? self.authorName(of: posting) : String(localized: "feat.forum.unknown_author")
        self.quoteTarget = ForumQuoteTarget(
            id: posting.id,
            authorName: name,
            plainText: ForumMarkup.ownText(fromHtml: posting.bodyHtml)
        )
    }

    /// Clears the pending quote without clearing the typed reply.
    func clearQuote() {
        self.quoteTarget = nil
    }

    /// Whether the composer currently has something to send.
    var canSend: Bool {
        self.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }

    /// Keeps the composer's content for the next visit.
    func keepDraft() {
        let isEmpty = self.draft.isEmpty && self.quoteTarget == nil && self.unconfirmedReply == nil
        self.drafts?[self.discussion.id, orgId: self.discussion.orgId] = isEmpty ? nil : ForumReplyDraft(
            text: self.draft, quote: self.quoteTarget, unconfirmed: self.unconfirmedReply
        )
    }

    /// Posts the reply, quoting when a target is set.
    func send() async {
        guard let syncService, let orgId = self.cachedOrgId, self.canSend, self.isSending == false else { return }
        self.isSending = true
        defer {
            self.isSending = false
            self.keepDraft()
        }

        let text = self.draft
        let quote = self.quoteTarget
        let content = ForumMarkup.replyBody(
            quoting: quote.map { ForumMarkup.quote(author: $0.authorName, plainText: $0.plainText) },
            plainText: text
        )
        guard await self.settleUnconfirmedReply(content: content, text: text, quote: quote, orgId: orgId)
        else { return }

        let attempt = ForumReplyAttempt(
            content: content, parentId: quote?.id, knownPostingIds: Set(self.postings.map(\.id))
        )
        // Unconfirmed until the answer is there, also when the person leaves
        // the discussion in the meantime.
        self.unconfirmedReply = attempt
        do {
            let posting = try await syncService.reply(
                discussionId: self.discussion.id, content: content, parentId: quote?.id, orgId: orgId
            )
            self.unconfirmedReply = nil
            self.clearComposer(ifStill: text, quote: quote)
            self.show(self.postings.filter { $0.id != posting.id } + [posting])
            _ = await self.reload(orgId: orgId)
        } catch {
            Self.logger.error("Reply failed: \(error.localizedDescription, privacy: .public)")
            if let error = error as? JsonApiError, (400 ..< 500).contains(error.status) {
                self.unconfirmedReply = nil
                self.notice = .replyFailed
                return
            }
            // Timeout, dropped connection, 5xx or an unreadable answer: the
            // posting may exist nevertheless.
            guard await self.reload(orgId: orgId), await self.canRecogniseOwnPostings(orgId: orgId) else {
                self.notice = .replyUnconfirmed
                return
            }
            if self.arrived(attempt) {
                self.unconfirmedReply = nil
                self.clearComposer(ifStill: text, quote: quote)
            } else {
                self.notice = .replyFailed
            }
        }
    }

    /// Finds out about an earlier reply without an answer before another one
    /// goes out. Returns whether sending may go on.
    private func settleUnconfirmedReply(
        content: String,
        text: String,
        quote: ForumQuoteTarget?,
        orgId: String
    ) async -> Bool {
        guard let earlier = self.unconfirmedReply else { return true }
        guard await self.reload(orgId: orgId), await self.canRecogniseOwnPostings(orgId: orgId) else {
            self.notice = .replyUnconfirmed
            return false
        }
        guard self.arrived(earlier) else {
            self.unconfirmedReply = nil
            return true
        }
        self.unconfirmedReply = nil
        if earlier.content == content {
            self.clearComposer(ifStill: text, quote: quote)
        } else {
            self.notice = .earlierReplyArrived
        }
        return false
    }

    private func canRecogniseOwnPostings(orgId: String) async -> Bool {
        await self.resolveCurrentUser(orgId: orgId)
        return self.currentUserId != nil
    }

    private func arrived(_ attempt: ForumReplyAttempt) -> Bool {
        guard let currentUserId else { return false }
        return attempt.arrived(in: self.postings, currentUserId: currentUserId) != nil
    }

    /// Keeps whatever was typed or picked while the reply was on its way.
    private func clearComposer(ifStill text: String, quote: ForumQuoteTarget?) {
        if self.draft == text { self.draft = "" }
        if self.quoteTarget == quote { self.quoteTarget = nil }
    }
}
