//
//  CourseDetailViewModel.swift
//  App / Features / Courses
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  State holder for the course detail view.
//
//  Load path (cache-then-sync, analogous to ``EventsViewModel``/``CoursesViewModel``):
//    1. Active org from ``SessionStateRepository``
//    2. Course from ``CourseRepository`` (local cache) – cache hit:
//       display immediately
//    3. Cache miss: fetch `GET /courses/{id}` via the ``JsonApiClient``,
//       persist, then display.
//    4. Semester analogously: cache first, otherwise `GET /semesters/{id}`.
//    5. Widget side-loads (parallel, best-effort): upcoming events
//       (`/courses/{id}/events`) + top-level folders (`/courses/{id}/folders`).
//       Errors here do not block the detail display – the widgets just
//       show their empty state.
//
//  A single-flight tracker guards against parallel loads.
//

import Foundation
import Observation
import OSLog
import StudIpCore
import StudIpPlatform

/// State of the course detail view.
enum CourseDetailViewState: Equatable {
    case loading
    case loaded(Course, Semester?)
    case notFound
    case error(String)
}

/// View model for ``CourseDetailView``.
@Observable
@MainActor
final class CourseDetailViewModel {
    var viewState: CourseDetailViewState = .loading

    /// Next events of the course (sorted by `start ascending`, only
    /// from now, at most three). The first leads under the course head,
    /// the others preview the schedule plan. Empty if no sync has run
    /// or the course has no upcoming events.
    var upcomingEvents: [Event] = []

    /// Top-level folders of the course (sorted alphabetically). The
    /// user loads subfolders + files by drill-down.
    var rootFolders: [Folder] = []

    /// Teaching staff of this course, split by role so the card can show
    /// "Dozent:innen" and "Tutor:innen" sub-sections. Loaded best-effort;
    /// both empty renders a discreet "no lecturers on record" state.
    var dozenten: [UserSummary] = []
    var tutoren: [UserSummary] = []

    /// `true` when the current user is dozent or tutor of THIS course –
    /// gates lecturer-only affordances (e.g. "create announcement").
    /// Resolved best-effort alongside the widgets; defaults to `false`.
    var isLecturer = false

    /// Participants without the teaching staff, for the course's lecturers
    /// only; `nil` until known.
    var participantCount: Int?

    /// Announcements (Stud.IP `news`) of this course, newest first.
    /// Loaded best-effort alongside the other data; the detail shows the
    /// count on its tile, the announcements page lists them all.
    var announcements: [Announcement] = []

    /// Web root of the active org's local Stud.IP (`<scheme>://<host>/`).
    /// Resolved from the session's cached org snapshot during `performLoad`
    /// via `Organization/studIpWebRoot` (dedicated `studIpWebUrl`, falling
    /// back to `webHomeUrl` for older org records). Drives the "Open in
    /// Stud.IP web" deeplink button on the Tools card – `nil` keeps the button
    /// hidden so we never point at a broken URL.
    var studIpWebUrl: URL?

    /// Version the institution's Stud.IP announced; decides which forum the
    /// course has. `nil` until the session was read.
    var studipVersion: String?

    /// Whether the institution announced announcements and files. A card
    /// for something the site does not offer is not part of the course
    /// page, and not of the sheet that arranges it either. Both default to
    /// `true` for an org record without a feature list, which is what the
    /// page did before it asked.
    var hasAnnouncements = true

    /// Whether the institution announced the file area. See ``hasAnnouncements``.
    var hasFiles = true

    /// Whether the institution offers the chat at all. The page is handed
    /// a chat card for every course, and that card renders nothing until
    /// it finds a channel, so whether the card belongs in the arrangement
    /// is the institution's answer, not the card's.
    var hasBlubber = false

    /// JSON:API resource ID of the course.
    let courseId: String

    private let courseRepository: (any CourseRepository)?
    private let semesterRepository: (any SemesterRepository)?
    private let eventRepository: (any EventRepository)?
    private let eventSyncService: EventSyncService?
    private let folderRepository: (any FolderRepository)?
    private let factory: JsonApiClientFactory?
    private let sessionRepository: (any SessionStateRepository)?
    private let announcementRepository: (any AnnouncementRepository)?
    private let announcementSyncService: AnnouncementSyncService?

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "feat.courses.detail"
    )

    /// Production init with dependency injection.
    init(
        courseId: String,
        courseRepository: any CourseRepository,
        semesterRepository: any SemesterRepository,
        eventRepository: any EventRepository,
        eventSyncService: EventSyncService,
        folderRepository: any FolderRepository,
        jsonApiClientFactory: JsonApiClientFactory,
        sessionStateRepository: any SessionStateRepository,
        announcementRepository: (any AnnouncementRepository)? = nil,
        announcementSyncService: AnnouncementSyncService? = nil
    ) {
        self.courseId = courseId
        self.courseRepository = courseRepository
        self.semesterRepository = semesterRepository
        self.eventRepository = eventRepository
        self.eventSyncService = eventSyncService
        self.folderRepository = folderRepository
        self.factory = jsonApiClientFactory
        self.sessionRepository = sessionStateRepository
        self.announcementRepository = announcementRepository
        self.announcementSyncService = announcementSyncService
    }

    /// Preview init. ``load()`` is a no-op.
    init(
        courseId: String,
        initialState: CourseDetailViewState,
        upcomingEvents: [Event] = [],
        rootFolders: [Folder] = [],
        dozenten: [UserSummary] = [],
        tutoren: [UserSummary] = [],
        announcements: [Announcement] = []
    ) {
        self.courseId = courseId
        self.viewState = initialState
        self.upcomingEvents = upcomingEvents
        self.rootFolders = rootFolders
        self.dozenten = dozenten
        self.tutoren = tutoren
        self.announcements = announcements
        self.courseRepository = nil
        self.semesterRepository = nil
        self.eventRepository = nil
        self.eventSyncService = nil
        self.folderRepository = nil
        self.factory = nil
        self.sessionRepository = nil
        self.announcementRepository = nil
        self.announcementSyncService = nil
    }

    // MARK: - Load path

    private var activeLoadTask: Task<Void, Never>?

    func load() async {
        if let activeLoadTask {
            await activeLoadTask.value
            return
        }
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performLoad()
        }
        activeLoadTask = task
        await task.value
        activeLoadTask = nil
    }

    /// Reloads the widget data (announcements, events, folders, teaching
    /// staff) **without** the full-screen loading state – keeps the current
    /// content visible. Drives pull-to-refresh and the auto-refresh after a
    /// lecturer posts an announcement so it appears immediately.
    func refresh() async {
        guard let sessionRepository,
              let session = try? await sessionRepository.loadCurrentSession() else { return }
        await self.loadWidgets(orgId: session.orgId)
    }

    private func performLoad() async {
        guard
            let courseRepository,
            let semesterRepository,
            let factory,
            let sessionRepository
        else {
            return
        }

        self.viewState = .loading

        let orgId: String
        do {
            guard let session = try await sessionRepository.loadCurrentSession() else {
                self.viewState = .error("feat.courses.detail.error.no_session")
                return
            }
            orgId = session.orgId
            // Cache the org's Stud.IP web root for the Tools-card
            // deeplink. `studIpWebRoot` prefers the dedicated
            // `studIpWebUrl` and falls back to `webHomeUrl` for older
            // org records. `decodeOrgSnapshot()` returns nil on
            // barely-configured dev orgs – in that case the
            // deeplink button stays hidden, which is the right
            // failure mode (don't link to a broken URL).
            let organization = session.decodeOrgSnapshot()
            self.studIpWebUrl = organization?.studIpWebRoot
            self.studipVersion = organization?.studipVersion
            // An org record without a feature list is an older one; it
            // keeps every card rather than losing them to a list it never
            // carried.
            if let organization, organization.features.isEmpty == false {
                self.hasAnnouncements = organization.hasFeature("announcements")
                self.hasFiles = organization.hasFeature("files")
            }
            self.hasBlubber = organization.map(BlubberCapability.isEnabled(for:)) ?? false
        } catch {
            Self.logger.error(
                "loadCurrentSession failed: \(error.localizedDescription, privacy: .public)"
            )
            self.viewState = .error("feat.courses.detail.error.network")
            return
        }

        // 1) Cache hit?
        if let cachedCourse = try? await courseRepository.find(id: courseId, orgId: orgId) {
            let semester = try? await loadSemester(
                for: cachedCourse,
                orgId: orgId,
                semesterRepository: semesterRepository
            )
            self.viewState = .loaded(cachedCourse, semester)
            await self.loadWidgets(orgId: orgId)
            return
        }

        // 2) Cache miss → server fetch.
        do {
            let course = try await fetchCourseFromApi(
                orgId: orgId,
                factory: factory,
                courseRepository: courseRepository
            )
            let semester = try? await resolveSemester(
                for: course,
                orgId: orgId,
                factory: factory,
                semesterRepository: semesterRepository
            )
            self.viewState = .loaded(course, semester)
            await self.loadWidgets(orgId: orgId)
        } catch is CancellationError {
            return
        } catch let error as JsonApiError where error.status == 404 || error.status == 403 {
            self.viewState = .notFound
        } catch {
            Self.logger.error(
                "course detail fetch failed: \(error.localizedDescription, privacy: .public)"
            )
            self.viewState = .error("feat.courses.detail.error.network")
        }
    }

    // MARK: - Widget loads

    /// Loads the data for the events + files widgets below the course
    /// detail. Errors of individual widgets do not block the others –
    /// in the worst case the user sees an empty widget slot instead of
    /// an error banner (the detail view remains usable even if the
    /// widgets fail to load).
    private func loadWidgets(orgId: String) async {
        async let eventsTask: Void = self.loadUpcomingEvents(orgId: orgId)
        async let foldersTask: Void = self.loadRootFolders(orgId: orgId)
        async let lecturersTask: Void = self.loadLecturers(orgId: orgId)
        async let announcementsTask: Void = self.loadRecentAnnouncements(orgId: orgId)
        async let roleTask: Void = self.loadLecturerRole(orgId: orgId)
        _ = await (eventsTask, foldersTask, lecturersTask, announcementsTask, roleTask)
        if self.isLecturer {
            await self.loadParticipantCount(orgId: orgId)
        }
    }

    /// Counts students and guests with one single-entry page each; the
    /// server reports the total in `meta.page.total`, so the roster itself
    /// is only loaded when the participant page opens.
    private func loadParticipantCount(orgId: String) async {
        guard let factory else { return }
        do {
            let client = try await factory.make(forOrgId: orgId)
            let path = "courses/\(self.courseId)/memberships"
            async let authors = client.fetch(
                CourseMembershipResource.self, at: path, filters: ["permission": "autor"], pageSize: 1
            )
            async let guests = client.fetch(
                CourseMembershipResource.self, at: path, filters: ["permission": "user"], pageSize: 1
            )
            let totals = try await [authors.pageTotal, guests.pageTotal]
            guard totals.allSatisfy({ $0 != nil }) else { return }
            self.participantCount = totals.compactMap(\.self).reduce(0, +)
        } catch {
            Self.logger.debug("participant count skipped: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Resolves whether the current user teaches this course (dozent or
    /// tutor) via `/users/{me}/course-memberships`; the membership id is
    /// `"<courseId>_<userId>"`. Best-effort – leaves `isLecturer` false on
    /// any error.
    private func loadLecturerRole(orgId: String) async {
        guard let factory else { return }
        do {
            let client = try await factory.make(forOrgId: orgId)
            let memberships = try await client.ownCourseMemberships()
            let teaches = memberships.contains { membership in
                guard let separator = membership.id.firstIndex(of: "_") else { return false }
                return String(membership.id[..<separator]) == self.courseId
                    && (membership.permission == "dozent" || membership.permission == "tutor")
            }
            if teaches { self.isLecturer = true }
        } catch {
            Self.logger.debug(
                "lecturer-role resolution skipped: \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    /// Loads the latest course-bound news (`/courses/{id}/news`).
    /// Mirrors the pattern of `loadUpcomingEvents`: cache-first read
    /// for instant render, then a server sync via the shared
    /// `AnnouncementSyncService` (idempotent per call), then a
    /// cache re-read for fresh data. Soft-fails – if the sync
    /// trips, the cache slice still feeds the card.
    private func loadRecentAnnouncements(orgId: String) async {
        guard let repo = self.announcementRepository else { return }
        if let cached = try? await repo.forSeminar(self.courseId, orgId: orgId) {
            self.announcements = Self.newestFirst(cached)
        }
        guard let sync = self.announcementSyncService else { return }
        do {
            try await sync.syncSingleCourse(seminarId: self.courseId, orgId: orgId)
            let fresh = try await repo.forSeminar(self.courseId, orgId: orgId)
            self.announcements = Self.newestFirst(fresh)
        } catch is CancellationError {
            return
        } catch {
            Self.logger.debug(
                "course announcements sync skipped: \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    /// Follows an edit or delete made from the announcement page; the
    /// cache already holds the change.
    func apply(_ change: AnnouncementChange) {
        self.announcements = Self.applying(change, to: self.announcements)
    }

    /// `nonisolated static` so tests drive the rule without a MainActor hop.
    nonisolated static func applying(_ change: AnnouncementChange, to list: [Announcement]) -> [Announcement] {
        switch change {
        case let .updated(saved):
            Self.newestFirst(list.map { $0.id == saved.id ? saved : $0 })
        case let .deleted(id):
            list.filter { $0.id != id }
        }
    }

    /// Shows a colour Stud.IP has just taken.
    func applyColorGroup(_ group: Int) {
        guard case let .loaded(course, semester) = self.viewState else { return }
        self.viewState = .loaded(course.withColorGroup(group), semester)
    }

    /// Newest announcement first. `nonisolated static` so tests can
    /// drive the rule without a MainActor hop.
    nonisolated static func newestFirst(_ announcements: [Announcement]) -> [Announcement] {
        announcements.sorted { $0.mkdate > $1.mkdate }
    }

    /// Loads the lecturer roster for the course.
    /// Pipeline:
    ///   1. `GET /courses/{id}/memberships?filter[permission]=dozent`
    ///      – server-side filter (verified against Stud.IP 6.2:
    ///      `JsonApi/Routes/Courses/CoursesMembershipsIndex.php`
    ///      accepts `filter[permission]`). Stays cheap when the
    ///      roster has many tutors / autors.
    ///   2. For each membership's `user.data.id`, fetch the user
    ///      resource in parallel via a TaskGroup.
    /// Errors at any step keep `dozenten`/`tutoren` empty so the card
    /// degrades to its "no lecturers listed" state without
    /// blocking the rest of the detail.
    private func loadLecturers(orgId: String) async {
        guard let factory else { return }
        let client: JsonApiClient
        do {
            client = try await factory.make(forOrgId: orgId)
        } catch {
            Self.logger.debug(
                "lecturer client provider failed: \(error.localizedDescription, privacy: .public)"
            )
            return
        }

        let dozentIds: [String]
        let tutorIds: [String]
        do {
            (dozentIds, tutorIds) = try await self.fetchLecturerIds(client: client)
        } catch is CancellationError {
            return
        } catch {
            Self.logger.debug(
                "lecturer memberships fetch skipped: \(error.localizedDescription, privacy: .public)"
            )
            return
        }
        if dozentIds.isEmpty, tutorIds.isEmpty { return }

        let resolved = await resolveLecturerSummaries(
            ids: dozentIds + tutorIds, client: client, orgId: orgId
        )
        // Preserve the server's ordering of the memberships (which
        // mirrors `position` in Stud.IP – typically primary lecturer
        // first). The TaskGroup completion order is unordered, so we
        // re-key from the id lists rather than from `resolved` keys.
        self.dozenten = dozentIds.compactMap { resolved[$0] }
        self.tutoren = tutorIds.compactMap { resolved[$0] }
    }

    /// Teaching staff = `dozent` + `tutor`, tracked separately so the card can
    /// render role sub-headings. Two filtered queries (the server filter takes
    /// a single permission value); both small. A person who is both dozent and
    /// tutor is listed under dozent only.
    private func fetchLecturerIds(
        client: JsonApiClient
    ) async throws -> (dozentIds: [String], tutorIds: [String]) {
        var dozentIds: [String] = []
        var tutorIds: [String] = []
        let path = "courses/\(self.courseId)/memberships"
        let dozenten = try await client.collectPages(
            CourseMembershipResource.self, at: path, filters: ["permission": "dozent"]
        )
        for uid in dozenten.compactMap(\.userId) where dozentIds.contains(uid) == false {
            dozentIds.append(uid)
        }
        let tutoren = try await client.collectPages(
            CourseMembershipResource.self, at: path, filters: ["permission": "tutor"]
        )
        for uid in tutoren.compactMap(\.userId)
            where dozentIds.contains(uid) == false && tutorIds.contains(uid) == false {
            tutorIds.append(uid)
        }
        return (dozentIds, tutorIds)
    }

    /// Resolves each lecturer id to a `UserSummary` in parallel; failed or
    /// absent users are dropped so the card degrades gracefully.
    private func resolveLecturerSummaries(
        ids: [String], client: JsonApiClient, orgId: String
    ) async -> [String: UserSummary] {
        await withTaskGroup(of: (String, UserSummary?).self) { group in
            for uid in ids {
                group.addTask { [client, orgId] in
                    do {
                        let doc = try await client.fetch(
                            UserMeResource.self,
                            at: "users/\(uid)"
                        )
                        guard case let .single(user) = doc.data else {
                            return (uid, nil)
                        }
                        return (uid, UserSummary.from(resource: user, orgId: orgId))
                    } catch {
                        return (uid, nil)
                    }
                }
            }
            var dict: [String: UserSummary] = [:]
            for await (uid, summary) in group {
                if let summary { dict[uid] = summary }
            }
            return dict
        }
    }

    private func loadUpcomingEvents(orgId: String) async {
        guard let eventRepository else { return }
        // Cache first – thanks to the eager post-login sync, current
        // events are almost always present, so no spinner is shown.
        if let cached = try? await eventRepository.forCourse(courseId, orgId: orgId) {
            self.upcomingEvents = Self.pickUpcoming(from: cached, max: 3)
        }
        // Server sync via the central service. Best-effort: service
        // errors are logged, the detail view stays usable.
        guard let eventSyncService else { return }
        do {
            try await eventSyncService.syncSingleCourse(
                courseId: self.courseId,
                orgId: orgId
            )
            let fresh = try await eventRepository.forCourse(self.courseId, orgId: orgId)
            self.upcomingEvents = Self.pickUpcoming(from: fresh, max: 3)
        } catch is CancellationError {
            return
        } catch {
            Self.logger.debug(
                "course events sync skipped: \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    private func loadRootFolders(orgId: String) async {
        guard let folderRepository, let factory else { return }
        if let cached = try? await folderRepository.roots(forRangeId: courseId, orgId: orgId) {
            self.rootFolders = cached
        }
        do {
            let client = try await factory.make(forOrgId: orgId)
            let resources = try await client.collectPages(
                FolderResource.self,
                at: "courses/\(self.courseId)/folders"
            )
            let folders = resources.map { Folder.from(resource: $0, orgId: orgId) }
            try await folderRepository.upsertAll(folders)
            self.rootFolders = try await folderRepository.roots(forRangeId: self.courseId, orgId: orgId)
        } catch is CancellationError {
            return
        } catch {
            Self.logger.debug(
                "course folders sync skipped: \(error.localizedDescription, privacy: .public)"
            )
        }
    }

    /// Filters to upcoming events and takes the first `max` items.
    /// Static + nonisolated so that tests without a `@MainActor` setup
    /// can verify the sort rule.
    nonisolated static func pickUpcoming(from events: [Event], max: Int) -> [Event] {
        let now = Date()
        return events
            .filter { $0.end >= now }
            .sorted { $0.start < $1.start }
            .prefix(max)
            .map { $0 }
    }

    // MARK: - Server fetches

    private func fetchCourseFromApi(
        orgId: String,
        factory: JsonApiClientFactory,
        courseRepository: any CourseRepository
    ) async throws -> Course {
        let client = try await factory.make(forOrgId: orgId)
        let document = try await client.fetch(
            CourseResource.self,
            at: "courses/\(self.courseId)",
            includes: ["sem-class"]
        )
        let resource = try Self.singleResource(from: document)
        let course = Course.from(resource: resource, orgId: orgId)
        try await courseRepository.upsert(course)
        return course
    }

    private func resolveSemester(
        for course: Course,
        orgId: String,
        factory: JsonApiClientFactory,
        semesterRepository: any SemesterRepository
    ) async throws -> Semester? {
        guard let semesterId = course.semesterId else { return nil }

        if let cached = try await semesterRepository.find(id: semesterId, orgId: orgId) {
            return cached
        }

        let client = try await factory.make(forOrgId: orgId)
        do {
            let document = try await client.fetch(
                SemesterResource.self,
                at: "semesters/\(semesterId)"
            )
            let resource = try Self.singleResource(from: document)
            let semester = Semester.from(resource: resource, orgId: orgId)
            try await semesterRepository.upsert(semester)
            return semester
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            Self.logger.debug(
                "semester fetch skipped – \(error.localizedDescription, privacy: .public)"
            )
            return nil
        }
    }

    private func loadSemester(
        for course: Course,
        orgId: String,
        semesterRepository: any SemesterRepository
    ) async throws -> Semester? {
        guard let semesterId = course.semesterId else { return nil }
        return try await semesterRepository.find(id: semesterId, orgId: orgId)
    }

    // MARK: - Helper

    private static func singleResource<R: JsonApiResource>(
        from document: JsonApiDocument<R>
    ) throws -> R {
        switch document.data {
        case let .single(resource):
            return resource
        case let .collection(resources):
            guard let first = resources.first else {
                throw JsonApiError(
                    status: -1,
                    code: "empty_collection",
                    title: "The server returned an empty collection instead of a single resource"
                )
            }
            return first
        }
    }
}
