// HomeCoverViewModel.swift
// App / Features / Home
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// State holder for the home cover view.
// Aggregates data for the widgets:
// - TodayWidget (`EventRepository.inRange(today)`)
// - AnnouncementsWidget (`AnnouncementRepository.all` with `seminarId == nil`)
// - CurrentCourseWidget (mock; real course data comes later)
// - RecentFilesWidget (`FileRefRepository.recentlyProvided` – top 3
// by `mkdate desc` from the local cache; filled by the
// `FileRefSyncService`.)
// Preview init for previews; production init with DI slots from
// `AppDependencies` (analogous to ``AnnouncementsViewModel``).
// Background sync:
// - Widget source is `recentlyProvided` (server authority via
// `mkdate desc`), not `recentlyOpened` (locally tracked via
// `FileDownloadService.touchOpened`). The widget shows the
// *newest* files – not "last opened by the user".
// - If a `FileRefSyncService` is injected, `load` triggers a
// per-semester sync after the cache-first read (idempotent per
// app session via the `syncedSemesters` guard) and then re-reads
// the cache.

import Foundation
import Observation
import OSLog
import StudIpCore
import StudIpPlatform

/// State of the home cover.
struct HomeCoverState: Equatable {
    /// List of today's and tomorrow's events, max 3, sorted by `start`.
    var todayEvents: [Event] = []

    /// Top 3 unread global news (`seminarId == nil`).
    var topAnnouncements: [Announcement] = []

    /// The course of the next session in the coming two weeks, else the
    /// first course of the current semester (as on Android).
    var currentCourse: CourseListItem?

    /// Newest files – top 3 by `mkdate desc` from the local
    /// `FileRefRepository` (`recentlyProvided`). Server-authoritative
    /// comes from regular background/foreground sync via
    /// `FileRefSyncService`. Full list in
    /// ``RecentFilesOverviewView`` (sorted there by mode picker
    /// `recentlyProvided` / `recentlyOpened` / `uploadedByMe`).
    var recentFiles: [HomeRecentFile] = []

    /// `true` while the overview fetches files; an empty tile then says so.
    var isLoadingFiles = false

    /// Top **3** unread inbox messages, sorted by `mkdate desc`.
    /// Source: local cache of the `MessageRepository`. Sent messages
    /// are excluded (filter via `senderId != currentUserId`, where
    /// known). The cap matches the announcements widget so both
    /// widgets read at the same visual rhythm; the full unread
    /// total is published separately as `totalUnreadMessagesCount`
    /// so the header badge can show "+N" overflow.
    var topUnreadMessages: [Message] = []

    /// Total count of unread inbox messages (across all pages, not
    /// just the prefix in `topUnreadMessages`). Drives the
    /// "more-than-three" badge on the messages widget.
    var totalUnreadMessagesCount: Int = 0

    /// Total count of unread announcements across the cache (not just
    /// the prefix). Same semantics as `totalUnreadMessagesCount`.
    var totalUnreadAnnouncementsCount: Int = 0

    /// ID → title lookup for **all** known courses (used by the
    /// pinned-courses home widget + the pin editor sheet). Filled by
    /// the load path from the local `CourseRepository`; keyed by
    /// Stud.IP course UUID. Empty until the first cache hit.
    var pinnedCourseTitles: [String: String] = [:]

    /// Course ID → Stud.IP colour group, for the course tones on the
    /// overview (next session, event rows, pinned tiles). Same cache as
    /// `pinnedCourseTitles`; courses without a known group are absent.
    var courseColorGroups: [String: Int] = [:]

    /// Full course list for the pin editor sheet. Sourced from the
    /// same `CourseRepository.all(forOrgId:)` cache that fills
    /// `pinnedCourseTitles` – kept as an ordered list so the sheet
    /// renders alphabetically + stable.
    var allCourseRows: [HomePinnableCourse] = []

    /// IDs of courses the current user has a teaching role in
    /// (Stud.IP `dozent` permission). Populated best-effort by the
    /// home VM via `/users/<userId>/course-memberships` (filter
    /// client-side; the route doesn't accept `filter[permission]`).
    /// Drives the lecturer quick-action strip on each pinned course
    /// card: when a pinned course id is in this set the strip
    /// renders, otherwise the card stays the read-only variant.
    var lecturerCourseIds: Set<String> = []

    /// `true` if all slots are empty (= "Welcome" empty state).
    var isEmpty: Bool {
        self.todayEvents.isEmpty
            && self.topAnnouncements.isEmpty
            && self.currentCourse == nil
            && self.recentFiles.isEmpty
            && self.topUnreadMessages.isEmpty
    }
}

/// Lightweight pair for the pin editor sheet's picker list. Only
/// carries what the sheet needs (ID + display title); no relation
/// to the full `Course` domain object on purpose so the home
/// cover doesn't have to ship the full course payload across the
/// view boundary.
struct HomePinnableCourse: Identifiable, Equatable, Hashable {
    let id: String
    let title: String
    /// Study groups get their own section in the pin editor.
    var isStudyGroup: Bool = false
}

/// Lightweight display model for `RecentFilesWidget`.
struct HomeRecentFile: Identifiable, Equatable {
    let id: String
    let title: String
    let mimeType: String // e.g. "application/pdf", "image/jpeg"
    let openedAt: Date
}

/// View model for the home cover.
@Observable
@MainActor
final class HomeCoverViewModel {
    /// Courses of the current semester, from the last catalogue load.
    @ObservationIgnored private var currentSemesterCourses: [Course] = []

    var state = HomeCoverState()
    var isLoading = false

    // MARK: - Dependencies

    private let eventRepository: (any EventRepository)?
    private let announcementRepository: (any AnnouncementRepository)?
    private let announcementSyncService: AnnouncementSyncService?
    /// When non-`nil`, `load` triggers an aggregated event sync
    /// after the cache-first read so the events widget reflects
    /// the latest course/calendar state from the server, not only
    /// what the schedule tab synced previously.
    private let eventSyncService: EventSyncService?
    private let messageRepository: (any MessageRepository)?
    /// When non-`nil`, `load` triggers an aggregated message sync
    /// (inbox + outbox) after the cache-first read so the "Letzte
    /// Nachrichten" widget reflects fresh server data instead of
    /// waiting for the inbox tab to be visited.
    private let messageSyncService: MessageSyncService?
    private let fileRefRepository: (any FileRefRepository)?
    private let userProfileRepository: (any UserProfileRepository)?
    private let sessionRepository: (any SessionStateRepository)?
    /// Used to fill `pinnedCourseTitles` + `allCourseRows`. Optional
    /// so the preview init can keep skipping it; production wiring
    /// hands it in via `AppDependencies.courseRepository`.
    private let courseRepository: (any CourseRepository)?
    /// Used to populate `state.lecturerCourseIds` for the lecturer
    /// quick-action strip on pinned courses. Preview init leaves it
    /// `nil` – strip then never renders, which is the safe default.
    private let jsonApiClientFactory: JsonApiClientFactory?
    /// When non-`nil`, `load` triggers a per-semester sync after the
    /// cache-first read so the widget receives real new files from the
    /// server (instead of just what the user has opened).
    private let fileRefSyncService: FileRefSyncService?
    private let semesterRepository: (any SemesterRepository)?
    /// When non-`nil`, `load` runs a `/semesters` sync if the local
    /// cache is empty – required so the file-refs sync can pick a
    /// `semesterId` on cold start without the user having to visit
    /// the courses tab first.
    private let semesterSyncService: SemesterSyncService?
    // Per-session dedup of which semesters have been synced lives in
    // `FileRefSyncService` itself – both this VM and
    // `AllFilesByCourseViewModel` consult the same source, so a
    // sync triggered by Home is visible to Files (and vice versa).
    // `refresh()` (pull-to-refresh) bypasses via `force: true`.

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "feat.home"
    )

    // MARK: - Inits

    /// Production init with repository binding.
    /// `fileRefSyncService` and `semesterRepository` are optional – they
    /// enable the cache-updating server sync on the overview. Without
    /// them the VM continues to behave as a pure cache reader.
    init(
        eventRepository: any EventRepository,
        announcementRepository: any AnnouncementRepository,
        announcementSyncService: AnnouncementSyncService,
        eventSyncService: EventSyncService? = nil,
        messageRepository: any MessageRepository,
        messageSyncService: MessageSyncService? = nil,
        fileRefRepository: any FileRefRepository,
        userProfileRepository: any UserProfileRepository,
        sessionStateRepository: any SessionStateRepository,
        fileRefSyncService: FileRefSyncService? = nil,
        semesterRepository: (any SemesterRepository)? = nil,
        semesterSyncService: SemesterSyncService? = nil,
        courseRepository: (any CourseRepository)? = nil,
        jsonApiClientFactory: JsonApiClientFactory? = nil
    ) {
        self.eventRepository = eventRepository
        self.announcementRepository = announcementRepository
        self.announcementSyncService = announcementSyncService
        self.eventSyncService = eventSyncService
        self.messageRepository = messageRepository
        self.messageSyncService = messageSyncService
        self.fileRefRepository = fileRefRepository
        self.userProfileRepository = userProfileRepository
        self.sessionRepository = sessionStateRepository
        self.fileRefSyncService = fileRefSyncService
        self.semesterRepository = semesterRepository
        self.semesterSyncService = semesterSyncService
        self.courseRepository = courseRepository
        self.jsonApiClientFactory = jsonApiClientFactory
    }

    /// Preview init for previews. `load` is a no-op.
    init(initialState: HomeCoverState) {
        self.state = initialState
        self.eventRepository = nil
        self.announcementRepository = nil
        self.announcementSyncService = nil
        self.eventSyncService = nil
        self.messageRepository = nil
        self.messageSyncService = nil
        self.fileRefRepository = nil
        self.userProfileRepository = nil
        self.sessionRepository = nil
        self.fileRefSyncService = nil
        self.semesterRepository = nil
        self.semesterSyncService = nil
        self.courseRepository = nil
        self.jsonApiClientFactory = nil
    }

    // MARK: - Load path

    func load(force: Bool = false) async {
        guard
            let eventRepository,
            let announcementRepository,
            let sessionRepository
        else {
            return
        }

        self.isLoading = true
        defer { isLoading = false }

        guard let session = try? await sessionRepository.loadCurrentSession() else {
            return
        }
        let orgId = session.orgId

        // Lecturer roster – drives the per-pinned-course quick-action strip.
        // Best-effort and parallel to the rest of the load so a slow network
        // doesn't push the pinned cards back. Set is empty by default – strip
        // then stays hidden.
        Task { await self.refreshLecturerCourseIds(orgId: orgId) }

        await self.loadCourseCatalogue(orgId: orgId)
        await self.loadUpcomingEvents(orgId: orgId, repo: eventRepository, force: force)
        self.updateCurrentCourse()
        await self.loadAnnouncements(orgId: orgId, repo: announcementRepository, force: force)
        await self.loadRecentFiles(orgId: orgId, force: force)
        await self.loadUnreadMessages(orgId: orgId, session: session, force: force)
    }

    /// Loads the course catalogue used by the pinned widget (titles) and the
    /// pin editor sheet (picker rows). Editor rows are always the courses of
    /// the **current** semester – read through the per-semester membership,
    /// so browsing another semester in the course list does not change
    /// them – plus every study group, which is not bound to a semester.
    /// Title lookup still uses the full cache so pins on earlier-semester
    /// courses remain resolvable.
    private func loadCourseCatalogue(orgId: String) async {
        guard let courseRepository else { return }
        let allCourses = await (try? courseRepository.all(forOrgId: orgId)) ?? []
        self.state.pinnedCourseTitles = Dictionary(
            uniqueKeysWithValues: allCourses.map { ($0.id, $0.displayTitle) }
        )
        self.state.courseColorGroups = allCourses.reduce(into: [:]) { groups, course in
            groups[course.id] = course.colorGroup
        }

        // The current semester is the one Stud.IP flags `is-current`; the app
        // does not guess one. Without it the editor offers study groups and
        // pins only.
        let currentCourses: [Course] = if let currentSemesterId = await self.currentSemesterId(orgId: orgId) {
            await (try? courseRepository.forSemester(currentSemesterId, orgId: orgId)) ?? []
        } else {
            []
        }
        self.currentSemesterCourses = currentCourses
        self.state.allCourseRows = Self.pinCandidates(
            currentCourses: currentCourses,
            allCourses: allCourses,
            pinnedIds: Set(PinnedCoursesRepository.shared.pinned())
        )
    }

    private func updateCurrentCourse() {
        self.state.currentCourse = Self.currentCourse(
            upcoming: self.state.todayEvents,
            currentCourses: self.currentSemesterCourses
        )
    }

    /// The course for the "current course" tile: the course of the first
    /// upcoming session that belongs to a current-semester course, else
    /// the first of those courses by title.
    static func currentCourse(upcoming: [Event], currentCourses: [Course]) -> CourseListItem? {
        let byId = Dictionary(currentCourses.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let course = upcoming.sorted { $0.start < $1.start }.lazy.compactMap { $0.courseId.flatMap { byId[$0] } }.first
            ?? currentCourses.filter { !$0.isStudyGroup }
            .min { $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending }
        return course.map {
            CourseListItem(
                id: $0.id,
                title: $0.displayTitle,
                lecturers: "",
                semesterLabel: "",
                unreadAnnouncementCount: 0,
                monogram: $0.monogram,
                colorGroup: $0.colorGroup,
                isStudyGroup: $0.isStudyGroup,
                avatarURL: $0.avatarURL
            )
        }
    }

    /// Rows of the pin editor: the current semester's courses, every study
    /// group, and every pinned course still in the cache. A pin stays until
    /// the user removes it, so a pinned course from an earlier semester is
    /// offered as well – that is where it gets unpinned.
    static func pinCandidates(
        currentCourses: [Course],
        allCourses: [Course],
        pinnedIds: Set<String>
    ) -> [HomePinnableCourse] {
        let currentIds = Set(currentCourses.map(\.id))
        let candidates = currentCourses + allCourses.filter {
            !currentIds.contains($0.id) && ($0.isStudyGroup || pinnedIds.contains($0.id))
        }
        return candidates
            // Sort by `displayTitle` (the user-facing name, without the
            // Stud.IP-internal code) so the editor sheet matches the
            // visual order of the pin widget.
            .sorted { $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending }
            .map { HomePinnableCourse(id: $0.id, title: $0.displayTitle, isStudyGroup: $0.isStudyGroup) }
    }

    /// Re-reads the course catalogue and the "current course" tile from the
    /// cache: when the first course sync after a sign-in finished, and when
    /// the pin editor opens.
    func reloadCourseCatalogue() async {
        guard let sessionRepository,
              let session = try? await sessionRepository.loadCurrentSession() else { return }
        await self.loadCourseCatalogue(orgId: session.orgId)
        self.updateCurrentCourse()
    }

    private func currentSemesterId(orgId: String) async -> String? {
        guard let semesterRepository else { return nil }
        let semesters = await (try? semesterRepository.all(forOrgId: orgId)) ?? []
        return semesters.first(where: { $0.isCurrent })?.id
    }

    /// Loads the **next** three events – from now up to 14 days into the
    /// future. "No events today" is semantically too narrow (on the weekend
    /// all students would have an empty widget). Cache-first → server sync
    /// → cache re-read. Without the sync the widget only ever reflects the
    /// schedule tab's last sync; a cold start with no prior schedule visit
    /// would show nothing.
    private func loadUpcomingEvents(orgId: String, repo: any EventRepository, force: Bool) async {
        let calendar = Calendar.current
        let from = Date()
        let to = calendar.date(byAdding: .day, value: 14, to: from) ?? from
        await self.refreshTopEvents(range: from ... to, orgId: orgId, repo: repo)
        // Home cover only needs the personal feed (`users/{me}/events`)
        // for the "Today" widget. The full per-course aggregation
        // (~19+ requests, several seconds) runs lazily
        // when the user opens the events tab. `force=true` from
        // pull-to-refresh still goes through here; the user can also
        // pull on the events tab to refresh the full aggregation.
        guard let eventSyncService else { return }
        await eventSyncService.syncUserFeedOnly(orgId: orgId, force: force)
        await self.refreshTopEvents(range: from ... to, orgId: orgId, repo: repo)
    }

    /// Top 3 newest news across the user's whole org – global
    /// (`seminarId == nil`) AND course-bound, mixed. In real Stud.IP usage
    /// almost every announcement is course-bound, so the previous
    /// `seminarId == nil`-only filter dropped the home widget to permanently
    /// empty for typical users. Cache-first → shared aggregator → cache
    /// re-read so news lands here even before the user opens the
    /// Announcements tab.
    private func loadAnnouncements(orgId: String, repo: any AnnouncementRepository, force: Bool) async {
        await self.refreshTopAnnouncements(orgId: orgId, repo: repo)
        // Same read → sync → re-read pattern as `loadUpcomingEvents`.
        // Cold-start path uses `syncUserFeedOnly` (one HTTP request)
        // instead of the full per-course aggregation (~20 requests,
        // several seconds). Full aggregation runs when the user opens
        // the announcements tab.
        guard let announcementSyncService else { return }
        await announcementSyncService.syncUserFeedOnly(orgId: orgId, force: force)
        await self.refreshTopAnnouncements(orgId: orgId, repo: repo)
    }

    /// Top 3 *newest* files (server authority via `mkdate desc`), not
    /// "last opened":
    ///   1. Cache-first read – show something immediately.
    ///   2. Optional server sync via `FileRefSyncService` (per-session
    ///      dedup lives in the service itself – see
    ///      `FileRefSyncService.syncedSemesters`).
    ///   3. Cache re-read so the widget shows fresh server files.
    /// The background refresh keeps the cache warm between launches; this
    /// is the path for opening home before that refresh has run.
    private func loadRecentFiles(orgId: String, force: Bool) async {
        guard let fileRefRepository else { return }
        await self.refreshRecentFiles(orgId: orgId, repo: fileRefRepository)

        // The file sync walks folders and files of every course in the
        // semester, which can take more than a minute with many courses.
        // Pull-to-refresh does not wait for it – it runs in the
        // background and the widget re-reads the cache when it lands. The
        // cold-start path skips it, except once after a sign-in, see
        // `loadFilesAfterSignIn`; the first Files-Tab visit triggers the
        // same sync via `AllFilesByCourseViewModel.load`.
        guard force else { return }
        self.startFileSync(orgId: orgId, force: true)
    }

    /// Fetches the files once in the background when none were ever fetched
    /// for this institution, so the files tile is not empty until the first
    /// visit of the files tab. Later cold starts show the cache. The sync
    /// needs the course list, so it waits for `courses`.
    func loadFilesAfterSignIn(courses: Task<Void, Never>) async {
        guard let sessionRepository, let fileRefSyncService,
              HomeLayoutRepository.shared.visibleSlots().contains(.recentFiles),
              let session = try? await sessionRepository.loadCurrentSession(),
              await fileRefSyncService.isFirstRun(orgId: session.orgId)
        else { return }
        self.startFileSync(orgId: session.orgId, force: false, after: courses)
        await self.fileSyncTask?.value
    }

    private func startFileSync(orgId: String, force: Bool, after courses: Task<Void, Never>? = nil) {
        guard self.fileSyncTask == nil else { return }
        self.state.isLoadingFiles = true
        self.fileSyncTask = Task { [weak self] in
            defer {
                self?.state.isLoadingFiles = false
                self?.fileSyncTask = nil
            }
            await courses?.value
            await self?.syncSemesterFiles(orgId: orgId, force: force)
        }
    }

    /// Pulls the current semester's files and refreshes the widget from the
    /// cache afterwards. Nobody waits for it, see above.
    private func syncSemesterFiles(orgId: String, force: Bool) async {
        guard let fileRefRepository, let fileRefSyncService, let semesterRepository else { return }
        // The semester cache may be empty if the courses tab's semester sync
        // has not run yet. Hit the dedicated service first so the file sync
        // below has a `semesterId` to work with.
        var semesters = await (try? semesterRepository.all(forOrgId: orgId)) ?? []
        if semesters.isEmpty, let semesterSyncService {
            _ = await semesterSyncService.sync(orgId: orgId)
            semesters = await (try? semesterRepository.all(forOrgId: orgId)) ?? []
        }
        let current = semesters.first(where: { $0.isCurrent }) ?? semesters.last
        guard let semesterId = current?.id else { return }
        _ = await fileRefSyncService.syncSemester(orgId: orgId, semesterId: semesterId, force: force)
        await self.refreshRecentFiles(orgId: orgId, repo: fileRefRepository)
    }

    /// Top 5 unread messages – cache-first, then optional server sync
    /// (inbox + outbox in parallel), then cache re-read. Without the sync
    /// the widget would only reflect the inbox tab's last sync, leaving
    /// the overview empty on cold start before the user opens the inbox.
    private func loadUnreadMessages(orgId: String, session: SessionState, force: Bool) async {
        guard let messageRepository else { return }
        await self.refreshTopUnreadMessages(orgId: orgId, session: session, repo: messageRepository)
        // Service-level in-flight dedup shares work with the
        // MainTabView fanout.
        guard let messageSyncService else { return }
        _ = await messageSyncService.syncAggregated(orgId: orgId, force: force)
        await self.refreshTopUnreadMessages(orgId: orgId, session: session, repo: messageRepository)
    }

    /// Cache read helper for the "Letzte Nachrichten" widget. Pulls
    /// every message for the org from the cache, filters out the
    /// user's own sent messages, already-read ones and those from
    /// hidden senders (`HiddenAuthorsStore`), sorts by
    /// `mkdate desc`, and keeps the top 5 in
    /// `state.topUnreadMessages`. Called twice per `load`: once for
    /// the cache-first display, once after `syncAggregated` refreshed
    /// the cache.
    private func refreshTopUnreadMessages(
        orgId: String,
        session: SessionState,
        repo: any MessageRepository
    ) async {
        let allMessages = await (try? repo.all(forOrgId: orgId)) ?? []
        let me = await resolveCurrentUserId(orgId: orgId, session: session)
        let unread = Self.unreadInbox(
            allMessages,
            currentUserId: me,
            hiddenSenderIds: HiddenAuthorsStore.hiddenIds(forOrgId: orgId)
        )
        self.state.totalUnreadMessagesCount = unread.count
        // Cap is 3 so the
        // widget never paints more rows than its sibling
        // announcements widget. The header badge surfaces the
        // overflow when `totalUnreadMessagesCount > 3`.
        self.state.topUnreadMessages = Array(unread.prefix(3))
    }

    /// Unread messages someone else sent, newest first, without those of
    /// `hiddenSenderIds`.
    static func unreadInbox(_ messages: [Message], currentUserId: String?, hiddenSenderIds: Set<String>) -> [Message] {
        messages
            .filter { !$0.isRead && $0.senderId != currentUserId } // reason: logical NOT on Bool, not force-unwrap
            .filter { message in
                guard let sender = message.senderId else { return true }
                return hiddenSenderIds.contains(sender) == false
            }
            .sorted { $0.mkdate > $1.mkdate }
    }

    /// Runs the semester file sync outside pull-to-refresh; nil when idle.
    private var fileSyncTask: Task<Void, Never>?

    /// Counts pull-to-refreshes, so a widget that loads its own data (the
    /// mensa) reloads along.
    private(set) var refreshCount = 0

    /// Pull-to-refresh entry point. Passes `force: true` down the
    /// chain; the file-ref service clears its per-session slot for
    /// the affected semester, the announcement / event / message
    /// services skip their 60 s cooldown. Used by `.refreshable` on
    /// the home cover.
    func refresh() async {
        self.refreshCount += 1
        await self.load(force: true)
    }

    /// Cache read helper for events – pulls the next-N-days events from
    /// the local cache, sorts by `start` asc, and keeps the top 3 in
    /// `state.todayEvents`. Called twice per `load`: once for the
    /// cache-first display, once after `syncAggregated` refreshed the
    /// cache.
    private func refreshTopEvents(
        range: ClosedRange<Date>,
        orgId: String,
        repo: any EventRepository
    ) async {
        let upcoming = await (try? repo.inRange(range, orgId: orgId)) ?? []
        self.state.todayEvents = Array(
            upcoming.sorted { $0.start < $1.start }.prefix(3)
        )
    }

    /// Re-reads the per-org announcement read-id set and refreshes the
    /// home widget's unread count without touching the network. Called
    /// from `HomeCoverView` when `AnnouncementsViewModel` posts
    /// `AnnouncementReadStateStore.readStateDidChangeNotification` (mark-as-read inside the tab
    /// would otherwise leave the cover counter stale until the next
    /// `.onAppear` – i.e. until the user switches tabs).
    func refreshAnnouncementReadStateFromCache() async {
        guard let announcementRepository,
              let sessionRepository,
              let session = try? await sessionRepository.loadCurrentSession()
        else { return }
        await self.refreshTopAnnouncements(
            orgId: session.orgId,
            repo: announcementRepository
        )
    }

    /// Cache read helper for announcements – pulls all news for the
    /// org from the local cache, sorts by `chdate desc`, and keeps the
    /// top 3 in `state.topAnnouncements`. Called twice per `load`:
    /// once for the cache-first display, once after `syncAggregated`
    /// refreshed the cache.
    private func refreshTopAnnouncements(
        orgId: String,
        repo: any AnnouncementRepository
    ) async {
        let cached = await (try? repo.all(forOrgId: orgId)) ?? []
        // Read-state lives in `UserDefaults` per org – owned by
        // `AnnouncementsViewModel`. Filter out items the user has
        // already opened so the home widget reads as "New
        // announcements", not "latest 3 announcements by date".
        let readIds = AnnouncementReadStateStore.loadReadIds(forOrgId: orgId)
        let unread = cached
            // Stud.IP hands out news past their publication end; the widget
            // shows what is still valid.
            .filter { $0.isExpired == false && readIds.contains($0.id) == false }
            .sorted { $0.chdate > $1.chdate }
        self.state.totalUnreadAnnouncementsCount = unread.count
        self.state.topAnnouncements = Array(unread.prefix(3))
    }

    /// Populates `state.lecturerCourseIds` by paginating over
    /// `/users/<userId>/course-memberships` and keeping every row
    /// with `permission == "dozent"`. The route doesn't accept
    /// `filter[permission]` (verified live – HTTP 400
    /// "Filter parameter permission is not allowed"), so the filter
    /// runs client-side. Cheap in practice: a teaching lecturer
    /// usually has well under a hundred memberships.
    /// Failure-mode is "set stays empty" → strip simply doesn't
    /// render. We never throw out of here; pinned cards stay
    /// usable.
    private func refreshLecturerCourseIds(orgId: String) async {
        guard let factory = self.jsonApiClientFactory else { return }
        let client: JsonApiClient
        do {
            client = try await factory.make(forOrgId: orgId)
        } catch {
            Self.logger.debug(
                "lecturer-ids: client provider failed: \(error.localizedDescription, privacy: .public)"
            )
            return
        }

        var ids: Set<String> = []
        do {
            let memberships = try await client.ownCourseMemberships()
            for membership in memberships where membership.permission == "dozent" {
                if let cid = OwnCourseMembershipIndex.courseId(fromMembershipId: membership.id) { ids.insert(cid) }
            }
        } catch is CancellationError {
            return
        } catch {
            Self.logger.debug(
                "lecturer-ids: memberships fetch skipped: \(error.localizedDescription, privacy: .public)"
            )
            return
        }
        self.state.lecturerCourseIds = ids
    }

    /// Cache read helper. Called twice per `load`: once for the
    /// cache-first display, once after the server sync (fresh data).
    private func refreshRecentFiles(
        orgId: String,
        repo: any FileRefRepository
    ) async {
        let recent = await (try? repo.recentlyProvided(
            orgId: orgId,
            limit: 3
        )) ?? []
        self.state.recentFiles = recent.map { ref in
            HomeRecentFile(
                id: ref.id,
                title: ref.name,
                mimeType: ref.mimeType,
                openedAt: ref.mkdate
            )
        }
    }

    /// Returns the user ID of the logged-in user for the
    /// sent-vs-inbox filter in the top-5-unread slot. Prefers the
    /// `UserProfile` cache (filled after `/users/me` sync); falls back
    /// to the `subClaim` from the `SessionState`.
    private func resolveCurrentUserId(
        orgId: String,
        session: SessionState
    ) async -> String? {
        if let userProfileRepository,
           let profile = try? await userProfileRepository.find(forOrgId: orgId) {
            return profile.id
        }
        return session.subClaim
    }
}
