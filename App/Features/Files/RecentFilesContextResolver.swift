//
//  RecentFilesContextResolver.swift
//  App / Features / Files
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Shared helper for the "FileRef → providing course" resolution.
//
//  Used by both ``RecentFilesOverviewViewModel`` (context line per
//  row) and ``RecentFilesListViewModel`` (block grouping + semester
//  picker).
//
//  Robustness: Stud.IP populates `relationships.range` reliably on
//  root folders, but not always on every subfolder level. Therefore
//  we walk the parent chain up until a folder with
//  `rangeType == "courses"` is found – or the root is reached
//  (`parentId == nil`).
//

import Foundation
import StudIpCore

/// Shared resolver for "FileRef → providing course" joins.
enum RecentFilesContextResolver {
    /// Result of the join.
    struct Resolution {
        /// FileRef ID → course ID (only when a course was found).
        var fileToCourse: [String: String] = [:]
        /// Course ID → course title.
        var courseTitles: [String: String] = [:]
        /// FileRef ID → semester ID of the course (only when the
        /// course has a semester set).
        var fileToSemester: [String: String] = [:]
        /// Semester ID → semester (for picker title + isCurrent flag).
        var semestersById: [String: Semester] = [:]
    }

    /// Joins the given FileRefs against FolderRepository →
    /// CourseRepository → SemesterRepository.
    ///
    /// Algorithm:
    /// 1. Collect all distinct `folderId`s of the FileRefs.
    /// 2. Load the folders; for every folder with a set `parentId`
    ///    that is not in the map, collect the parent for the next
    ///    iteration. Maximum 8 iterations (defensive depth against
    ///    cycles and very deep trees).
    /// 3. For every FileRef: walk the `parentId` chain up until a
    ///    folder with `rangeType == "courses"` is found. Take its
    ///    `rangeId` as the course ID.
    /// 4. Load the distinct course IDs and semester IDs.
    static func resolve(
        files: [FileRef],
        orgId: String,
        folderRepository: any FolderRepository,
        courseRepository: any CourseRepository,
        semesterRepository: (any SemesterRepository)? = nil
    ) async -> Resolution {
        guard files.isEmpty == false else { return Resolution() }

        let folderById = await Self.buildFolderMap(
            seedIds: Set(files.map(\.folderId)),
            orgId: orgId,
            folderRepository: folderRepository
        )
        let fileToCourse = Self.mapFilesToCourses(files: files, folders: folderById)
        let (courseTitles, courseToSemester) = await Self.loadCourseTitlesAndSemesters(
            courseIds: Set(fileToCourse.values),
            orgId: orgId,
            courseRepository: courseRepository
        )
        let fileToSemester = Self.joinFilesToSemesters(
            fileToCourse: fileToCourse,
            courseToSemester: courseToSemester
        )
        let semestersById = await Self.loadSemesters(
            semesterIds: Set(courseToSemester.values),
            orgId: orgId,
            semesterRepository: semesterRepository
        )

        return Resolution(
            fileToCourse: fileToCourse,
            courseTitles: courseTitles,
            fileToSemester: fileToSemester,
            semestersById: semestersById
        )
    }

    /// Steps 1+2 – load each folder, then climb the `parentId` chain.
    /// Maximum 8 levels (defensive depth against cycles and very deep trees).
    private static func buildFolderMap(
        seedIds: Set<String>,
        orgId: String,
        folderRepository: any FolderRepository
    ) async -> [String: Folder] {
        var folderById: [String: Folder] = [:]
        var idsToFetch = seedIds
        var iterations = 0
        while idsToFetch.isEmpty == false, iterations < 8 {
            iterations += 1
            var nextLevel: Set<String> = []
            for id in idsToFetch where folderById[id] == nil {
                guard let folder = try? await folderRepository.find(id: id, orgId: orgId) else {
                    continue
                }
                folderById[id] = folder
                if let parentId = folder.parentId, folderById[parentId] == nil {
                    nextLevel.insert(parentId)
                }
            }
            idsToFetch = nextLevel
        }
        return folderById
    }

    /// Step 3 – for every FileRef, walk the parent chain up until a folder
    /// with `rangeType == "courses"` is found.
    private static func mapFilesToCourses(
        files: [FileRef],
        folders: [String: Folder]
    ) -> [String: String] {
        var fileToCourse: [String: String] = [:]
        for file in files {
            if let courseId = Self.findCourseId(forFolderId: file.folderId, in: folders) {
                fileToCourse[file.id] = courseId
            }
        }
        return fileToCourse
    }

    private static func findCourseId(
        forFolderId folderId: String,
        in folders: [String: Folder]
    ) -> String? {
        var currentId: String? = folderId
        var visited: Set<String> = []
        while let id = currentId, visited.contains(id) == false {
            visited.insert(id)
            guard let folder = folders[id] else { return nil }
            if folder.rangeType == "courses", let courseId = folder.rangeId {
                return courseId
            }
            currentId = folder.parentId
        }
        return nil
    }

    /// Step 4a – load course titles + the `courseId → semesterId` map.
    /// Title uses `Course.displayTitle` so the Stud.IP-internal course code
    /// is stripped (nav bars + group headers stay legible).
    private static func loadCourseTitlesAndSemesters(
        courseIds: Set<String>,
        orgId: String,
        courseRepository: any CourseRepository
    ) async -> (titles: [String: String], courseToSemester: [String: String]) {
        var titles: [String: String] = [:]
        var courseToSemester: [String: String] = [:]
        for courseId in courseIds {
            guard let course = try? await courseRepository.find(id: courseId, orgId: orgId) else {
                continue
            }
            titles[courseId] = course.displayTitle
            if let semesterId = course.semesterId {
                courseToSemester[courseId] = semesterId
            }
        }
        return (titles, courseToSemester)
    }

    private static func joinFilesToSemesters(
        fileToCourse: [String: String],
        courseToSemester: [String: String]
    ) -> [String: String] {
        var fileToSemester: [String: String] = [:]
        for (fileId, courseId) in fileToCourse {
            if let semesterId = courseToSemester[courseId] {
                fileToSemester[fileId] = semesterId
            }
        }
        return fileToSemester
    }

    private static func loadSemesters(
        semesterIds: Set<String>,
        orgId: String,
        semesterRepository: (any SemesterRepository)?
    ) async -> [String: Semester] {
        guard let semesterRepository else { return [:] }
        var semestersById: [String: Semester] = [:]
        for semesterId in semesterIds {
            if let semester = try? await semesterRepository.find(id: semesterId, orgId: orgId) {
                semestersById[semesterId] = semester
            }
        }
        return semestersById
    }
}
