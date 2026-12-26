//
//  MessagesViewModel.swift
//  App / Features / Messages
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  State holder for the inbox list.
//
//  Load path (`load()`):
//    1. Read current org from ``SessionStateRepository``
//    2. Capability check: `Organization.features` must list `messages`,
//       otherwise ``viewState = .unsupported``
//    3. Cache-first: ``MessageRepository/all(forOrgId:)`` – if not
//       empty, set `viewState = .loaded(...)` immediately
//    4. API sync via `JsonApiClient/paginate(MessageResource.self, ...)`
//       against `users/<userId>/inbox` (Stud.IP 6.2 routing – see
//       `RouteMap.php:679`), mapping via
//       ``Message/from(resource:orgId:)`` (sanitizes HTML body)
//    5. Reload from the repository – sorted by `mkdate desc`
//
// MARK: - as-read path (`markAsRead(_:)`):

//    1. Optimistic local update – repository + in-memory state
//    2. `PATCH /messages/{id}` with sparse fieldset
//       `{"is-read": true}` (`JsonApiClient.patch(...)`)
//    3. On API error: **keep** the local state (the user has read
//       it); the re-sync on the next `load()` corrects if needed.
//
//  Preview init (`init(initialState:)`) remains for previews –
//  `load()` and `markAsRead(_:)` are then no-ops.
//
//  `@Observable` (iOS 17), `@MainActor`.
//

import Foundation
import Observation
import OSLog
import StudIpCore
import StudIpPlatform

/// State of the message list.
enum MessagesViewState: Equatable {
    case loading
    case loaded([Message])
    case error(String)
    /// The university has not enabled the `messages` resource
    /// (capability check). The UI shows a hint instead of an empty
    /// list.
    case unsupported
}

/// Filter tabs in the ``MessagesRootView``. "Inbox" = received
/// messages (sender is not the logged-in user); "Sent" = sent by the
/// user; "Unread" = unread inbox messages (sent has no read state
/// for the sender by definition).
enum MessageFilter: Hashable, CaseIterable {
    case inbox
    case sent
    case unread
}

/// View model for ``MessagesView`` and ``MessageDetailView``.
@Observable
@MainActor
final class MessagesViewModel {
    // MARK: - State

    var viewState: MessagesViewState = .loading
    var searchText: String = ""

    /// Active filter tab (Inbox/Sent/Unread). The UI binds to this.
    /// On change, ``filteredViewState`` is recomputed – no re-sync.
    ///
    /// Defaults to `.unread` because that's the one segment the user
    /// almost always wants on tab entry – they came here to deal
    /// with what's still open. The picker's unread-dot pulls double
    /// duty as the affordance that says "yes, there's something to
    /// look at". `pickSmartDefaultFilterIfNeeded()` flips the
    /// default to `.inbox` after the first load when no unread
    /// messages remain, so a clean inbox lands on Eingang instead
    /// of an empty Ungelesen list.
    var selectedFilter: MessageFilter = .unread

    /// `true` once the user has manually picked a filter from the
    /// segmented control – locks the smart-default flip below so we
    /// only override the initial guess and never the user's choice.
    private(set) var userPickedFilter: Bool = false

    /// Logged-in user ID, used in the filter comparison
    /// (Sent = `senderId == currentUserId`). Comes from the stored
    /// profile, or from the sync when none is stored. While it is `nil`
    /// nobody can tell own messages from others, so none counts as unread
    /// and none offers reply, report or hide.
    private(set) var currentUserId: String?

    /// Senders the user hid in this org; their messages stay out of every
    /// filter and count. Loaded with the list.
    private(set) var hiddenSenderIds: Set<String> = []

    /// Recipient of reports (institution, else app support); `nil` until loaded.
    private(set) var reportRecipient: ContentReport.Recipient?

    /// Messages read here. A sync that asked before the server knew still
    /// reports them as unread, so they stay read until the server refuses.
    var readHereIds: Set<String> = []

    /// Messages the server refused to mark as read in the last bulk run;
    /// they are unread again. `nil` = nothing to tell.
    var bulkFailedCount: Int?

    // MARK: - Dependencies (optional – preview init omits them)

    // `internal` rather than `private` so the bulk-mark-as-read extension
    // (`MessagesViewModel+BulkMarkAsRead.swift`) can reach them without
    // a re-injection ceremony. The extension lives in the same module
    // and the same conceptual unit; widening the slot is the smaller
    // evil compared to duplicating the dependency wiring.
    let repository: (any MessageRepository)?
    let factory: JsonApiClientFactory?
    let sessionRepository: (any SessionStateRepository)?
    /// Shared inbox + outbox aggregation. When wired (production
    /// `AppDependencies`), `load()` delegates the server pull to this
    /// service so the inbox tab and the home-cover widget run through
    /// the exact same path / delta tracking / log channel. `nil` in
    /// preview inits.
    let messageSyncService: MessageSyncService?
    private let userProfileRepository: (any UserProfileRepository)?

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "feat.messages"
    )

    // MARK: - Inits

    /// Production init with dependency injection.
    init(
        repository: any MessageRepository,
        jsonApiClientFactory: JsonApiClientFactory,
        sessionStateRepository: any SessionStateRepository,
        messageSyncService: MessageSyncService? = nil,
        userProfileRepository: (any UserProfileRepository)? = nil
    ) {
        self.repository = repository
        self.factory = jsonApiClientFactory
        self.sessionRepository = sessionStateRepository
        self.messageSyncService = messageSyncService
        self.userProfileRepository = userProfileRepository
    }

    /// Preview init for previews / snapshot tests. `load()` and
    /// `markAsRead(_:)` then become no-ops; `viewState` stays on the
    /// passed `initialState`.
    init(
        initialState: MessagesViewState = .loading,
        currentUserId: String? = nil,
        selectedFilter: MessageFilter = .unread
    ) {
        self.viewState = initialState
        self.currentUserId = currentUserId
        self.selectedFilter = selectedFilter
        self.repository = nil
        self.factory = nil
        self.sessionRepository = nil
        self.messageSyncService = nil
        self.userProfileRepository = nil
    }

    // MARK: - Filter

    /// Returns ``viewState`` filtered by ``selectedFilter``. Other
    /// states (`loading`/`error`/`unsupported`) pass through
    /// unchanged.
    var filteredViewState: MessagesViewState {
        guard case let .loaded(all) = viewState else { return self.viewState }
        return .loaded(self.applyFilter(to: all))
    }

    /// `true` when the filter picker above the list makes sense –
    /// i.e. neither error nor unsupported. We already show it during
    /// loading so the user doesn't see UI jumps.
    var shouldShowFilter: Bool {
        switch self.viewState {
        case .loaded, .loading: true
        case .error, .unsupported: false
        }
    }

    /// Count of unread inbox messages – used by tab badges and the
    /// home cover widget. Sent messages never count as unread.
    var unreadInboxCount: Int {
        guard case let .loaded(all) = viewState, let me = self.currentUserId else { return 0 }
        return all.lazy
            .filter { $0.isRead == false && $0.senderId != me && self.isHidden($0) == false }
            .count
    }

    /// Marks the picker selection as user-driven so subsequent
    /// `pickSmartDefaultFilterIfNeeded()` calls become no-ops. The
    /// segmented-control binding wraps each tap with this call –
    /// without the latch a `.task`-driven reload would otherwise
    /// snap the user back to whatever the smart-default decided.
    func markFilterAsUserPicked() {
        self.userPickedFilter = true
    }

    /// After the initial load completes, flip the default filter to
    /// `.inbox` when the inbox carries zero unread messages. Keeps
    /// the "Ungelesen first"-experience for users who have something
    /// to deal with, but doesn't dump the rest on a permanently-
    /// empty Ungelesen screen. Becomes a no-op once the user has
    /// manually tapped a filter segment.
    func pickSmartDefaultFilterIfNeeded() {
        guard self.userPickedFilter == false else { return }
        guard self.selectedFilter == .unread else { return }
        if self.unreadInboxCount == 0 {
            self.selectedFilter = .inbox
        }
    }

    /// File-internal so the bulk-mark-as-read extension
    /// (`MessagesViewModel+BulkMarkAsRead.swift`) can reuse it without
    /// re-implementing the filter rules.
    func applyFilter(to all: [Message]) -> [Message] {
        let messages = all.filter { self.isHidden($0) == false }
        switch self.selectedFilter {
        case .inbox:
            // Received messages – sender is not the logged-in user.
            // If `currentUserId == nil` (no sync yet), show everything
            // defensively instead of accidentally blocking.
            guard let me = currentUserId else { return messages }
            return messages.filter { $0.senderId != me }
        case .sent:
            // Own messages. Without `currentUserId` no meaningful
            // filter is possible -> empty.
            guard let me = currentUserId else { return [] }
            return messages.filter { $0.senderId == me }
        case .unread:
            // Unread inbox messages (sent has no unread semantics for
            // the sender).
            let me = self.currentUserId
            return messages.filter { $0.isRead == false && $0.senderId != me }
        }
    }

    /// The messages the list shows: filter tab plus search.
    var visibleMessages: [Message] {
        guard case let .loaded(all) = self.viewState else { return [] }
        return Self.matches(in: self.applyFilter(to: all), for: self.searchText)
    }

    static func matches(in messages: [Message], for query: String) -> [Message] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).localizedLowercase
        guard needle.isEmpty == false else { return messages }
        return messages.filter { message in
            message.subject.localizedLowercase.contains(needle)
                || (message.senderName?.localizedLowercase.contains(needle) ?? false)
                || message.bodyPlain.localizedLowercase.contains(needle)
        }
    }

    // MARK: - Load path

    /// Triggers the load cycle: capability check, cache-first, then
    /// API sync. In preview mode (no DI) a no-op.
    func load(force: Bool = false) async {
        // `factory` is only required by `markAsRead`; the load path
        // delegates the server pull to `messageSyncService`. Keeping
        // `factory` out of this guard lets the load run even in
        // hypothetical test setups that wire the sync service but
        // skip the JSON:API factory.
        guard
            let repository,
            let sessionRepository
        else {
            return
        }

        // A refresh keeps the list on screen.
        if case .loaded = self.viewState {} else { self.viewState = .loading }
        guard let session = await self.currentSession(from: sessionRepository) else { return }

        // Capability check: don't open the inbox if the university
        // does not officially offer the `messages` resource
        // (adaptability over uniformity). The UI then shows a hint
        // instead of an empty list. On decode failure (schema drift)
        // we conservatively assume the university offers the
        // feature – otherwise an error in the org snapshot would
        // wrongly pass as "feature not available".
        if let org = session.decodeOrgSnapshot(), org.hasFeature("messages") == false {
            self.viewState = .unsupported
            return
        }

        let orgId = session.orgId
        self.hiddenSenderIds = HiddenAuthorsStore.hiddenIds(forOrgId: orgId)
        self.reportRecipient = await ContentReport.recipient(from: sessionRepository)

        await self.readStoredUserId(orgId: orgId)

        // Cache-first: show the existing state immediately.
        if let cached = try? await repository.all(forOrgId: orgId), cached.isEmpty == false {
            self.viewState = .loaded(self.withLocalReads(cached))
        }

        // API sync (best-effort). Delegated to the shared service so
        // the inbox tab and the home-cover widget share one path.
        guard let messageSyncService else {
            // No sync service wired (preview / test): keep a cache
            // hit, otherwise report the missing data.
            self.showErrorUnlessLoaded()
            return
        }
        let result = await messageSyncService.syncAggregated(orgId: orgId, force: force)
        if let me = result.currentUserId {
            self.currentUserId = me
        }
        do {
            let messages = try await repository.all(forOrgId: orgId)
            self.viewState = messages.isEmpty && result.failed
                ? .error("feat.messages.error.network")
                : .loaded(self.withLocalReads(messages))
            for message in messages where message.isRead == false && self.readHereIds.contains(message.id) {
                try? await repository.setRead(true, forId: message.id, orgId: orgId)
            }
        } catch {
            Self.logger.error("Cache read after sync failed: \(error.localizedDescription, privacy: .public)")
            self.showErrorUnlessLoaded()
        }
    }

    private func withLocalReads(_ messages: [Message]) -> [Message] {
        messages.map { self.readHereIds.contains($0.id) ? $0.withIsRead(true) : $0 }
    }

    private func readStoredUserId(orgId: String) async {
        guard let profile = try? await self.userProfileRepository?.find(forOrgId: orgId) else { return }
        self.currentUserId = profile.id
    }

    /// Loads the current session; sets the error state and returns `nil`
    /// when there is none or it cannot be read.
    private func currentSession(from sessionRepository: any SessionStateRepository) async -> SessionState? {
        do {
            guard let session = try await sessionRepository.loadCurrentSession() else {
                self.viewState = .error("feat.messages.error.no_session")
                return nil
            }
            return session
        } catch {
            Self.logger.error("loadCurrentSession failed: \(error.localizedDescription, privacy: .public)")
            self.viewState = .error("feat.messages.error.network")
            return nil
        }
    }

    /// Shows the network error unless cached messages are already on screen.
    private func showErrorUnlessLoaded() {
        if case .loaded = self.viewState { return }
        self.viewState = .error("feat.messages.error.network")
    }

    // MARK: - Report, hide

    /// Whether `message` offers report and hide: someone else sent it.
    func isForeign(_ message: Message) -> Bool {
        guard let me = self.currentUserId, let sender = message.senderId, sender.isEmpty == false
        else { return false }
        return sender != me
    }

    /// Whether `message` can be answered: it has a sender, and that is not
    /// the user.
    func canReply(to message: Message) -> Bool {
        self.isForeign(message)
    }

    /// The report draft for `message`; `nil` until the recipient is loaded.
    func reportRequest(for message: Message) -> ContentReportRequest? {
        guard let reportRecipient, self.isForeign(message) else { return nil }
        return ContentReportRequest(recipient: reportRecipient, subject: .message(id: message.id))
    }

    /// Stops showing the sender's messages on this device. The name is kept
    /// for the list of hidden people in the settings.
    func hideSender(of message: Message) {
        guard let sender = message.senderId, self.isForeign(message) else { return }
        HiddenAuthorsStore.hide(id: sender, name: message.senderName, orgId: message.orgId)
        self.hiddenSenderIds = HiddenAuthorsStore.hiddenIds(forOrgId: message.orgId)
    }

    /// Takes over people hidden or shown again elsewhere in the app.
    func reloadHiddenSenders() async {
        guard let session = try? await self.sessionRepository?.loadCurrentSession() else { return }
        self.hiddenSenderIds = HiddenAuthorsStore.hiddenIds(forOrgId: session.orgId)
    }

    private func isHidden(_ message: Message) -> Bool {
        guard let sender = message.senderId, sender != self.currentUserId else { return false }
        return self.hiddenSenderIds.contains(sender)
    }

    /// Fetches a message's body **live** from Stud.IP for the detail view.
    /// Bodies are never cached locally (privacy: data minimisation), so the
    /// detail view must pull the content on demand. Returns the full message
    /// (subject + body) or `nil` on failure / missing dependencies.
    func fetchBody(for message: Message) async -> Message? {
        guard let messageSyncService, let sessionRepository else { return nil }
        do {
            guard let session = try await sessionRepository.loadCurrentSession() else { return nil }
            return try await messageSyncService.fetchFullMessage(id: message.id, orgId: session.orgId)
        } catch {
            Self.logger.error("fetchBody failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Optimistic mark-as-read: local first, then `PATCH /messages/{id}`.
    /// Server errors are logged, but the local state remains until the next
    /// `load()` – the user has read the message.
    func markAsRead(_ message: Message) async {
        guard
            let repository,
            let factory,
            let sessionRepository
        else {
            return
        }
        guard message.isRead == false else { return }
        // Own sent messages have no unread semantics for us – a PATCH
        // for them would be semantically pointless and might return
        // 403 server-side.
        if let me = currentUserId, message.senderId == me { return }

        let orgId = message.orgId
        self.readHereIds.insert(message.id)

        // 1) Flip locally immediately.
        do {
            try await repository.setRead(true, forId: message.id, orgId: orgId)
        } catch {
            Self.logger.error("Local setRead failed: \(error.localizedDescription, privacy: .public)")
            // Continue regardless – otherwise the UI keeps showing
            // the message as unread.
        }

        // 2) Mirror in the UI state.
        if case let .loaded(items) = viewState {
            let updated = items.map { item in
                item.id == message.id && item.orgId == orgId
                    ? item.withIsRead(true)
                    : item
            }
            self.viewState = .loaded(updated)
        }

        // 3) Inform the server (best-effort).
        do {
            // Make sure the current session still belongs to the same
            // org – otherwise the PATCH would go against the wrong
            // tenant (org-switch protection).
            guard let session = try? await sessionRepository.loadCurrentSession(),
                  session.orgId == orgId
            else {
                Self.logger.warning("Mark-as-read: no active session or org switch – skipping PATCH")
                return
            }
            let client = try await factory.make(forOrgId: orgId)
            _ = try await client.patch(
                MessageResource.self,
                id: message.id,
                type: "messages",
                fields: ["is-read": .boolean(true)],
                at: "messages/\(message.id)"
            )
        } catch {
            self.readHereIds.remove(message.id)
            Self.logger
                .error(
                    "PATCH messages/\(message.id, privacy: .private(mask: .hash)) failed: \(error.localizedDescription, privacy: .public)"
                )
        }
    }

    // MARK: - Bulk mark-as-read (split – see `MessagesViewModel+BulkMarkAsRead.swift`)

    /// `nil` while no bulk run is active. Set on `bulkMarkAsRead(_:)`
    /// entry; cleared on exit (success or partial failure). Stored
    /// here because Swift does not allow stored properties in class
    /// extensions; the bulk logic itself lives in the
    /// `+BulkMarkAsRead.swift` extension.
    var bulkProgress: BulkProgress?

    /// Threshold above which the view shows a progress overlay; below
    /// the bulk runs silently. Public for tests.
    static let bulkProgressThreshold: Int = 10

    // Bulk variant of ``markAsRead(_:)``. Marks every passed message as
    // read via parallel `PATCH /messages/{id}` calls, with a concurrency
    // limit of 4 to stay below Stud.IP's server-side rate limit and to
    // keep the device-side request queue shallow.
    //
    // Local state is set optimistically for every item; if the server
    // rejects an individual `PATCH`, the local state stays "read"
    // (the user *has* read it) – the next `load()` re-syncs.
    //
    // Own sent messages are skipped (they have no unread semantics for
    // the sender; the server would 403 the PATCH).
}
