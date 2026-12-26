//
//  AllFilesByCourseViewModel.swift
//  App / Features / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Files tab root: full list of all available files of the current
//  semester, clustered in blocks per providing course.
//
//  Course folders stay reachable by drill-down – the course-title
//  block headers are
//  tappable and push `.courseRoot(...)` onto the NavigationStack.
//

import Foundation
import Observation
import OSLog
import StudIpCore
import StudIpPlatform

/// Guard against a runaway cache, far above what a course of study
/// collects: the semester filter runs on the loaded files, so a cut would
/// empty the older semesters. The view shows each course cropped.
private let allFilesLimit: Int = 20_000

/// Synthetic bucket-ID sentinel for FileRefs without a course range
/// (personal area). Displayed in the view as the "personal" block.
private let allFilesPersonalGroupId: String = "__personal__"

/// State holder for ``AllFilesByCourseView``.
@Observable
@MainActor
final class AllFilesByCourseViewModel {
    /// Block in the full list. `.id` = course ID or
    /// `allFilesPersonalGroupId`. `.courseRef` is `nil` for the
    /// personal block; otherwise it contains course ID + title, which
    /// the view uses for the drill-down.
    struct Group: Identifiable, Hashable {
        let id: String
        let title: String
        let courseRef: CourseRef?
        let files: [FileRef]
    }

    struct CourseRef: Hashable {
        let id: String
        let title: String
    }

    var loadedFiles: [FileRef] = []
    var availableSemesters: [Semester] = []
    var selectedSemesterId: String?

    var currentUserId: String?
    var currentUserDisplayName: String?

    var isLoading: Bool = false

    private let fileRefRepository: (any FileRefRepository)?
    private let folderRepository: (any FolderRepository)?
    private let courseRepository: (any CourseRepository)?
    private let semesterRepository: (any SemesterRepository)?
    private let userProfileRepository: (any UserProfileRepository)?
    private let sessionRepository: (any SessionStateRepository)?
    private let jsonApiClientFactory: JsonApiClientFactory?
    /// When present, the central sync service replaces the previously
    /// inlined `syncSemesterCourseFiles` path. `nil` in previews +
    /// older DI callers.
    private let fileRefSyncService: FileRefSyncService?

    private var fileToCourse: [String: String] = [:]
    private var fileToSemester: [String: String] = [:]
    private var courseTitles: [String: String] = [:]

    // Per-session dedup of which semesters have been synced lives in
    // `FileRefSyncService` (StudIpCore) – the service is shared with
    // `HomeCoverViewModel`, so a sync triggered by Home is also
    // visible to Files (and vice versa). A per-VM set made a tab
    // switch fire a second full pull; the service-level set fixes that.

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "feat.files.all_by_course"
    )

    init(
        fileRefRepository: any FileRefRepository,
        folderRepository: any FolderRepository,
        courseRepository: any CourseRepository,
        semesterRepository: any SemesterRepository,
        userProfileRepository: any UserProfileRepository,
        sessionStateRepository: any SessionStateRepository,
        jsonApiClientFactory: JsonApiClientFactory? = nil,
        fileRefSyncService: FileRefSyncService? = nil
    ) {
        self.fileRefRepository = fileRefRepository
        self.folderRepository = folderRepository
        self.courseRepository = courseRepository
        self.semesterRepository = semesterRepository
        self.userProfileRepository = userProfileRepository
        self.sessionRepository = sessionStateRepository
        self.jsonApiClientFactory = jsonApiClientFactory
        self.fileRefSyncService = fileRefSyncService
    }

    /// Preview init.
    init(
        loadedFiles: [FileRef] = [],
        availableSemesters: [Semester] = [],
        selectedSemesterId: String? = nil,
        currentUserDisplayName: String? = nil
    ) {
        self.loadedFiles = loadedFiles
        self.availableSemesters = availableSemesters
        self.selectedSemesterId = selectedSemesterId
        self.currentUserDisplayName = currentUserDisplayName
        self.fileRefRepository = nil
        self.folderRepository = nil
        self.courseRepository = nil
        self.semesterRepository = nil
        self.userProfileRepository = nil
        self.sessionRepository = nil
        self.jsonApiClientFactory = nil
        self.fileRefSyncService = nil
    }

    // MARK: - Load path

    /// Shows the cache, then syncs the selected semester. A semester is
    /// pulled once per app session; `force` (pull-to-refresh) pulls again.
    func load(force: Bool = false) async {
        guard
            let fileRefRepository,
            let folderRepository,
            let courseRepository,
            let semesterRepository,
            let sessionRepository
        else { return }
        guard let session = try? await sessionRepository.loadCurrentSession() else {
            return
        }

        self.isLoading = true
        defer { isLoading = false }

        let orgId = session.orgId

        // 1) Cache first – immediate display, then server sync.
        await self.refreshFromCache(
            orgId: orgId,
            fileRefRepository: fileRefRepository,
            folderRepository: folderRepository,
            courseRepository: courseRepository,
            semesterRepository: semesterRepository
        )

        // User profile for the "my files" card. Independent of the
        // server sync because it is purely cache-based.
        if let profile = try? await userProfileRepository?.find(forOrgId: orgId) {
            self.currentUserId = profile.id
            self.currentUserDisplayName = profile.formattedName
        } else {
            self.currentUserId = session.subClaim
            self.currentUserDisplayName = nil
        }

        // 2) Server sync. Performance: only the **current semester**
        // on the first `load()`. Other semesters are synced only when
        // the user switches to them in the picker (see
        // `selectSemester(_:)`). That keeps the tab-open latency at
        // O(courses-in-semester) round trips – typically 3–6 courses
        // instead of all the dormant ones from earlier semesters.
        //
        // The sync path lives in the central ``FileRefSyncService``
        // (StudIpCore), not inline. That way the files tab, the home
        // cover widget, and the background sync service share exactly
        // one code path – no duplication.
        if let fileRefSyncService,
           let semesterId = selectedSemesterId {
            // Service-level per-session dedup handles repeated calls
            // – first caller wins, the rest are session-skip no-ops.
            _ = await fileRefSyncService.syncSemester(
                orgId: orgId,
                semesterId: semesterId,
                force: force
            )

            // 3) Reload from the freshly populated cache.
            await self.refreshFromCache(
                orgId: orgId,
                fileRefRepository: fileRefRepository,
                folderRepository: folderRepository,
                courseRepository: courseRepository,
                semesterRepository: semesterRepository
            )
        }
    }

    /// Reads the current cache + resolver output and fills the
    /// UI-bound properties. Called twice per `load()` (cache first +
    /// after server sync) so the user sees something as early as
    /// possible.
    private func refreshFromCache(
        orgId: String,
        fileRefRepository: any FileRefRepository,
        folderRepository: any FolderRepository,
        courseRepository: any CourseRepository,
        semesterRepository: any SemesterRepository
    ) async {
        let files = await (try? fileRefRepository.recentlyProvided(
            orgId: orgId,
            limit: allFilesLimit
        )) ?? []
        self.loadedFiles = files

        let resolution = await RecentFilesContextResolver.resolve(
            files: files,
            orgId: orgId,
            folderRepository: folderRepository,
            courseRepository: courseRepository,
            semesterRepository: semesterRepository
        )
        self.fileToCourse = resolution.fileToCourse
        self.fileToSemester = resolution.fileToSemester
        self.courseTitles = resolution.courseTitles

        // The semesters of the user's courses, not only those with cached
        // files: with an empty file cache there is still one to sync.
        var semestersById = resolution.semestersById
        let courses = await (try? courseRepository.all(forOrgId: orgId)) ?? []
        for semesterId in Set(courses.compactMap(\.semesterId)) where semestersById[semesterId] == nil {
            semestersById[semesterId] = try? await semesterRepository.find(id: semesterId, orgId: orgId)
        }
        let semesters = semestersById.values.sorted(by: Semester.chronological)
        self.availableSemesters = semesters

        if self.selectedSemesterId == nil {
            if let current = semesters.first(where: { $0.isCurrent }) {
                self.selectedSemesterId = current.id
            } else {
                self.selectedSemesterId = semesters.last?.id
            }
        }
    }

    // File sync lives in the central ``FileRefSyncService`` from
    // StudIpCore. That way
    // the files tab, the home cover widget, and background sync
    // share exactly one code path – no duplication.

    func selectSemester(_ id: String?) {
        self.selectedSemesterId = id
        // Lazy sync on semester switch: fetches the course files
        // exactly for the new semester, once per app session.
        // Reactive via the `Task { await load() }` pattern so the
        // picker switches immediately (cache data directly visible)
        // and the API sync follows in the background.
        //
        // Sync path is centralized via ``FileRefSyncService``.
        guard
            let id,
            let fileRefSyncService,
            let courseRepository,
            let folderRepository,
            let fileRefRepository,
            let semesterRepository,
            let sessionRepository
        else { return }
        Task {
            guard let session = try? await sessionRepository.loadCurrentSession() else {
                return
            }
            self.isLoading = true
            defer { isLoading = false }
            // Service-level dedup handles "already synced this
            // session" – switching semesters back and forth is cheap.
            _ = await fileRefSyncService.syncSemester(
                orgId: session.orgId,
                semesterId: id
            )
            await self.refreshFromCache(
                orgId: session.orgId,
                fileRefRepository: fileRefRepository,
                folderRepository: folderRepository,
                courseRepository: courseRepository,
                semesterRepository: semesterRepository
            )
        }
    }

    // MARK: - Grouping (computed)

    /// ``groupedFiles`` narrowed by the search text.
    func visibleGroups(searchText: String) -> [Group] {
        Self.filter(self.groupedFiles, searchText: searchText)
    }

    /// Search filter across groups. A group whose title matches keeps all
    /// its files (the user wants that course); otherwise only files whose
    /// name matches survive, and groups without a match are dropped. An
    /// empty search passes the groups through unchanged.
    static func filter(_ groups: [Group], searchText: String) -> [Group] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.isEmpty == false else { return groups }
        let needle = trimmed.localizedLowercase
        return groups.compactMap { group in
            if group.title.localizedLowercase.contains(needle) {
                return group
            }
            let matches = group.files.filter { $0.name.localizedLowercase.contains(needle) }
            guard matches.isEmpty == false else { return nil }
            return Group(id: group.id, title: group.title, courseRef: group.courseRef, files: matches)
        }
    }

    /// Returns the FileRefs of the selected semester as course
    /// blocks. Block order: block with the newest file first.
    ///
    /// **Strict semester filter:** when `selectedSemesterId` is `nil`
    /// (semester resolution hasn't run yet, e.g. between the first
    /// cache-read and the per-file Folder→Course→Semester join) we
    /// return an empty list rather than the unfiltered union, which
    /// would briefly expose every cached file across all semesters
    /// during that window. Once
    /// `refreshFromCache` lands a real `selectedSemesterId`, the
    /// VM re-renders with the filtered slice.
    var groupedFiles: [Group] {
        guard let selectedSemesterId else { return [] }
        let filtered = self.loadedFiles.filter { fileRef in
            self.fileToSemester[fileRef.id] == selectedSemesterId
        }
        guard filtered.isEmpty == false else { return [] }

        var bucket: [String: [FileRef]] = [:]
        for file in filtered {
            let key = self.fileToCourse[file.id] ?? allFilesPersonalGroupId
            bucket[key, default: []].append(file)
        }
        for key in bucket.keys {
            bucket[key]?.sort { $0.mkdate > $1.mkdate }
        }

        let personalLabel = String(localized: "feat.files.recent.semester.personal")
        return bucket.keys
            .sorted { lhs, rhs in
                let lhsNewest = bucket[lhs]?.first?.mkdate ?? .distantPast
                let rhsNewest = bucket[rhs]?.first?.mkdate ?? .distantPast
                return lhsNewest > rhsNewest
            }
            .map { key in
                if key == allFilesPersonalGroupId {
                    return Group(
                        id: key,
                        title: personalLabel,
                        courseRef: nil,
                        files: bucket[key] ?? []
                    )
                }
                let title = self.courseTitles[key] ?? key
                return Group(
                    id: key,
                    title: title,
                    courseRef: CourseRef(id: key, title: title),
                    files: bucket[key] ?? []
                )
            }
    }
}
