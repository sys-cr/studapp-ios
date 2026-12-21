//
//  RecentFilesOverviewViewModel.swift
//  App / Features / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  State holder for the recent files overview view.
//
//  Aggregates three (later four) sections from the
//  ``FileRefRepository``:
//    1. Recently opened  (`recentlyOpened`)
//    2. Recently provided  (`recentlyProvided`)
//    3. Uploaded by me  (`uploadedByMe`)
//
//  Pre-fetch limit: 3 per section. Tap on a section header opens
//  the chronological full list (``RecentFilesListView``).
//

import Foundation
import Observation
import OSLog
import StudIpCore

/// Identifies a section in the recent files overview. Used as a
/// `Hashable` path item when the user navigates from the overview
/// to the chronological full list.
enum RecentFilesSection: String, Hashable, CaseIterable, Identifiable {
    case opened
    case provided
    case uploadedByMe
    case personal

    var id: String {
        rawValue
    }
}

/// Current data state of the overview.
struct RecentFilesOverviewState: Equatable {
    var opened: [FileRef] = []
    var provided: [FileRef] = []
    var uploadedByMe: [FileRef] = []
    var personal: [FileRef] = []

    /// Map FileRef ID → context title (course title or the
    /// localized "personal" fallback). Shown as the 3rd line in the
    /// row.
    var contextTitleByFileId: [String: String] = [:]

    /// Logged-in user ID – needed for the `uploadedByMe` and
    /// `personal` sections. `nil` as long as the `/users/me` sync
    /// has not yet run – the sections then stay visible with an
    /// empty state.
    var currentUserId: String?
}

/// View model for ``RecentFilesOverviewView``.
@Observable
@MainActor
final class RecentFilesOverviewViewModel {
    /// Number of items per section in the overview. The full list
    /// (``RecentFilesListView``) uses a larger cap.
    static let previewLimit: Int = 3

    var state = RecentFilesOverviewState()
    var isLoading = false

    private let fileRefRepository: (any FileRefRepository)?
    private let folderRepository: (any FolderRepository)?
    private let courseRepository: (any CourseRepository)?
    private let userProfileRepository: (any UserProfileRepository)?
    private let sessionRepository: (any SessionStateRepository)?

    private static let logger = Logger(
        subsystem: "de.studapp2.open",
        category: "feat.files.recent_overview"
    )

    /// Production init with dependency injection.
    init(
        fileRefRepository: any FileRefRepository,
        folderRepository: any FolderRepository,
        courseRepository: any CourseRepository,
        userProfileRepository: any UserProfileRepository,
        sessionStateRepository: any SessionStateRepository
    ) {
        self.fileRefRepository = fileRefRepository
        self.folderRepository = folderRepository
        self.courseRepository = courseRepository
        self.userProfileRepository = userProfileRepository
        self.sessionRepository = sessionStateRepository
    }

    /// Preview init. ``load()`` is a no-op.
    init(initialState: RecentFilesOverviewState) {
        self.state = initialState
        self.fileRefRepository = nil
        self.folderRepository = nil
        self.courseRepository = nil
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
        let limit = Self.previewLimit

        async let openedTask = await (try? fileRefRepository.recentlyOpened(orgId: orgId, limit: limit)) ?? []
        async let providedTask = await (try? fileRefRepository.recentlyProvided(orgId: orgId, limit: limit)) ?? []
        async let userIdTask = self.resolveCurrentUserId(orgId: orgId)

        let opened = await openedTask
        let provided = await providedTask
        let userId = await userIdTask

        let uploaded: [FileRef]
        let personal: [FileRef]
        if let userId {
            async let uploadedTask = await (try? fileRefRepository.uploadedByMe(
                userId: userId,
                orgId: orgId,
                limit: limit
            )) ?? []
            async let personalTask = await (try? fileRefRepository.personalFiles(
                userId: userId,
                orgId: orgId,
                limit: limit
            )) ?? []
            uploaded = await uploadedTask
            personal = await personalTask
        } else {
            uploaded = []
            personal = []
        }

        let allFiles = opened + provided + uploaded + personal
        let contextTitles = await resolveContextTitles(for: allFiles, orgId: orgId)

        self.state = RecentFilesOverviewState(
            opened: opened,
            provided: provided,
            uploadedByMe: uploaded,
            personal: personal,
            contextTitleByFileId: contextTitles,
            currentUserId: userId
        )
    }

    /// Joins FileRef → Folder → (course or "personal"). Returns a
    /// context title per FileRef that is shown as the 3rd line in
    /// the row (course title for `rangeType == "courses"`,
    /// otherwise the localized "personal").
    private func resolveContextTitles(
        for files: [FileRef],
        orgId: String
    ) async -> [String: String] {
        guard
            let folderRepository,
            let courseRepository,
            files.isEmpty == false
        else { return [:] }

        let resolution = await RecentFilesContextResolver.resolve(
            files: files,
            orgId: orgId,
            folderRepository: folderRepository,
            courseRepository: courseRepository
        )

        let personalLabel = String(localized: "feat.files.recent.semester.personal")
        var titles: [String: String] = [:]
        for file in files {
            if let courseId = resolution.fileToCourse[file.id],
               let title = resolution.courseTitles[courseId] {
                titles[file.id] = title
            } else {
                titles[file.id] = personalLabel
            }
        }
        return titles
    }

    /// Returns the logged-in user ID for the `uploadedByMe`
    /// section. Prefers the `UserProfile` cache (filled after
    /// `/users/me` sync); falls back to the `subClaim` from
    /// `SessionState` (OIDC sub).
    private func resolveCurrentUserId(orgId: String) async -> String? {
        if let userProfileRepository,
           let profile = try? await userProfileRepository.find(forOrgId: orgId) {
            return profile.id
        }
        if let session = try? await sessionRepository?.loadCurrentSession() {
            return session.subClaim
        }
        return nil
    }
}
