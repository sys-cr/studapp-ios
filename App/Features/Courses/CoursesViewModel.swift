//
//  CoursesViewModel.swift
//  App / Features / Courses
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  State holder for the course list, with repository and
//  JsonApiClient wiring.
//
//  Load path analogous to ``EventsViewModel``:
//    1. Active org from ``SessionStateRepository``
//    2. Cache from ``CourseRepository`` (current semester) → display
//       up front
//    3. Fetch the semester list from the server (fill
//       ``SemesterRepository``) + determine the current semester
//    4. Fetch courses for the current semester via
//       `GET /users/{id}/courses?filter[semester]=<id>` + upsert
//       (tenant + semester context)
//    5. Color sync: pull the user's own memberships once via
//       `GET /users/{id}/course-memberships` and apply each course's
//       `gruppe` via ``CourseRepository/updateColorGroup(_:id:orgId:)``.
//       One paginated resource covers every course – no per-course
//       roster download. The pass is idempotent; default `gruppe == 0`
//       keeps the course-ID hash fallback in the avatar.
//    6. Reload from repository → ``CoursesViewState/loaded``
//
//  Single-flight (see ``EventsViewModel``): parallel `load()` callers
//  wait on the same HTTP pipeline instead of starting two round trips.
//

import Foundation
import Observation
import OSLog
import StudIpCore
import StudIpPlatform

/// State of the course list view.
///
/// `Equatable` so SwiftUI can diff re-renders efficiently.
enum CoursesViewState: Equatable {
    case loading
    case loaded([CourseListItem])
    case error(String)

    /// Convenience: an empty `loaded` list represents the empty state.
    var isEmpty: Bool {
        if case let .loaded(items) = self { return items.isEmpty }
        return false
    }
}

/// View model for ``CoursesView``.
@Observable
@MainActor
final class CoursesViewModel {
    // MARK: - State

    /// What the list is currently showing.
    var viewState: CoursesViewState = .loading

    /// Current search text for local filtering of the loaded list.
    var searchText: String = ""

    /// Sorted list of all known, visible semesters of the current
    /// university – source for the semester picker. Filled after the
    /// first sync and updated on every reload.
    var availableSemesters: [Semester] = []

    /// Semester currently selected in the picker. `nil` before the first
    /// sync finishes; always set afterwards (default = server `isCurrent`).
    var selectedSemesterId: String?

    /// Lecturer names for the search; the list itself comes without them.
    let lecturerSearch: CourseLecturerSearch

    // MARK: - Dependencies

    private let courseRepository: (any CourseRepository)?
    private let semesterRepository: (any SemesterRepository)?
    private let factory: JsonApiClientFactory?
    private let sessionRepository: (any SessionStateRepository)?

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "feat.courses"
    )

    // MARK: - Inits

    /// Production init with dependency injection.
    init(
        courseRepository: any CourseRepository,
        semesterRepository: any SemesterRepository,
        jsonApiClientFactory: JsonApiClientFactory,
        sessionStateRepository: any SessionStateRepository
    ) {
        self.courseRepository = courseRepository
        self.semesterRepository = semesterRepository
        self.factory = jsonApiClientFactory
        self.sessionRepository = sessionStateRepository
        self.lecturerSearch = CourseLecturerSearch { courseId in
            guard let session = try? await sessionStateRepository.loadCurrentSession(),
                  let client = try? await jsonApiClientFactory.make(forOrgId: session.orgId)
            else { return nil }
            return try? await client.courseLecturerNames(courseId: courseId)
        }
    }

    /// Preview init. ``loadCourses()`` is a no-op.
    init(initialState: CoursesViewState = .loading) {
        self.viewState = initialState
        self.courseRepository = nil
        self.semesterRepository = nil
        self.factory = nil
        self.sessionRepository = nil
        self.lecturerSearch = CourseLecturerSearch { _ in nil }
    }

    // MARK: - Load path

    /// Single-flight tracker. Prevents parallel HTTP pipelines on
    /// simultaneous `.task` + pull-to-refresh + scenePhase-comeback.
    private var activeLoadTask: Task<Void, Never>?

    /// Bumped when the user picks another semester. A load publishes only
    /// while the number it started with is current, so courses of the
    /// previous semester never appear under the new label.
    private var loadGeneration = 0

    /// The session this list belongs to. Nothing is stored once it ended:
    /// the sign-out has emptied the stores by then.
    private let session = SessionEpoch.shared.current

    /// Per-session memo of courseIds whose color-group we have already
    /// checked. The colour rarely changes, so once a course has been
    /// resolved we skip it – without this set, each cold-start and each
    /// course-list reload re-pulls the own-membership collection just to
    /// confirm the same answer. It lives as long as this view model, which
    /// the tab shell drops on sign-out; the persisted copy goes with
    /// ``DeviceTraces/tenantKeyPrefixes``.
    ///
    /// On the **first** call to ``syncColorGroups(for:currentUserId:client:repository:)``
    /// after process start this set is hydrated from
    /// ``loadPersistedColorSyncCache(orgId:userId:)`` so a fresh
    /// cold-start does not re-fetch just to discover nothing changed;
    /// that would cost several seconds of requests on every launch.
    private var colorSyncedCourseIds: Set<String> = []

    /// Triggers the course list reload.
    func loadCourses() async {
        if let activeLoadTask {
            await activeLoadTask.value
            return
        }

        let generation = self.loadGeneration
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performLoad(generation: generation)
        }
        activeLoadTask = task
        await task.value
        if activeLoadTask == task { activeLoadTask = nil }
    }

    /// Changes a course's colour on this device, then redraws the list.
    func changeColor(of courseId: String, to group: Int) async throws {
        guard let courseRepository, let semesterRepository, let sessionRepository else { return }
        guard let orgId = try await sessionRepository.loadCurrentSession()?.orgId else {
            throw CancellationError()
        }
        let generation = self.loadGeneration
        try await CourseColorService.local(courseRepository: courseRepository)
            .setColorGroup(group, courseId: courseId, orgId: orgId)
        if let cached = try? await self.loadFromCache(
            orgId: orgId,
            courseRepository: courseRepository,
            semesterRepository: semesterRepository,
            generation: generation
        ) {
            self.viewState = .loaded(cached)
        }
    }

    /// User selects a different semester in the picker. Sets the new
    /// target semester, switches to `.loading` for immediate feedback,
    /// and triggers a fresh sync. A load that still runs for the previous
    /// semester is left to finish filling the cache, but shows nothing.
    func selectSemester(_ id: String) async {
        guard id != self.selectedSemesterId else { return }
        self.selectedSemesterId = id
        self.viewState = .loading
        self.loadGeneration += 1
        self.activeLoadTask = nil
        await self.loadCourses()
    }

    /// Throws once the user picked another semester than the one the load
    /// with `generation` was started for.
    private func ensureCurrent(_ generation: Int) throws {
        guard generation == self.loadGeneration else { throw CancellationError() }
    }

    private func performLoad(generation: Int) async {
        guard
            let courseRepository,
            let semesterRepository,
            let factory,
            let sessionRepository
        else {
            // Preview init – `viewState` was set in init; do nothing.
            return
        }

        // 1) Load active session
        guard let orgId = await self.currentOrgId(sessionRepository, generation: generation) else { return }

        // 2) Cache first – gives the UI immediate content if available
        if let cached = try? await loadFromCache(
            orgId: orgId,
            courseRepository: courseRepository,
            semesterRepository: semesterRepository,
            generation: generation
        ),
            cached.isEmpty == false {
            self.viewState = .loaded(cached)
        }

        // 3-5) Server sync
        do {
            let synced = try await syncFromApi(
                orgId: orgId,
                courseRepository: courseRepository,
                semesterRepository: semesterRepository,
                factory: factory,
                generation: generation
            )
            self.viewState = .loaded(synced)
        } catch {
            // If the cache pass already delivered content, keep it.
            if case .loaded = self.viewState { return }
            self.showFailure(of: "courses sync", error, generation: generation)
        }
    }

    /// The signed-in org; without one it shows the reason and returns `nil`.
    private func currentOrgId(_ sessionRepository: any SessionStateRepository, generation: Int) async -> String? {
        do {
            let session = try await sessionRepository.loadCurrentSession()
            try self.ensureCurrent(generation)
            if let session { return session.orgId }
            self.viewState = .error("feat.courses.error.no_session")
        } catch {
            self.showFailure(of: "loadCurrentSession", error, generation: generation)
        }
        return nil
    }

    /// Shows that `step` failed, unless the load was cancelled, as when SwiftUI
    /// discards a pull-to-refresh, or belongs to a semester left since.
    private func showFailure(of step: String, _ error: any Error, generation: Int) {
        if error is CancellationError { return }
        Self.logger.error("\(step, privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
        guard generation == self.loadGeneration else { return }
        self.viewState = .error("feat.courses.error.network")
    }

    // MARK: - Cache + mapping

    private func loadFromCache(
        orgId: String,
        courseRepository: any CourseRepository,
        semesterRepository: any SemesterRepository,
        generation: Int
    ) async throws -> [CourseListItem] {
        let semesters = try await semesterRepository.all(forOrgId: orgId)
        try self.ensureCurrent(generation)
        // Update picker list – show only visible semesters
        // (server `visible == false` hides them; server is authority).
        self.availableSemesters = semesters.filter(\.visible)

        let activeId: String? = if let userPick = selectedSemesterId,
                                   semesters.contains(where: { $0.id == userPick }) {
            // User's choice takes priority.
            userPick
        } else if let current = try await semesterRepository.current(forOrgId: orgId) {
            current.id
        } else {
            nil
        }
        try self.ensureCurrent(generation)
        self.selectedSemesterId = activeId

        guard let activeId else { return [] }
        let courses = try await courseRepository.forSemester(activeId, orgId: orgId)
        try self.ensureCurrent(generation)
        let semesterById = Self.byId(semesters)
        return courses.map { Self.makeListItem(from: $0, semesterById: semesterById) }
    }

    private func syncFromApi(
        orgId: String,
        courseRepository: any CourseRepository,
        semesterRepository: any SemesterRepository,
        factory: JsonApiClientFactory,
        generation: Int
    ) async throws -> [CourseListItem] {
        let client = try await factory.make(forOrgId: orgId)

        let semesters = try await self.syncSemesters(
            orgId: orgId, client: client, semesterRepository: semesterRepository
        )
        try self.ensureCurrent(generation)

        let activeId = self.resolveActiveSemesterId(from: semesters)
        self.selectedSemesterId = activeId
        guard let activeId else { return [] }

        let userId = try await client.currentUserId()
        let courses = try await self.syncCourses(
            orgId: orgId,
            activeId: activeId,
            userId: userId,
            client: client,
            courseRepository: courseRepository
        )

        // 3c) Color sync: pull our own memberships once and apply each
        // course's `gruppe`. Best-effort – a failed fetch leaves the
        // colours untouched and is retried on the next reload.
        await self.syncColorGroups(
            for: courses,
            currentUserId: userId,
            client: client,
            repository: courseRepository
        )

        // 4) Reload from cache → guarantees ordering + fresh color values
        let semesterById = Self.byId(semesters)
        let refreshed = try await courseRepository.forSemester(activeId, orgId: orgId)
        try self.ensureCurrent(generation)
        return refreshed.map { Self.makeListItem(from: $0, semesterById: semesterById) }
    }

    /// Semesters by id; should the server list one twice, the first counts.
    private static func byId(_ semesters: [Semester]) -> [String: Semester] {
        Dictionary(semesters.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Step 3a – pull `/semesters` (auth-required in the default Stud.IP
    /// config, so via the token-aware client), persist them, and publish
    /// the visible list. Returns the full set for active-semester resolution.
    private func syncSemesters(
        orgId: String,
        client: JsonApiClient,
        semesterRepository: any SemesterRepository
    ) async throws -> [Semester] {
        let resources = try await fetchAll(SemesterResource.self, at: "semesters", client: client)
        let semesters = resources.map { Semester.from(resource: $0, orgId: orgId) }
        try SessionEpoch.shared.check(self.session)
        try await semesterRepository.upsertAll(semesters)
        self.availableSemesters = semesters.filter(\.visible)
        return semesters
    }

    /// Active semester: user choice (if still valid) > server `isCurrent` >
    /// none. Pure – kept separate so it stays trivially testable.
    func resolveActiveSemesterId(from semesters: [Semester]) -> String? {
        if let userPick = selectedSemesterId,
           semesters.contains(where: { $0.id == userPick }) {
            return userPick
        }
        return semesters.first(where: { $0.isCurrent })?.id
    }

    /// Step 3b – courses for the active semester, atomically reconciled.
    ///
    /// The reconcile deletes stale rows the *current* user is no longer
    /// enrolled in. Plain `upsertAll` left every previous user's enrolments
    /// in the cache – switching accounts accumulated the previous
    /// user's courses alongside the new user's real memberships.
    /// Reconcile makes the semester cache reflect
    /// exactly the server's truth for the logged-in user.
    private func syncCourses(
        orgId: String,
        activeId: String,
        userId: String,
        client: JsonApiClient,
        courseRepository: any CourseRepository
    ) async throws -> [Course] {
        let resources = try await fetchAll(
            CourseResource.self,
            at: "users/\(userId)/courses",
            filters: ["semester": activeId],
            // `sem-class` carries the study-group signal (see
            // `CourseResource.isStudyGroup`).
            includes: ["sem-class"],
            client: client
        )
        let courses = resources.map {
            Course.from(resource: $0, orgId: orgId, semesterId: activeId)
        }
        try SessionEpoch.shared.check(self.session)
        try await courseRepository.replaceAllForSemester(activeId, orgId: orgId, with: courses)
        return courses
    }

    // MARK: - Color sync

    /// Best-effort: writes each course's colour marker (`gruppe`) from
    /// the current user's own membership record into the course cache.
    ///
    /// Rather than paginating every course's **full member roster**
    /// (`GET /courses/{id}/memberships` – hundreds of members x many
    /// pages x N courses = hundreds of requests on a large university),
    /// we pull the user's *own* memberships once from
    /// `GET /users/{id}/course-memberships`. That collection carries one
    /// row per enrolled course, so a single paginated resource answers
    /// the colour question for the whole course list. The pass is
    /// best-effort – a failed fetch simply leaves the colours untouched
    /// and is retried on the next reload.
    private func syncColorGroups(
        for courses: [Course],
        currentUserId: String,
        client: JsonApiClient,
        repository: any CourseRepository
    ) async {
        let timelineToken = BootTimeline.shared.beginInterval(
            BootPhase.syncColor,
            info: "courseCount=\(courses.count)"
        )
        defer { BootTimeline.shared.endInterval(timelineToken) }

        // Hydrate the in-memory set from disk on the first call after
        // process start. Without this, every cold-start re-pulls the
        // own-membership list against the server even though the answer
        // hasn't changed in 24 h, which can take several seconds.
        if self.colorSyncedCourseIds.isEmpty, let orgId = courses.first?.orgId {
            self.colorSyncedCourseIds = Self.loadPersistedColorSyncCache(
                orgId: orgId, userId: currentUserId
            )
        }

        // Drop courses we already probed (either this session or
        // persisted within the last 24 h).
        let coursesToProbe = courses.filter { !self.colorSyncedCourseIds.contains($0.id) }
        let skippedFromCache = courses.count - coursesToProbe.count

        Self.logger.info(
            """
            Color-Sync starting: \
            courseCount=\(coursesToProbe.count, privacy: .public)/\(courses.count, privacy: .public) \
            cachedSkip=\(skippedFromCache, privacy: .public) userId=\(currentUserId, privacy: .private(mask: .hash))
            """
        )
        guard coursesToProbe.isEmpty == false else {
            Self.logger.info("Color-Sync done: all cached")
            return
        }

        var tally = ColorSyncTally()
        do {
            // Single request set: the user's own memberships across every
            // course, in one paginated resource. A large `pageSize` keeps
            // this to a single round-trip for a typical enrolment. This
            // endpoint returns only the caller's own rows, so – unlike the
            // per-course roster – it never trips the members-view 403.
            let ownMemberships = try await client.ownCourseMemberships()
            let byCourse = OwnCourseMembershipIndex.byCourseId(
                ownMemberships, userId: currentUserId
            )
            for course in coursesToProbe {
                try SessionEpoch.shared.check(self.session)
                // The fetch succeeded – mark the course probed regardless
                // of which branch `applyOwnColorGroup` takes below.
                self.colorSyncedCourseIds.insert(course.id)
                Self.appendPersistedColorSyncEntry(
                    courseId: course.id,
                    orgId: course.orgId,
                    userId: currentUserId
                )
                let outcome = await self.applyOwnColorGroup(
                    membership: byCourse[course.id],
                    course: course,
                    repository: repository
                )
                tally.record(outcome)
            }
        } catch is CancellationError {
            return
        } catch {
            Self.logger
                .error(
                    """
                    Color-Sync failed: userId=\(currentUserId, privacy: .private(mask: .hash)) \
                    error=\(String(describing: error), privacy: .private(mask: .hash))
                    """
                )
            for _ in coursesToProbe {
                tally.record(.failed)
            }
        }
        Self.logger
            .info(
                """
                Color-Sync done: updated=\(tally.updated, privacy: .public) \
                skippedNoOwn=\(tally.skippedNoOwn, privacy: .public) \
                skippedSameGroup=\(tally.skippedSameGroup, privacy: .public) \
                skippedChosen=\(tally.skippedChosen, privacy: .public) failed=\(tally.failed, privacy: .public)
                """
            )
    }

    // MARK: - Color-sync persistent cache

    /// `UserDefaults` key prefix of the current buckets, one bucket per `(orgId, userId)` so a second
    /// account on the same device starts fresh. `v2` ignores `v1` entries,
    /// which store group 0 for "not known yet", so those courses are probed.
    /// Sign-out clears the whole `colorSync.` family, see
    /// ``DeviceTraces/tenantKeyPrefixes``.
    private static let colorSyncCacheKeyPrefix = "colorSync.v2."

    /// TTL after which a persisted "already probed" entry expires and
    /// the next reload re-probes the course. 24 h balances "skip the
    /// no-op cold-start storm" against "pick up real role / colour
    /// changes reasonably quickly". A user who *does* change their
    /// own group in Stud.IP sees the new colour on the next day at
    /// the latest; a pull-to-refresh in the meantime is unaffected
    /// because we re-decide the skip-list every call (the persisted
    /// timestamps simply pre-populate it).
    private static let colorSyncTTLSeconds: TimeInterval = 24 * 60 * 60

    private static func colorSyncCacheKey(orgId: String, userId: String) -> String {
        "\(self.colorSyncCacheKeyPrefix)\(orgId).\(userId)"
    }

    /// Reads the persistent cache for `(orgId, userId)` from
    /// `UserDefaults` and returns the set of courseIds whose last
    /// successful probe is younger than ``colorSyncTTLSeconds``.
    /// Expired entries are dropped from disk too so the file does
    /// not grow unbounded over weeks of use.
    private static func loadPersistedColorSyncCache(
        orgId: String, userId: String
    ) -> Set<String> {
        let key = self.colorSyncCacheKey(orgId: orgId, userId: userId)
        guard
            let data = UserDefaults.standard.data(forKey: key),
            let entries = try? JSONDecoder().decode([String: Date].self, from: data)
        else { return [] }
        let now = Date()
        let alive = entries.filter { _, ts in
            now.timeIntervalSince(ts) < self.colorSyncTTLSeconds
        }
        if alive.count != entries.count {
            // Best-effort write-back – losing the prune step on a
            // race is harmless (we just re-evict next cold start).
            if let pruned = try? JSONEncoder().encode(alive) {
                UserDefaults.standard.set(pruned, forKey: key)
            }
        }
        return Set(alive.keys)
    }

    /// Writes (or refreshes) a single course's "probed at" timestamp
    /// into the persistent cache for `(orgId, userId)`.
    private static func appendPersistedColorSyncEntry(
        courseId: String, orgId: String, userId: String
    ) {
        let key = self.colorSyncCacheKey(orgId: orgId, userId: userId)
        var entries: [String: Date] = if let data = UserDefaults.standard.data(forKey: key),
                                         let existing = try? JSONDecoder().decode([String: Date].self, from: data) {
            existing
        } else {
            [:]
        }
        entries[courseId] = Date()
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    // MARK: - Helpers

    /// Collects all pages of a paginated endpoint before the repository
    /// upsert; a rate-limited request is retried with backoff.
    private func fetchAll<R: JsonApiResource>(
        _ resource: R.Type,
        at path: String,
        filters: [String: String] = [:],
        includes: [String] = [],
        pageSize: Int = 30,
        client: JsonApiClient
    ) async throws -> [R] {
        try await client.collectPages(R.self, at: path, filters: filters, includes: includes, pageSize: pageSize)
    }

    /// Mapping `StudIpCore/Course` (domain) → ``CourseListItem`` (UI).
    /// The separation makes sure the view layer ignores domain changes
    /// as long as the ID/title/color fields stay stable.
    static func makeListItem(
        from course: Course,
        semesterById: [String: Semester]
    ) -> CourseListItem {
        let semesterLabel = course.semesterId.flatMap { semesterById[$0] }?.title ?? ""
        return CourseListItem(
            id: course.id,
            title: course.displayTitle,
            // Lecturer list will be added together with the course
            // detail view.
            lecturers: "",
            semesterLabel: semesterLabel,
            // Read receipts arrive later – no badge until then.
            unreadAnnouncementCount: 0,
            monogram: course.monogram,
            colorGroup: course.colorGroup,
            isStudyGroup: course.isStudyGroup,
            avatarURL: course.avatarURL,
            number: course.number
        )
    }
}

// MARK: - Color-sync probing

private extension CoursesViewModel {
    /// Applies the current user's own membership `group` for `course`
    /// and, if it differs from the cached colour, persists the new value.
    /// Never throws – a repository write failure is folded into
    /// ``ColorSyncOutcome/failed``.
    ///
    /// - Parameter membership: the caller's own membership row for this
    ///   course, or `nil` if the own-membership collection carried no row
    ///   for it (e.g. a course the roster maps differently).
    func applyOwnColorGroup(
        membership own: CourseMembershipResource?,
        course: Course,
        repository: any CourseRepository
    ) async -> ColorSyncOutcome {
        guard let own else {
            Self.logger.debug("Color-Sync no-own: course=\(course.id, privacy: .private(mask: .hash))")
            return .skippedNoOwn
        }
        // A colour the person chose in the app wins over Stud.IP's.
        guard CourseColorChoices().isChosen(courseId: course.id, orgId: course.orgId) == false else {
            return .skippedChosen
        }
        guard own.group != course.colorGroup else {
            Self.logger
                .debug(
                    """
                    Color-Sync same-group: course=\(course.id, privacy: .private(mask: .hash)) \
                    group=\(own.group, privacy: .public) permission=\(own.permission, privacy: .public)
                    """
                )
            return .skippedSameGroup
        }
        Self.logger
            .info(
                """
                Color-Sync update: course=\(course.id, privacy: .private(mask: .hash)) \
                newGroup=\(own.group, privacy: .public) \
                prevGroup=\(course.colorGroup.map(String.init) ?? "unknown", privacy: .public)
                """
            )
        do {
            try await repository.updateColorGroup(own.group, id: course.id, orgId: course.orgId)
            return .updated
        } catch {
            Self.logger
                .error(
                    """
                    Color-Sync update failed: course=\(course.id, privacy: .private(mask: .hash)) \
                    error=\(String(describing: error), privacy: .private(mask: .hash))
                    """
                )
            return .failed
        }
    }
}

// MARK: - Color-sync helpers

/// Outcome of applying a single course's color group.
private enum ColorSyncOutcome: Equatable {
    case updated
    case skippedNoOwn
    case skippedSameGroup
    case skippedChosen
    case failed
}

/// Running counters over a color-sync pass.
private struct ColorSyncTally {
    var updated = 0
    var skippedNoOwn = 0
    var skippedSameGroup = 0
    var skippedChosen = 0
    var failed = 0

    mutating func record(_ outcome: ColorSyncOutcome) {
        switch outcome {
        case .updated: self.updated += 1
        case .skippedNoOwn: self.skippedNoOwn += 1
        case .skippedSameGroup: self.skippedSameGroup += 1
        case .skippedChosen: self.skippedChosen += 1
        case .failed: self.failed += 1
        }
    }
}
