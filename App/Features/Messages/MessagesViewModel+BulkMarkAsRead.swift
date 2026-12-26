//
//  MessagesViewModel+BulkMarkAsRead.swift
//  App / Features / Messages
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Bulk mark-as-read extension for ``MessagesViewModel``.
//
//  Why split:
//   - Bulk mark-as-read is the largest single concern in the view
//     model (~170 lines including the inner `BulkProgress` type, the
//     concurrency-4 PATCH loop, and the "all unread in filter"
//     wrapper). Splitting it out keeps the main VM focused on load +
//     filter + single-item mark-as-read, and lets the file-size
//     budget stay green.
//   - The off-main static helper `patchIsRead` only exists for the
//     bulk path – moving it next to its single caller makes the
//     intent obvious.
//

import Foundation
import OSLog
import StudIpCore
import StudIpPlatform

extension MessagesViewModel {
    // MARK: - Bulk progress

    /// Reported back to the view while a bulk run is in flight. Updated
    /// from the main actor; the view binds to it to show a linear
    /// progress overlay for selections ≥ 10 items.
    struct BulkProgress: Equatable {
        var completed: Int
        var total: Int

        var fraction: Double {
            self.total > 0 ? Double(self.completed) / Double(self.total) : 0
        }
    }

    // MARK: - Public bulk entry points

    /// Bulk variant of ``markAsRead(_:)``. Marks every passed message as
    /// read via parallel `PATCH /messages/{id}` calls, with a concurrency
    /// limit of 4 to stay below Stud.IP's server-side rate limit and to
    /// keep the device-side request queue shallow.
    ///
    /// Local state is set optimistically for every item. Messages whose
    /// `PATCH` failed become unread again and are counted in
    /// `bulkFailedCount`.
    ///
    /// Own sent messages are skipped (they have no unread semantics for
    /// the sender; the server would 403 the PATCH).
    func bulkMarkAsRead(_ messages: [Message]) async {
        guard
            let repository,
            let factory,
            let sessionRepository
        else {
            return
        }

        let targets = self.bulkTargets(messages)
        guard targets.isEmpty == false else { return }

        // Capture orgId at the start so a mid-flight org switch can't
        // misroute the remaining PATCH calls to a different tenant.
        let orgId: String
        if let first = targets.first {
            orgId = first.orgId
        } else {
            return
        }

        self.bulkFailedCount = nil
        self.readHereIds.formUnion(targets.map(\.id))
        await self.bulkSetLocally(true, targets: targets, repository: repository, orgId: orgId)

        guard await self.bulkSessionStillMatches(orgId: orgId, sessionRepository: sessionRepository)
        else { return }

        let accepted = await self.bulkServerPatch(targets: targets, factory: factory, orgId: orgId)
        let failed = targets.filter { accepted.contains($0.id) == false }
        guard failed.isEmpty == false else { return }
        self.readHereIds.subtract(failed.map(\.id))
        await self.bulkSetLocally(false, targets: failed, repository: repository, orgId: orgId)
        self.bulkFailedCount = failed.count
    }

    /// Marks what the list shows, or of that only `ids` when some are
    /// selected. Messages outside the filter tab or the search stay as they
    /// are.
    func bulkMarkAsRead(ids: Set<String> = []) async {
        await self.bulkMarkAsRead(self.visibleMessages(ids: ids))
    }

    /// Whether ``bulkMarkAsRead(ids:)`` would change a message.
    func canMarkAsRead(ids: Set<String>) -> Bool {
        self.bulkTargets(self.visibleMessages(ids: ids)).isEmpty == false
    }

    // MARK: - Sub-steps

    private func visibleMessages(ids: Set<String>) -> [Message] {
        self.visibleMessages.filter { ids.isEmpty || ids.contains($0.id) }
    }

    /// Selects the subset that actually needs a PATCH: skip already-read
    /// items + skip own sent messages (server would 403). Delegates to the
    /// shared pure-domain selector so the rule stays testable in
    /// StudIpCore.
    private func bulkTargets(_ messages: [Message]) -> [Message] {
        MessageBulkSelector.targetsForBulkMarkAsRead(
            messages: messages,
            currentUserId: self.currentUserId
        )
    }

    /// Step 1 – local optimistic flip + UI mirror. Also takes the flip back
    /// for messages the server refused.
    private func bulkSetLocally(
        _ isRead: Bool,
        targets: [Message],
        repository: any MessageRepository,
        orgId: String
    ) async {
        for msg in targets {
            do {
                try await repository.setRead(isRead, forId: msg.id, orgId: msg.orgId)
            } catch {
                Self.bulkLogger.error(
                    "Local bulk setRead failed for \(msg.id, privacy: .private(mask: .hash)): \(error.localizedDescription, privacy: .public)"
                )
            }
        }
        if case let .loaded(items) = self.viewState {
            let targetIds = Set(targets.map(\.id))
            let updated = items.map { item in
                targetIds.contains(item.id) && item.orgId == orgId
                    ? item.withIsRead(isRead)
                    : item
            }
            self.viewState = .loaded(updated)
        }
    }

    /// Step 2 – verify session still belongs to the same org. Mid-flight
    /// org switch aborts the PATCH leg (local state remains; the
    /// new-org load re-syncs the right tenant).
    private func bulkSessionStillMatches(
        orgId: String,
        sessionRepository: any SessionStateRepository
    ) async -> Bool {
        guard let session = try? await sessionRepository.loadCurrentSession(),
              session.orgId == orgId
        else {
            Self.bulkLogger.warning("Bulk mark-as-read: org switch – skipping PATCH phase")
            return false
        }
        _ = session
        return true
    }

    /// Step 3 – server PATCH leg with concurrency limit 4. Returns the ids
    /// the server accepted.
    private func bulkServerPatch(
        targets: [Message],
        factory: JsonApiClientFactory,
        orgId: String
    ) async -> Set<String> {
        let showProgress = targets.count >= Self.bulkProgressThreshold
        if showProgress {
            self.bulkProgress = BulkProgress(completed: 0, total: targets.count)
        }
        defer { self.bulkProgress = nil }

        let client: JsonApiClient
        do {
            client = try await factory.make(forOrgId: orgId)
        } catch {
            Self.bulkLogger.error(
                "Bulk mark-as-read: client factory failed: \(error.localizedDescription, privacy: .public)"
            )
            return []
        }

        // The PATCH leg runs OFF the main actor – `JsonApiClient` is an
        // `actor`, so up to N tasks really execute in parallel; the
        // main-actor `self` only hops in once per finish to advance the
        // progress counter. Without this off-actor detour all four
        // "parallel" tasks would serialize on `@MainActor`.
        return await withTaskGroup(of: (id: String, isAccepted: Bool).self) { group in
            let concurrencyLimit = 4
            var pending = targets.makeIterator()
            var inFlight = 0
            var completed = 0
            var accepted: Set<String> = []

            // Seed up to N parallel tasks.
            for _ in 0 ..< concurrencyLimit {
                guard let next = pending.next() else { break }
                let id = next.id
                group.addTask {
                    await (id, Self.patchIsRead(client: client, messageId: id))
                }
                inFlight += 1
            }

            // As each finishes, queue the next one.
            while inFlight > 0 {
                if let result = await group.next(), result.isAccepted { accepted.insert(result.id) }
                inFlight -= 1
                completed += 1
                if showProgress {
                    self.bulkProgress = BulkProgress(completed: completed, total: targets.count)
                }
                if let next = pending.next() {
                    let id = next.id
                    group.addTask {
                        await (id, Self.patchIsRead(client: client, messageId: id))
                    }
                    inFlight += 1
                }
            }
            return accepted
        }
    }

    /// Off-main static helper so `addTask` in the bulk loop doesn't
    /// inherit the `@MainActor` isolation of the view model. The
    /// `JsonApiClient` actor handles its own request serialization.
    private static func patchIsRead(client: JsonApiClient, messageId: String) async -> Bool {
        do {
            _ = try await client.patch(
                MessageResource.self,
                id: messageId,
                type: "messages",
                fields: ["is-read": .boolean(true)],
                at: "messages/\(messageId)"
            )
            return true
        } catch {
            self.bulkLogger.error(
                "Bulk PATCH messages/\(messageId, privacy: .private(mask: .hash)) failed: \(error.localizedDescription, privacy: .public)"
            )
            return false
        }
    }

    // MARK: - Logging

    private static let bulkLogger = Logger(
        subsystem: "de.studapp2.open",
        category: "messages.viewmodel.bulk"
    )
}
