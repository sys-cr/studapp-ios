//
// BlubberListViewModel.swift
// App / Features / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Conversation list: reads the local channels, groups them by kind, adds
// the local unread count, and keeps the list fresh with a full sync on
// open and deltas while visible.
//

import Foundation
import Observation
import StudIpCore
import StudIpUI

@Observable
@MainActor
final class BlubberListViewModel {
    struct Item: Identifiable, Hashable {
        let thread: BlubberThread
        let unreadCount: Int
        let previewText: String?
        /// User-assigned course colour group (1–8), `nil` for non-course channels or unset.
        let courseColorGroup: Int?
        var id: String {
            self.thread.id
        }
    }

    struct Section: Identifiable, Hashable {
        let contextType: BlubberContextType
        let items: [Item]
        var id: BlubberContextType {
            self.contextType
        }
    }

    enum State: Equatable {
        case loading
        case loaded([Section])
        case error
    }

    private(set) var state: State = .loading
    /// Search term for the conversation list.
    var searchText = ""
    /// Server hits while searching; `nil` when not searching.
    private(set) var searchResults: [Item]?
    /// The last search got no answer.
    private(set) var searchFailed = false

    private let orgId: String
    private let currentUserId: String
    private let intervals: BlubberPollIntervals
    private let syncService: BlubberSyncService
    private let threadRepository: any BlubberThreadRepository
    private let commentRepository: any BlubberCommentRepository
    private let courseRepository: any CourseRepository
    private var pollTask: Task<Void, Never>?
    private var consecutiveFailures = 0
    /// Whether the list is the visible surface; polling only runs while it is.
    private var isVisible = false

    init(orgId: String, currentUserId: String, pollIntervals: BlubberPollIntervals, dependencies: AppDependencies) {
        self.orgId = orgId
        self.currentUserId = currentUserId
        self.intervals = pollIntervals
        self.syncService = dependencies.blubberSyncService
        self.threadRepository = dependencies.blubberThreadRepository
        self.commentRepository = dependencies.blubberCommentRepository
        self.courseRepository = dependencies.courseRepository
    }

    var isPolling: Bool {
        self.pollTask != nil
    }

    /// Shows the cache, runs a full sync and starts polling.
    func start() async {
        self.isVisible = true
        await self.load()
        await self.sync(full: true)
        self.startPolling()
    }

    /// Re-reads the local store and polls again – used when a channel
    /// closes and the list becomes the visible surface again.
    func resume() async {
        self.isVisible = true
        await self.load()
        self.startPolling()
    }

    /// Stops polling; the cache stays.
    func stop() {
        self.isVisible = false
        self.pollTask?.cancel()
        self.pollTask = nil
    }

    /// Pull-to-refresh: a full sync including deletions.
    func refresh() async {
        await self.sync(full: true)
    }

    /// Searches channels on the server (text of threads and messages).
    func search() async {
        let term = self.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term.count >= 3 else {
            self.clearResults()
            return
        }
        try? await Task.sleep(for: .milliseconds(300))
        guard Task.isCancelled == false else { return }
        let threads = try? await self.syncService.searchThreads(orgId: self.orgId, query: term)
        let colorGroups = await self.courseColorGroups()
        guard Task.isCancelled == false else { return }
        self.searchFailed = threads == nil
        self.searchResults = threads?.map { thread in
            Item(
                thread: thread,
                unreadCount: 0,
                previewText: nil,
                courseColorGroup: thread.contextType == .course ? thread.contextId.flatMap { colorGroups[$0] } : nil
            )
        }
    }

    func clearSearch() {
        self.searchText = ""
        self.clearResults()
    }

    private func clearResults() {
        self.searchResults = nil
        self.searchFailed = false
    }

    private func sync(full: Bool) async {
        let outcome = await self.syncService.syncList(orgId: self.orgId, full: full)
        if case .failed = outcome {
            self.consecutiveFailures += 1
            if case .loaded = self.state { return }
            self.state = .error
            return
        }
        self.consecutiveFailures = 0
        await self.load()
    }

    private func load() async {
        guard let threads = try? await self.threadRepository.all(forOrgId: self.orgId) else {
            self.state = .error
            return
        }
        let colorGroups = await self.courseColorGroups()
        let hiddenAuthorIds = HiddenAuthorsStore.hiddenIds(forOrgId: self.orgId)
            .subtracting([self.currentUserId])
        var items: [Item] = []
        for thread in threads {
            let unread = await self.syncService.unreadCount(
                threadId: thread.id,
                orgId: self.orgId,
                currentUserId: self.currentUserId,
                hiddenAuthorIds: hiddenAuthorIds
            )
            let preview = await self.newestVisibleComment(threadId: thread.id, hiddenAuthorIds: hiddenAuthorIds)
            let colorGroup = thread.contextType == .course ? thread.contextId.flatMap { colorGroups[$0] } : nil
            items.append(Item(
                thread: thread, unreadCount: unread, previewText: preview?.bodyPlain, courseColorGroup: colorGroup
            ))
        }
        let sections = BlubberContextType.listOrder.compactMap { type -> Section? in
            let matching = Self.ordered(items.filter { $0.thread.contextType == type })
            return matching.isEmpty ? nil : Section(contextType: type, items: matching)
        }
        self.state = .loaded(sections)
    }

    /// The newest stored comment not written by a hidden person. Reads
    /// only the last comment while nobody is hidden.
    private func newestVisibleComment(threadId: String, hiddenAuthorIds: Set<String>) async -> BlubberComment? {
        if hiddenAuthorIds.isEmpty {
            let newest = try? await self.commentRepository.window(
                threadId: threadId, orgId: self.orgId, before: nil, limit: 1
            )
            return newest?.last
        }
        let comments = await (try? self.commentRepository.all(threadId: threadId, orgId: self.orgId)) ?? []
        return comments.last { comment in
            guard let authorId = comment.authorId else { return true }
            return hiddenAuthorIds.contains(authorId) == false
        }
    }

    /// The global stream leads its section; everything else keeps the
    /// repository order (newest activity first).
    private static func ordered(_ items: [Item]) -> [Item] {
        items.sorted { lhs, rhs in
            if lhs.id == BlubberThread.globalStreamId { return true }
            if rhs.id == BlubberThread.globalStreamId { return false }
            return (lhs.thread.latestActivity ?? .distantPast) > (rhs.thread.latestActivity ?? .distantPast)
        }
    }

    /// Course ID → Stud.IP colour group, for courses whose group is known.
    private func courseColorGroups() async -> [String: Int] {
        let courses = await (try? self.courseRepository.all(forOrgId: self.orgId)) ?? []
        return courses.reduce(into: [:]) { result, course in
            if let group = course.colorGroup { result[course.id] = group }
        }
    }

    /// No-op once the list was left while a sync was still running.
    private func startPolling() {
        self.pollTask?.cancel()
        self.pollTask = nil
        guard self.isVisible else { return }
        self.pollTask = Task { [weak self] in
            while Task.isCancelled == false {
                guard let self else { return }
                let delay = BlubberPollBackoff.delay(
                    base: self.intervals.list,
                    consecutiveFailures: self.consecutiveFailures,
                    jitter: Double.random(in: 0 ... 1),
                    maxDelay: self.intervals.maxBackoff
                )
                try? await Task.sleep(for: .seconds(delay))
                guard Task.isCancelled == false else { return }
                // The next round asks again; a failed one is no news.
                await ServerProblemHold.silently { await self.sync(full: false) }
            }
        }
    }
}
