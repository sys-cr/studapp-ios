//
//  RecentFilesListViewModel.swift
//  App / Features / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  ViewModel for ``RecentFilesListView``. Loads the full list per
//  section, builds the semester index, and exposes contextual grouping
//  per providing course.
//
//  Kept in a separate file so the view file stays under the 500-LoC
//  cap.
//

import Foundation
import Observation
import OSLog
import StudIpCore

/// Hard limit of the full list per section. Avoids memory spikes
/// when the cache is unusually full.
private let listLimit: Int = 100

/// Synthetic semester-ID sentinel for FileRefs without a course
/// range (e.g. personal files). Displayed as "personal" in the
/// picker UI.
let personalSemesterId: String = "__personal__"

/// Synthetic group key for files without a course range. Equal to
/// `personalSemesterId` so the picker and block headers share the
/// same logic.
let personalGroupId: String = personalSemesterId

/// VM for ``RecentFilesListView``. One per `Section`.
@Observable
@MainActor
final class RecentFilesListViewModel {
    /// Picker entry – a semester from the cache **or** the synthetic
    /// "personal" entry (`personalSemesterId`).
    struct SemesterOption: Hashable, Identifiable {
        var id: String
        var title: String
        var isCurrent: Bool
    }

    /// Block in the grouped full list – either a course (`id` =
    /// course ID, `title` = course title) or the personal bucket
    /// (`id` = ``personalGroupId``, `title` = localized "personal").
    /// Block order: by the newest file inside the block (`mkdate` or
    /// `lastOpenedAt`) descending – the block whose top file is newest
    /// comes first.
    struct FileGroup: Identifiable, Hashable {
        let id: String
        let title: String
        let files: [FileRef]
    }

    let section: RecentFilesSection

    /// Fully loaded FileRefs of the section, sorted by date
    /// criterion (descending). Filled on the first `load()` and
    /// kept stable afterwards.
    var loadedFiles: [FileRef] = []

    /// Visible list after applying the semester filter.
    var visibleFiles: [FileRef] = []

    /// Available semesters for the picker.
    var availableSemesters: [SemesterOption] = []

    /// Currently selected semester (`nil` = "all semesters").
    var selectedSemesterId: String?

    var isLoading = false

    private let fileRefRepository: (any FileRefRepository)?
    private let folderRepository: (any FolderRepository)?
    private let courseRepository: (any CourseRepository)?
    private let semesterRepository: (any SemesterRepository)?
    private let userProfileRepository: (any UserProfileRepository)?
    private let sessionRepository: (any SessionStateRepository)?

    /// Map FileRef ID → semester ID (or `personalSemesterId`).
    /// Precomputed on `load()` so `applyFilter()` can filter
    /// synchronously.
    private var fileToSemester: [String: String] = [:]

    /// Map FileRef ID → course ID. Feeds the contextual course
    /// grouping in the full list ("cluster file list by providing
    /// course in blocks"). FileRefs without a course range have no
    /// entry here and land in the `personalGroupId` bucket.
    private var fileToCourse: [String: String] = [:]

    /// Map course ID → course title – for the block headers.
    private var courseTitles: [String: String] = [:]

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "feat.files.recent_list"
    )

    /// Production init.
    init(
        section: RecentFilesSection,
        fileRefRepository: any FileRefRepository,
        folderRepository: any FolderRepository,
        courseRepository: any CourseRepository,
        semesterRepository: any SemesterRepository,
        userProfileRepository: any UserProfileRepository,
        sessionStateRepository: any SessionStateRepository
    ) {
        self.section = section
        self.fileRefRepository = fileRefRepository
        self.folderRepository = folderRepository
        self.courseRepository = courseRepository
        self.semesterRepository = semesterRepository
        self.userProfileRepository = userProfileRepository
        self.sessionRepository = sessionStateRepository
    }

    /// Preview init.
    init(
        section: RecentFilesSection,
        loadedFiles: [FileRef],
        availableSemesters: [SemesterOption] = [],
        selectedSemesterId: String? = nil
    ) {
        self.section = section
        self.loadedFiles = loadedFiles
        self.visibleFiles = loadedFiles
        self.availableSemesters = availableSemesters
        self.selectedSemesterId = selectedSemesterId
        self.fileRefRepository = nil
        self.folderRepository = nil
        self.courseRepository = nil
        self.semesterRepository = nil
        self.userProfileRepository = nil
        self.sessionRepository = nil
    }

    // MARK: - Load path

    func load() async {
        guard
            let fileRefRepository,
            let sessionRepository
        else {
            return
        }
        guard let session = try? await sessionRepository.loadCurrentSession() else {
            return
        }

        self.isLoading = true
        defer { isLoading = false }

        let orgId = session.orgId

        let files: [FileRef]
        switch self.section {
        case .opened:
            files = await (try? fileRefRepository.recentlyOpened(orgId: orgId, limit: listLimit)) ?? []
        case .provided:
            files = await (try? fileRefRepository.recentlyProvided(orgId: orgId, limit: listLimit)) ?? []
        case .uploadedByMe:
            let userId = await resolveCurrentUserId(orgId: orgId)
            if let userId {
                files = await (try? fileRefRepository.uploadedByMe(
                    userId: userId,
                    orgId: orgId,
                    limit: listLimit
                )) ?? []
            } else {
                files = []
            }
        case .personal:
            let userId = await resolveCurrentUserId(orgId: orgId)
            if let userId {
                files = await (try? fileRefRepository.personalFiles(
                    userId: userId,
                    orgId: orgId,
                    limit: listLimit
                )) ?? []
            } else {
                files = []
            }
        }

        self.loadedFiles = files
        await self.rebuildSemesterIndex(orgId: orgId)
        self.applyFilter()
    }

    /// Toggles the semester filter.
    func selectSemester(_ id: String?) {
        self.selectedSemesterId = id
        self.applyFilter()
    }

    // MARK: - Internals

    private func resolveCurrentUserId(orgId: String) async -> String? {
        if let userProfileRepository,
           let profile = try? await userProfileRepository.find(forOrgId: orgId) {
            return profile.id
        }
        return try? await self.sessionRepository?.loadCurrentSession()?.subClaim
    }

    /// Joins FileRef → Folder → (course range-type filter) → Semester.
    /// Builds the `fileToSemester` map and the picker options.
    private func rebuildSemesterIndex(orgId: String) async {
        guard
            let folderRepository,
            let courseRepository,
            let semesterRepository
        else { return }

        // Shared resolver – walks the parent chain up so FileRefs in
        // sub-sub-folders (Stud.IP does not populate `range-id`
        // reliably at every level) get correctly mapped to a course.
        let resolution = await RecentFilesContextResolver.resolve(
            files: self.loadedFiles,
            orgId: orgId,
            folderRepository: folderRepository,
            courseRepository: courseRepository,
            semesterRepository: semesterRepository
        )

        // Mirror the maps into the view state.
        var semesterMap: [String: String] = resolution.fileToSemester
        for file in self.loadedFiles where semesterMap[file.id] == nil {
            // Files without a course range / without a course
            // semester land in the "personal" bucket (picker +
            // block grouping).
            semesterMap[file.id] = personalSemesterId
        }
        self.fileToSemester = semesterMap
        self.fileToCourse = resolution.fileToCourse
        self.courseTitles = resolution.courseTitles

        // Build picker options.
        var options: [SemesterOption] = []
        let appearingSemesterIds: [String] = Array(Set(semesterMap.values))
        for sid in appearingSemesterIds where sid != personalSemesterId {
            if let s = resolution.semestersById[sid] {
                options.append(SemesterOption(
                    id: s.id,
                    title: s.title,
                    isCurrent: s.isCurrent
                ))
            }
        }
        options.sort { ($0.title) > ($1.title) }
        if appearingSemesterIds.contains(personalSemesterId) {
            options.append(SemesterOption(
                id: personalSemesterId,
                title: String(localized: "feat.files.recent.semester.personal"),
                isCurrent: false
            ))
        }
        self.availableSemesters = options

        // Default-pick the current semester on cold start (when
        // the picker hasn't been touched yet). Mirrors
        // `AllFilesByCourseViewModel.refreshFromCache` so both
        // file views land on the same semester at first paint
        // and the strict filter in `applyFilter()` has a value
        // to work with (otherwise the list would render empty
        // until the user manually opens the picker).
        if self.selectedSemesterId == nil {
            if let current = options.first(where: { $0.isCurrent }) {
                self.selectedSemesterId = current.id
            } else if let first = options.first(where: { $0.id != personalSemesterId }) {
                self.selectedSemesterId = first.id
            }
        }
    }

    private func applyFilter() {
        // Strict semester filter: no semester selected = nothing
        // shown (instead of the cross-semester union). Same
        // rationale as `AllFilesByCourseViewModel.groupedFiles` –
        // we never want the user to see "all my files ever" just
        // because the semester picker hasn't resolved yet.
        guard let selectedSemesterId else {
            self.visibleFiles = []
            return
        }
        self.visibleFiles = self.loadedFiles.filter { fileRef in
            self.fileToSemester[fileRef.id] == selectedSemesterId
        }
    }

    // MARK: - Grouping by providing course

    /// Date criterion for the sort order inside a block and for the
    /// block order. Mirrors the sort rule of the underlying repo
    /// method.
    private func sortDate(for fileRef: FileRef) -> Date {
        switch self.section {
        case .opened: fileRef.lastOpenedAt ?? .distantPast
        case .provided, .uploadedByMe,
             .personal: fileRef.mkdate
        }
    }

    /// Classifies a FileRef into a group key: course ID when the
    /// FileRef is mapped to a course via
    /// `folder.rangeType == "courses"`; otherwise ``personalGroupId``.
    private func groupKey(for fileRef: FileRef) -> String {
        if let courseId = fileToCourse[fileRef.id] {
            return courseId
        }
        return personalGroupId
    }

    /// Returns the `visibleFiles` as contextual blocks (files by
    /// providing course). For section `.personal` (all files are
    /// personal anyway) we return flat – no artificial "personal"
    /// bucket.
    var groupedVisibleFiles: [FileGroup] {
        guard !self.visibleFiles.isEmpty else { return [] }

        if self.section == .personal {
            return [FileGroup(
                id: personalGroupId,
                title: String(localized: "feat.files.recent.semester.personal"),
                files: self.visibleFiles
            )]
        }

        var bucket: [String: [FileRef]] = [:]
        for file in self.visibleFiles {
            bucket[self.groupKey(for: file), default: []].append(file)
        }
        for key in bucket.keys {
            bucket[key]?.sort { self.sortDate(for: $0) > self.sortDate(for: $1) }
        }

        let personalLabel = String(localized: "feat.files.recent.semester.personal")
        return bucket.keys
            .sorted { lhs, rhs in
                let lhsNewest = bucket[lhs]?.first.map(self.sortDate(for:)) ?? .distantPast
                let rhsNewest = bucket[rhs]?.first.map(self.sortDate(for:)) ?? .distantPast
                return lhsNewest > rhsNewest
            }
            .map { key in
                let title: String = if key == personalGroupId {
                    personalLabel
                } else {
                    self.courseTitles[key] ?? key
                }
                return FileGroup(id: key, title: title, files: bucket[key] ?? [])
            }
    }
}
