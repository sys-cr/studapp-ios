//
//  ForumOverviewViewModel.swift
//  StudApp
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The discussions of all current courses in one list, newest activity
//  first: the stored ones at once, then the server's. Stud.IP has no route
//  across courses, so each course is asked, a few at a time.
//
//  A course whose forum the API does not offer is counted, not listed; the
//  forum tile of that course leads to the web forum. People the user hid
//  stay out as in a single course's list.
//

import Foundation
import Observation
import StudIpCore

/// Which discussions the overview shows.
enum ForumOverviewScope: String, CaseIterable, Identifiable {
    case all
    /// Discussions the person wrote in.
    case mine
    /// Discussions the person subscribed to in Stud.IP, directly or with their topic.
    case subscribed

    var id: String {
        self.rawValue
    }
}

/// State of the overview.
enum ForumOverviewViewState: Equatable {
    case loading
    case loaded
    /// No course serves its forum to the app.
    case webOnly
    case error
}

/// Why the overview lists nothing.
enum ForumOverviewEmptyReason: Equatable {
    case noDiscussions, nothingMine, nothingSubscribed, noMatch, allRead, onlyHidden
}

/// A course the overview spans.
struct ForumOverviewCourse: Hashable, Identifiable {
    let id: String
    let title: String
}

/// Where the overview reads from.
struct ForumOverviewSource {
    /// The signed-in organisation, `nil` without a session.
    var orgId: @MainActor () async -> String?
    /// The current semester's courses and every study group.
    var courses: @MainActor (_ orgId: String) async -> [ForumOverviewCourse]
    /// The person's own id, `nil` while it cannot be read.
    var ownUserId: @MainActor (_ orgId: String) async -> String?
    /// Asks the server for one course; throws like ``ForumSyncService``.
    var sync: @Sendable (_ courseId: String, _ orgId: String) async throws -> Void
    let discussions: any ForumDiscussionRepository
    let postings: any ForumPostingRepository
}

/// View model for ``ForumOverviewView``.
@Observable
@MainActor
final class ForumOverviewViewModel {
    private enum Answer {
        case synced, webOnly, failed
    }

    private(set) var viewState: ForumOverviewViewState = .loading
    var searchText = ""
    var scope: ForumOverviewScope = .all
    var onlyUnread = false

    /// Some course did not answer; its discussions are what was stored before.
    private(set) var isStale = false
    /// How many courses do not serve their forum to the app.
    private(set) var webOnlyCount = 0

    private let source: ForumOverviewSource?
    private var discussions: [ForumDiscussion]
    private var titles: [String: String]
    private var answers: [String: Answer] = [:]
    private var orgId: String?
    private var ownUserId: String?
    private var hiddenUserIds: Set<String> = []
    private var hiddenPostingCounts: [String: Int] = [:]
    /// When every course answered last.
    private var completedAt: Date?
    /// Course of the discussion opened last: reading it moved its counts.
    private var openedCourseId: String?

    /// Enough to be quick with a full timetable, few enough not to trip a
    /// site's request limit.
    private static let coursesAtOnce = 4

    /// How long the home widget goes by the last answers.
    private static let widgetFreshness: TimeInterval = 5 * 60

    init(source: ForumOverviewSource) {
        self.source = source
        self.discussions = []
        self.titles = [:]
    }

    /// For previews and reference images; `load` is a no-op.
    init(
        state: ForumOverviewViewState,
        discussions: [ForumDiscussion] = [],
        titles: [String: String] = [:],
        webOnlyCount: Int = 0
    ) {
        self.source = nil
        self.viewState = state
        self.discussions = discussions
        self.titles = titles
        self.webOnlyCount = webOnlyCount
    }

    // MARK: - Load

    /// Runs whenever the page appears: every course the first time, and only
    /// the course of the opened discussion when coming back from it.
    func appear() async {
        let opened = self.openedCourseId
        self.openedCourseId = nil
        if let opened, self.answers.isEmpty == false {
            await self.load { $0.id == opened }
        } else {
            await self.load()
        }
    }

    /// Runs whenever the home widget appears. The home tab comes and goes far
    /// more often than the page, so within a few minutes only what is stored
    /// is read again; that includes what the forum pages fetched meanwhile.
    func appearAsWidget(now: Date = Date()) async {
        let isFresh = self.completedAt.map { now.timeIntervalSince($0) < Self.widgetFreshness } ?? false
        if isFresh, self.openedCourseId == nil {
            await self.readStore()
        } else {
            await self.appear()
        }
    }

    /// Notes that `discussion` is being opened.
    func willOpen(_ discussion: ForumDiscussion) {
        self.openedCourseId = discussion.courseId
    }

    /// Asks every course again.
    func load() async {
        await self.load { _ in true }
    }

    private func load(where isAsked: (ForumOverviewCourse) -> Bool) async {
        let startedAt = Date()
        guard let source else { return }
        guard let orgId = await source.orgId() else {
            self.viewState = .error
            return
        }
        self.orgId = orgId
        let courses = await source.courses(orgId)
        self.titles = Dictionary(courses.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        await self.readStore()
        if self.discussions.isEmpty == false { self.viewState = .loaded }

        if self.ownUserId == nil { self.ownUserId = await source.ownUserId(orgId) }
        let fresh = await Self.ask(courses.filter(isAsked).map(\.id), orgId: orgId, sync: source.sync)
        // Leaving the page stops the requests; that says nothing about the forums.
        guard Task.isCancelled == false else { return }
        self.answers = self.answers.merging(fresh) { _, new in new }.filter { self.titles[$0.key] != nil }
        await self.readStore()
        self.showAnswers()
        let askedAll = courses.isEmpty == false && courses.allSatisfy(isAsked)
        if askedAll, self.isStale == false { self.completedAt = startedAt }
    }

    private static func ask(
        _ courseIds: [String],
        orgId: String,
        sync: @escaping @Sendable (String, String) async throws -> Void
    ) async -> [String: Answer] {
        await withTaskGroup(of: (String, Answer).self) { group in
            var waiting = courseIds[...]
            func addNext() {
                guard let id = waiting.popFirst() else { return }
                group.addTask { await (id, Self.answer(courseId: id, orgId: orgId, sync: sync)) }
            }
            for _ in 0 ..< Self.coursesAtOnce {
                addNext()
            }
            var answers: [String: Answer] = [:]
            for await (id, answer) in group {
                answers[id] = answer
                addNext()
            }
            return answers
        }
    }

    private nonisolated static func answer(
        courseId: String,
        orgId: String,
        sync: @Sendable (String, String) async throws -> Void
    ) async -> Answer {
        do {
            try await sync(courseId, orgId)
            return .synced
        } catch {
            return (error as? JsonApiError)?.isForumUnavailable == true ? .webOnly : .failed
        }
    }

    private func showAnswers() {
        self.webOnlyCount = self.answers.values.count { $0 == .webOnly }
        self.isStale = self.answers.values.contains(.failed)
        if self.discussions.isEmpty == false {
            self.viewState = .loaded
        } else if self.isStale {
            self.viewState = .error
        } else {
            let isWebOnly = self.webOnlyCount > 0 && self.webOnlyCount == self.answers.count
            self.viewState = isWebOnly ? .webOnly : .loaded
        }
    }

    private func readStore() async {
        guard let source, let orgId else { return }
        let stored = await (try? source.discussions.all(forOrgId: orgId)) ?? []
        self.discussions = stored.filter { self.titles[$0.courseId] != nil }
        await self.applyHiddenPeople()
    }

    /// Reads who is hidden and how many of their postings are stored.
    func applyHiddenPeople() async {
        guard let source, let orgId else { return }
        self.hiddenUserIds = HiddenAuthorsStore.hiddenIds(forOrgId: orgId)
        guard self.hiddenUserIds.isEmpty == false else {
            self.hiddenPostingCounts = [:]
            return
        }
        let postings = await (try? source.postings.all(forOrgId: orgId)) ?? []
        self.hiddenPostingCounts = postings.reduce(into: [:]) { counts, posting in
            guard posting.isWritten(byAnyOf: self.hiddenUserIds, currentUserId: self.ownUserId) else { return }
            counts[posting.discussionId, default: 0] += 1
        }
    }

    // MARK: - List

    /// The title of the discussion's course.
    func courseTitle(of discussion: ForumDiscussion) -> String? {
        self.titles[discussion.courseId]
    }

    /// The posting count without the stored postings of hidden people.
    func postingsCount(of discussion: ForumDiscussion) -> Int {
        max(0, discussion.postingsCount - (self.hiddenPostingCounts[discussion.id] ?? 0))
    }

    /// The server's unread count, never above ``postingsCount(of:)``.
    func unreadCount(of discussion: ForumDiscussion) -> Int {
        min(discussion.unreadPostingsCount, self.postingsCount(of: discussion))
    }

    /// The discussions after scope, search and unread filter, newest activity first.
    var visibleDiscussions: [ForumDiscussion] {
        self.found
            .filter { self.onlyUnread == false || self.unreadCount(of: $0) > 0 }
            .sorted { $0.sortDate > $1.sortDate }
    }

    /// Why ``visibleDiscussions`` is empty.
    var emptyReason: ForumOverviewEmptyReason {
        if self.discussions.isEmpty { return .noDiscussions }
        if self.discussions.allSatisfy(self.isHidden) { return .onlyHidden }
        if self.scoped.isEmpty { return self.scope == .mine ? .nothingMine : .nothingSubscribed }
        return self.found.isEmpty ? .noMatch : .allRead
    }

    private var scoped: [ForumDiscussion] {
        self.discussions.filter { discussion in
            guard self.isHidden(discussion) == false else { return false }
            return switch self.scope {
            case .all: true
            case .mine: discussion.isMine
            case .subscribed: discussion.isSubscribed
            }
        }
    }

    private var found: [ForumDiscussion] {
        let needle = self.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard needle.isEmpty == false else { return self.scoped }
        return self.scoped.filter { discussion in
            [discussion.title, discussion.author?.name, self.courseTitle(of: discussion)]
                .contains { $0?.localizedStandardContains(needle) == true }
        }
    }

    private func isHidden(_ discussion: ForumDiscussion) -> Bool {
        guard let authorId = discussion.author?.id, authorId != self.ownUserId else { return false }
        return self.hiddenUserIds.contains(authorId)
    }
}

extension ForumOverviewSource {
    /// The app's stores and the signed-in site.
    @MainActor
    init(dependencies: AppDependencies) {
        let sessions = dependencies.sessionStateRepository
        let courses = dependencies.courseRepository
        let semesters = dependencies.semesterRepository
        let service = dependencies.forumSyncService
        self.init(
            orgId: { await (try? sessions.loadCurrentSession())?.orgId },
            courses: { orgId in
                let known = await (try? semesters.all(forOrgId: orgId)) ?? []
                let current = SemesterSelector.currentSemester(in: known, now: Date())
                var ofSemester: [Course] = []
                if let current {
                    ofSemester = await (try? courses.forSemester(current.id, orgId: orgId)) ?? []
                }
                let ids = Set(ofSemester.map(\.id))
                let groups = await (try? courses.all(forOrgId: orgId)) ?? []
                return (ofSemester + groups.filter { $0.isStudyGroup && ids.contains($0.id) == false })
                    .map { ForumOverviewCourse(id: $0.id, title: $0.displayTitle) }
            },
            ownUserId: { orgId in try? await service.currentUserId(orgId: orgId) },
            sync: { courseId, orgId in try await service.syncMarkedDiscussions(courseId: courseId, orgId: orgId) },
            discussions: dependencies.forumDiscussionRepository,
            postings: dependencies.forumPostingRepository
        )
    }
}
