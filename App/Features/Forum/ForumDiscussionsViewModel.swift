//
//  ForumDiscussionsViewModel.swift
//  App / Features / Forum
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  State holder for a course's forum discussions, shown as one flat
//  Discourse-style list.
//
//  Load path mirrors the announcements list: read the org from the session,
//  show the cache at once, then sync. The forum read routes need an
//  authenticated session on the server; a stock 6.2 / 6.3 install answers
//  403 there, and Stud.IP before 6.1 has no such route (404). Either answer
//  switches to the web fallback, also over a cached list: whoever lost
//  access does not keep reading the old copy.
//
//  People the user hid stay out: discussions they opened, and their
//  postings in the counts as far as those postings are stored here.
//
//  Sorting and the unread filter are applied on the already-synced set so
//  switching them never triggers a network round-trip. The server pre-sorts
//  sticky-first; both sort modes keep sticky threads on top.
//
//  `@Observable` (iOS 17), `@MainActor`.
//

import Foundation
import Observation
import OSLog
import StudIpCore
import StudIpPlatform

/// How the discussion list is ordered.
enum ForumDiscussionSort: String, CaseIterable, Identifiable {
    /// Most recent activity first (default, matches the server).
    case activity
    /// Newest thread first (by creation date).
    case created

    var id: String {
        self.rawValue
    }
}

/// State of the forum discussion list.
enum ForumDiscussionsViewState: Equatable {
    case loading
    case loaded([ForumDiscussion])
    case error(String)
    /// The API does not offer this forum (403, 404): offer the web forum.
    case webFallback
}

/// Why the list shows nothing.
enum ForumListEmptyReason: Equatable {
    /// Nobody has opened a discussion yet.
    case noDiscussions
    /// The search matches nothing.
    case noMatch
    /// Everything is read while "unread only" is on.
    case allRead
    /// Only people the user hid opened discussions.
    case onlyHidden
}

/// View model for ``ForumDiscussionsView``.
@Observable
@MainActor
final class ForumDiscussionsViewModel {
    // MARK: - State

    var viewState: ForumDiscussionsViewState = .loading
    var searchText: String = ""
    var sort: ForumDiscussionSort = .activity
    var onlyUnread: Bool = false

    /// The course the forum belongs to.
    let courseId: String

    // MARK: - Dependencies (optional – preview init omits them)

    private let repository: (any ForumDiscussionRepository)?
    private let postingRepository: (any ForumPostingRepository)?
    private let syncService: ForumSyncService?
    private let sessionRepository: (any SessionStateRepository)?

    private var cachedOrgId: String?
    private var currentUserId: String?
    /// People the user hid in this org.
    private var hiddenUserIds: Set<String> = []
    /// Stored postings by hidden people, per discussion.
    private var hiddenPostingCounts: [String: Int] = [:]

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "feat.forum"
    )

    // MARK: - Inits

    /// Production init with dependency injection.
    init(
        courseId: String,
        repository: any ForumDiscussionRepository,
        postingRepository: any ForumPostingRepository,
        syncService: ForumSyncService,
        sessionStateRepository: any SessionStateRepository
    ) {
        self.courseId = courseId
        self.repository = repository
        self.postingRepository = postingRepository
        self.syncService = syncService
        self.sessionRepository = sessionStateRepository
    }

    /// Preview init for previews. `load` is a no-op.
    init(
        courseId: String = "preview",
        initialState: ForumDiscussionsViewState = .loading
    ) {
        self.courseId = courseId
        self.viewState = initialState
        self.repository = nil
        self.postingRepository = nil
        self.syncService = nil
        self.sessionRepository = nil
    }

    // MARK: - Load

    /// Cache-first load, then a best-effort sync. A forum the API does not
    /// offer switches to the web fallback.
    func load() async {
        guard let repository, let syncService, let sessionRepository else { return }

        if case .loaded = self.viewState {} else {
            self.viewState = .loading
        }

        guard let orgId = await self.currentOrgId(sessionRepository) else { return }
        self.cachedOrgId = orgId
        if self.currentUserId == nil {
            self.currentUserId = try? await syncService.currentUserId(orgId: orgId)
        }
        await self.applyHiddenPeople()

        if let cached = try? await repository.all(forCourseId: self.courseId, orgId: orgId), !cached.isEmpty {
            self.viewState = .loaded(cached)
        }

        await self.sync(orgId: orgId, syncService: syncService, repository: repository)
    }

    /// The signed-in org; without one it shows the reason and returns `nil`.
    private func currentOrgId(_ sessionRepository: any SessionStateRepository) async -> String? {
        do {
            if let session = try await sessionRepository.loadCurrentSession() { return session.orgId }
            self.viewState = .error("feat.forum.error.no_session")
        } catch {
            Self.logger.error("loadCurrentSession failed: \(error.localizedDescription, privacy: .public)")
            self.viewState = .error("feat.forum.error.network")
        }
        return nil
    }

    /// Fetches the current state and shows it; a failure keeps what is
    /// already on screen, unless the forum is no longer available.
    private func sync(
        orgId: String,
        syncService: ForumSyncService,
        repository: any ForumDiscussionRepository
    ) async {
        do {
            try await syncService.syncDiscussions(courseId: self.courseId, orgId: orgId)
            let synced = try await repository.all(forCourseId: self.courseId, orgId: orgId)
            await self.applyHiddenPeople()
            self.viewState = .loaded(synced)
        } catch {
            Self.logger.error("Forum discussions sync failed: \(error.localizedDescription, privacy: .public)")
            if (error as? JsonApiError)?.isForumUnavailable == true {
                self.viewState = .webFallback
                return
            }
            if case .loaded = self.viewState { return }
            self.viewState = .error("feat.forum.error.network")
        }
    }

    // MARK: - Hidden people

    /// Reads who is hidden and how many of their postings are stored. Runs
    /// with every load and whenever the list of hidden people changes.
    func applyHiddenPeople() async {
        guard let orgId = self.cachedOrgId else { return }
        self.hiddenUserIds = HiddenAuthorsStore.hiddenIds(forOrgId: orgId)
        guard self.hiddenUserIds.isEmpty == false, let postingRepository else {
            self.hiddenPostingCounts = [:]
            return
        }
        let postings = await (try? postingRepository.all(forOrgId: orgId)) ?? []
        self.hiddenPostingCounts = postings.reduce(into: [:]) { counts, posting in
            guard posting.isWritten(byAnyOf: self.hiddenUserIds, currentUserId: self.currentUserId) else { return }
            counts[posting.discussionId, default: 0] += 1
        }
    }

    private func isHidden(_ discussion: ForumDiscussion) -> Bool {
        guard let authorId = discussion.author?.id, authorId != self.currentUserId else { return false }
        return self.hiddenUserIds.contains(authorId)
    }

    /// The posting count without the stored postings of hidden people.
    func postingsCount(of discussion: ForumDiscussion) -> Int {
        max(0, discussion.postingsCount - (self.hiddenPostingCounts[discussion.id] ?? 0))
    }

    /// The server's unread count, never above ``postingsCount(of:)``.
    func unreadCount(of discussion: ForumDiscussion) -> Int {
        min(discussion.unreadPostingsCount, self.postingsCount(of: discussion))
    }

    // MARK: - Derived list

    /// The discussions after search, unread filter and the chosen sort, with
    /// sticky threads kept on top in either sort.
    var visibleDiscussions: [ForumDiscussion] {
        guard case let .loaded(items) = self.viewState else { return [] }
        var result = items.filter { self.isHidden($0) == false }
        let needle = self.searchTerm
        if needle.isEmpty == false {
            result = result.filter { discussion in
                discussion.title.localizedStandardContains(needle)
                    || discussion.author?.name.localizedStandardContains(needle) == true
            }
        }
        if self.onlyUnread {
            result = result.filter { self.unreadCount(of: $0) > 0 }
        }
        return result.sorted(by: Self.ordering(self.sort))
    }

    /// Why ``visibleDiscussions`` is empty.
    var emptyReason: ForumListEmptyReason {
        guard case let .loaded(items) = self.viewState, items.isEmpty == false else { return .noDiscussions }
        if items.allSatisfy(self.isHidden) { return .onlyHidden }
        return self.searchTerm.isEmpty ? .allRead : .noMatch
    }

    private var searchTerm: String {
        self.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func ordering(_ sort: ForumDiscussionSort) -> (ForumDiscussion, ForumDiscussion) -> Bool {
        { lhs, rhs in
            if lhs.isSticky != rhs.isSticky { return lhs.isSticky }
            switch sort {
            case .activity:
                return lhs.sortDate > rhs.sortDate
            case .created:
                return lhs.mkdate > rhs.mkdate
            }
        }
    }
}
