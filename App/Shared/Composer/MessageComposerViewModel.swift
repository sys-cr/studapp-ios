//
//  MessageComposerViewModel.swift
//  App / Shared
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  State holder for the message composer (plain-text compose and
//  reply).
//
//  Lifecycle:
//    - "New message" – completely empty, the user fills in everything.
//    - "Reply" – subject prefilled with `"Re: ..."`, one recipient
//      prefilled (the original sender). The user can change or add
//      recipients, edit the subject, write the body.
//
//  Send path:
//    1. Defensive local validation (subject + body not empty, at
//       least one recipient) – prevents pointless 422 roundtrips.
//    2. ``JsonApiClient/post(_:body:at:)`` against `/messages` with
//       JSON:API body:
//         { type: "messages",
//           attributes: { subject, message, tags? },
//           relationships: { recipients: [users...] } }
//    3. 429 -> dedicated error mapping (rate-limit hint in the sheet).
//    4. Other `JsonApiError` -> generic network error.
//    5. Success -> `sendState = .sent`; the caller
//       (`MessagesRootView`) closes the sheet and triggers
//       `messagesVM.load()` (inbox/outbox re-sync; the sent-message
//       state is live afterwards).
//
//  Recipient search:
//    - Debounce: 300 ms from the last keystroke.
//    - At least 3 characters – otherwise an empty-state hint is shown.
//    - Server roundtrip per search (no cache, privacy by design –
//      see ``UserSearchRepository`` docs).
//

import Foundation
import Observation
import OSLog
import StudIpCore
import StudIpPlatform
import StudIpUI

/// Reply context: what the "Reply" button should prefill.
struct MessageReplyContext: Equatable {
    /// Original subject – the composer turns it into `"Re: <subject>"`
    /// unless the `"Re: "` prefix is already there.
    let originalSubject: String

    /// Sender ID of the original message (for the recipient relation).
    let senderId: String

    /// Sender's name as the message carries it.
    var senderName: String?
}

/// Forward context: what the "Forward" button should prefill.
///
/// Unlike reply, the recipient is empty (the user picks new
/// addressees) and the original body is preserved so the user can
/// keep, trim, or annotate it before sending.
struct MessageForwardContext: Equatable {
    /// Original subject – prefixed with `"Fwd: "` unless already
    /// present (case-insensitive).
    let originalSubject: String

    /// Original message body in plain text. The composer prefills this
    /// as the editable body so the recipient sees the forwarded
    /// content without the user having to copy/paste.
    let originalBodyPlain: String
}

/// View model for ``MessageComposerView``.
///
/// `Identifiable` via object identity so `.sheet(item: $composerVM)`
/// can react to show/hide (each "New" / "Reply" action creates a new
/// instance).
@Observable
@MainActor
final class MessageComposerViewModel: Identifiable {
    nonisolated var id: ObjectIdentifier {
        ObjectIdentifier(self)
    }

    /// UI phase of the composer.
    enum SendState: Equatable {
        case editing
        case sending
        case sent
        /// Translation key of the error text (e.g.
        /// `"feat.messages.composer.error.rate_limit"`).
        case failed(String)
    }

    // MARK: - Input state (UI-bound)

    /// Subject. Trimmed for validation.
    var subject: String

    /// Message body (plain text). Trimmed for validation.
    var body: String

    /// Current recipients (chips above the text field).
    private(set) var recipients: [UserSummary]

    /// Current search text in the recipient picker. The UI binds to
    /// it via `Bindable`/`@Bindable`. Search fires with a 300 ms
    /// debounce from the third character.
    var searchQuery: String = ""

    /// Current server hits of the recipient search (max 30).
    private(set) var searchResults: [UserSummary] = []

    /// `true` from the keystroke until the server answered. The UI shows a
    /// spinner in the picker.
    private(set) var searchInProgress: Bool = false

    /// `true` when the last search got no answer, as opposed to no hits.
    private(set) var searchFailed: Bool = false

    /// Current send state.
    private(set) var sendState: SendState = .editing

    /// A send without an answer. It may have arrived, so the next one looks
    /// it up first.
    @ObservationIgnored private var unansweredSend: UnansweredSend?

    /// Title of the error alert.
    var errorTitleKey: LocalizedStringResource {
        guard case let .failed(key) = self.sendState, let notice = ComposerNotice(messageKey: key) else {
            return "feat.messages.composer.error.title"
        }
        return notice.titleKey
    }

    /// Subject and body as the composer opened; anything beyond them is
    /// the user's own writing, which cancel must not drop unasked.
    @ObservationIgnored private var openedWith: (subject: String, body: String) = ("", "")
    @ObservationIgnored private var openedWithRecipients: Set<String> = []

    // MARK: - Dependencies

    private let factory: JsonApiClientFactory?
    private let sessionRepository: (any SessionStateRepository)?
    private let userSearchRepository: (any UserSearchRepository)?

    /// Reply context (nil for "New message" / forward).
    private(set) var replyContext: MessageReplyContext?

    /// Forward context (nil for "New message" / reply). Mutually
    /// exclusive with ``replyContext`` – at most one of the two is set.
    private(set) var forwardContext: MessageForwardContext?

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "feat.messages.composer"
    )

    private var activeSearchTask: Task<Void, Never>?

    // MARK: - Inits

    /// Production init.
    ///
    /// - Parameters:
    ///   - replyContext: When set, the composer opens in reply mode –
    ///     subject prefixed with `"Re: "`, recipient set to the original
    ///     sender, body empty.
    ///   - forwardContext: When set, the composer opens in forward mode
    ///     – subject prefixed with `"Fwd: "`, recipients empty (user
    ///     picks new ones), body prefilled with the original plain text.
    ///     Mutually exclusive with `replyContext`; if both are passed
    ///     `replyContext` wins (forward is silently ignored – callers
    ///     are expected to pass at most one).
    ///   - presetRecipient: When set (and neither reply nor forward is
    ///     active), the composer opens with this user already in the
    ///     recipient chip and an empty subject + body – used for
    ///     "Contact lecturer" launches from the course detail. The
    ///     user can still add / remove recipients before sending.
    ///   - factory: Builds the JSON:API client for the signed-in site.
    ///   - sessionRepository: The session the message is sent from.
    ///   - userSearchRepository: Looks up the people a recipient chip
    ///     offers while typing.
    init(
        factory: JsonApiClientFactory,
        sessionRepository: any SessionStateRepository,
        userSearchRepository: any UserSearchRepository,
        replyContext: MessageReplyContext? = nil,
        forwardContext: MessageForwardContext? = nil,
        presetRecipient: UserSummary? = nil
    ) {
        self.factory = factory
        self.sessionRepository = sessionRepository
        self.userSearchRepository = userSearchRepository
        self.replyContext = replyContext
        self.forwardContext = replyContext == nil ? forwardContext : nil

        if let reply = replyContext {
            // Reply prefill – subject with `"Re: "` prefix (unless
            // already present), recipient chip with the name the message
            // carries (the full record follows asynchronously via
            // `prefillReplyRecipient`).
            self.subject = Self.prefillSubject(
                for: reply.originalSubject,
                prefix: "Re: ",
                recognizing: Self.replyPrefixes
            )
            self.body = ""
            self.recipients = [
                UserSummary(
                    id: reply.senderId,
                    orgId: "", // pulled from the session on send
                    username: "",
                    formattedName: Self.senderLabel(reply)
                )
            ]
        } else if let forward = forwardContext {
            // Forward prefill – subject with `"Fwd: "` prefix, body
            // preloaded with the original plain text so the recipient
            // sees the forwarded content without manual copy/paste.
            // No recipients – the user picks new addressees.
            self.subject = Self.prefillSubject(
                for: forward.originalSubject, prefix: "Fwd: ", recognizing: Self.forwardPrefixes
            )
            self.body = forward.originalBodyPlain
            self.recipients = []
        } else if let recipient = presetRecipient {
            // "Contact lecturer" entry-point – recipient is locked in
            // up-front, subject + body stay empty so the user starts
            // typing immediately. Identical wire shape to a normal
            // single-recipient send.
            self.subject = ""
            self.body = ""
            self.recipients = [recipient]
        } else {
            self.subject = ""
            self.body = ""
            self.recipients = []
        }
        self.openedWith = (self.subject, self.body)
        self.openedWithRecipients = self.recipientIds
    }

    /// Preview init for previews. `send(_:)` and `searchRecipients(_:)`
    /// then become no-ops.
    init(
        initialSubject: String = "",
        initialBody: String = "",
        initialRecipients: [UserSummary] = [],
        initialSendState: SendState = .editing
    ) {
        self.subject = initialSubject
        self.body = initialBody
        self.recipients = initialRecipients
        self.sendState = initialSendState
        self.factory = nil
        self.sessionRepository = nil
        self.userSearchRepository = nil
        self.replyContext = nil
        self.forwardContext = nil
        self.openedWith = (initialSubject, initialBody)
        self.openedWithRecipients = self.recipientIds
    }

    // A `deinit`-based task cancel would be cross-actor access (Swift 6
    // strict concurrency). Instead we capture `self` in the task as
    // `weak` – when the VM dies, the next step in the task itself
    // bails out. Plus, `searchQueryChanged()` explicitly cancels the
    // previous task as soon as a new one comes in.

    // MARK: - Validation

    /// `true` when subject, body, and >=1 recipient are present and
    /// no send is active.
    var canSend: Bool {
        !self.subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !self.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !self.recipients.isEmpty
            && !self.isSending
    }

    private var recipientIds: Set<String> {
        Set(self.recipients.map(\.id))
    }

    /// Whether cancelling would throw away text the user wrote or people
    /// they picked.
    var hasUnsavedText: Bool {
        func normalized(_ text: String) -> String {
            text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return normalized(self.subject) != normalized(self.openedWith.subject)
            || normalized(self.body) != normalized(self.openedWith.body)
            || self.recipientIds.isSubset(of: self.openedWithRecipients) == false
    }

    var isSending: Bool {
        if case .sending = self.sendState { return true }
        return false
    }

    /// `true` when the search is too short (< 3 chars) – the UI then
    /// shows an empty-state hint instead of an empty list.
    var searchQueryTooShort: Bool {
        let trimmed = self.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count < 3
    }

    // MARK: - Reply enrichment

    /// Fetches (best-effort) the full display name of the reply
    /// recipient from the server so the recipient chip shows more
    /// than just the ID. No-op for "New message" or when no
    /// repository is wired (preview init).
    func prefillReplyRecipient() async {
        guard
            let reply = replyContext,
            let userSearchRepository,
            let sessionRepository
        else {
            return
        }
        guard let session = try? await sessionRepository.loadCurrentSession() else {
            return
        }
        let orgId = session.orgId

        guard let enriched = try? await userSearchRepository.findById(
            reply.senderId,
            orgId: orgId
        ) else {
            // Fallback: at least set the orgId so the send path has
            // a consistent recipient object.
            self.replaceRecipient(with: UserSummary(
                id: reply.senderId,
                orgId: orgId,
                username: "",
                formattedName: Self.senderLabel(reply)
            ))
            return
        }
        self.replaceRecipient(with: enriched)
    }

    /// The sender's name as the message carries it, never the raw id.
    private static func senderLabel(_ reply: MessageReplyContext) -> String {
        guard let name = reply.senderName, name.isEmpty == false else {
            return String(localized: "feat.messages.composer.recipient.sender")
        }
        return name
    }

    /// Swaps the chip of the same person. Recipients added or removed while
    /// the lookup ran stay as the user left them.
    private func replaceRecipient(with user: UserSummary) {
        guard let index = self.recipients.firstIndex(where: { $0.id == user.id }) else { return }
        self.recipients[index] = user
    }

    // MARK: - Recipient search

    /// Triggers a debounced recipient search based on ``searchQuery``.
    /// Called by the UI on every keystroke (`onChange`). Multiple
    /// calls are allowed – we cancel the previous task.
    func searchQueryChanged() {
        self.activeSearchTask?.cancel()
        let query = self.searchQuery
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        self.searchFailed = false

        if trimmed.count < 3 {
            self.searchResults = []
            self.searchInProgress = false
            return
        }

        self.searchInProgress = true
        self.activeSearchTask = Task { [weak self] in
            // 300 ms debounce.
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard Task.isCancelled == false else { return }
            await self?.runSearch(query: trimmed)
        }
    }

    private func runSearch(query: String) async {
        // A cancelled search leaves the state to the one that replaced it.
        defer { if Task.isCancelled == false { self.searchInProgress = false } }
        guard
            let userSearchRepository,
            let sessionRepository
        else {
            return
        }
        guard let session = try? await sessionRepository.loadCurrentSession() else {
            guard Task.isCancelled == false else { return }
            self.searchResults = []
            self.searchFailed = true
            return
        }

        do {
            let results = try await userSearchRepository.search(
                query: query,
                orgId: session.orgId,
                limit: 30
            )
            guard Task.isCancelled == false else { return }
            // Filter recipients that are already selected out of the
            // suggestion list.
            let selectedIds = Set(recipients.map(\.id))
            self.searchResults = results.filter { selectedIds.contains($0.id) == false }
        } catch {
            // Silent cancel – the user keeps typing.
            guard Task.isCancelled == false else { return }
            Self.logger.error(
                "User search failed: \(error.localizedDescription, privacy: .public)"
            )
            self.searchResults = []
            self.searchFailed = true
        }
    }

    // MARK: - Recipient mutation

    func addRecipient(_ user: UserSummary) {
        guard !self.recipients.contains(where: { $0.id == user.id }) else { return }
        self.recipients.append(user)
        self.searchQuery = ""
        self.searchResults = []
    }

    func removeRecipient(_ user: UserSummary) {
        self.recipients.removeAll(where: { $0.id == user.id })
    }

    // MARK: - Send

    /// Sends the message. Drives `sendState` through. On success
    /// `sendState = .sent`; the caller can close the sheet and
    /// trigger an inbox/outbox re-sync.
    func send() async {
        guard self.canSend, let factory, let sessionRepository else { return }

        self.sendState = .sending

        guard let session = try? await sessionRepository.loadCurrentSession() else {
            self.sendState = .failed("feat.messages.composer.error.no_session")
            return
        }
        let orgId = session.orgId

        let trimmedSubject = self.subject.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedBody = self.body.trimmingCharacters(in: .whitespacesAndNewlines)

        let recipientIds = self.recipients.map(\.id)

        // JSON:API body: Stud.IP `MessageCreate.php` validates
        // `subject` + `message` as attributes and `recipients` as a
        // relationship from users. `tags` is optional (left empty).
        let writeBody = JsonApiWriteBody(
            type: "messages",
            attributes: [
                "subject": .string(trimmedSubject),
                "message": .string(trimmedBody)
            ],
            relationships: [
                "recipients": .toMany(
                    recipientIds.map { (type: "users", id: $0) }
                )
            ]
        )

        do {
            let client = try await factory.make(forOrgId: orgId)
            _ = try await client.postOnce(
                writeBody,
                at: "messages",
                text: OutgoingText(title: trimmedSubject, body: trimmedBody, recipientIds: Set(recipientIds)),
                earlier: self.unansweredSend,
                newest: { try await client.newestSentMessages() }
            )
            self.sendState = .sent
        } catch let SendOnceError.unconfirmed(attempt) {
            self.unansweredSend = attempt
            self.sendState = .failed(ComposerNotice.unconfirmed.messageKey)
        } catch SendOnceError.earlierArrived {
            self.unansweredSend = nil
            self.sendState = .failed(ComposerNotice.earlierArrived.messageKey)
        } catch let error as JsonApiError {
            sendState = .failed(Self.mapJsonApiError(error))
        } catch is CancellationError {
            self.sendState = .editing
        } catch {
            Self.logger.error(
                "Message send failed: \(error.localizedDescription, privacy: .public)"
            )
            self.sendState = .failed("feat.messages.composer.error.network")
        }
    }

    /// Resets the send state so the user can type and send again
    /// after an error (the UI calls this when dismissing the error
    /// alert).
    func dismissError() {
        if case .failed = self.sendState {
            self.sendState = .editing
        }
    }

    // MARK: - Helpers

    /// Reply markers as mail clients write them – German Outlook and
    /// Stud.IP users answer with "AW:", so "Re: AW: …" chains would grow.
    static let replyPrefixes = ["re:", "aw:"]
    /// Forward markers, including the German "WG:".
    static let forwardPrefixes = ["fwd:", "fw:", "wg:"]

    /// Prefixes `original` with `prefix` (e.g. `"Re: "`, `"Fwd: "`)
    /// unless it already starts with one of `recognizing`, compared
    /// case-insensitively and without the space, so `"re:foo"`,
    /// `"RE: foo"` and `"Aw: foo"` all count as "already prefixed".
    static func prefillSubject(for original: String, prefix: String, recognizing markers: [String]) -> String {
        let trimmed = original.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowered = trimmed.lowercased()
        if markers.contains(where: { lowered.hasPrefix($0) }) {
            return trimmed
        }
        return "\(prefix)\(trimmed)"
    }

    private static func mapJsonApiError(_ error: JsonApiError) -> String {
        switch error.status {
        case 401, 403:
            "feat.messages.composer.error.forbidden"
        case 422:
            "feat.messages.composer.error.invalid"
        case 429:
            "feat.messages.composer.error.rate_limit"
        default:
            "feat.messages.composer.error.network"
        }
    }
}
