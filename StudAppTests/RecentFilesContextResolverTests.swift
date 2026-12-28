//
//  RecentFilesContextResolverTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudApp
import StudIpCore
import StudIpPlatform
import XCTest

@MainActor
final class RecentFilesContextResolverTests: XCTestCase {
    private func resolve(folders: [Folder], fileIn folderId: String) async throws
        -> RecentFilesContextResolver.Resolution {
        let controller = PersistenceController(inMemory: true)
        let folderStore = CoreDataFolderRepository(controller: controller)
        let courseStore = CoreDataCourseRepository(controller: controller)
        try await folderStore.upsertAll(folders)
        try await courseStore.upsert(Course(id: "c1", orgId: "org", semesterId: "s1", title: "Analysis"))
        return await RecentFilesContextResolver.resolve(
            files: [FileRef(id: "f1", orgId: "org", folderId: folderId, name: "a.pdf", mkdate: .now, chdate: .now)],
            orgId: "org",
            folderRepository: folderStore,
            courseRepository: courseStore
        )
    }

    private func folder(_ id: String, parent: String?, range: (type: String, id: String)? = nil) -> Folder {
        Folder(
            id: id, orgId: "org", parentId: parent, rangeId: range?.id, rangeType: range?.type,
            folderType: "StandardFolder", name: id, mkdate: .now, chdate: .now
        )
    }

    /// Stud.IP names the course reliably only on the root folder.
    func test_fileInASubfolder_belongsToTheCourseOfTheRoot() async throws {
        let result = try await self.resolve(
            folders: [
                self.folder("root", parent: nil, range: ("courses", "c1")),
                self.folder("middle", parent: "root"),
                self.folder("leaf", parent: "middle")
            ],
            fileIn: "leaf"
        )
        XCTAssertEqual(result.fileToCourse, ["f1": "c1"])
        XCTAssertEqual(result.courseTitles, ["c1": "Analysis"])
        XCTAssertEqual(result.fileToSemester, ["f1": "s1"])
    }

    func test_personalFolder_hasNoCourse() async throws {
        let result = try await self.resolve(
            folders: [self.folder("root", parent: nil, range: ("users", "u1"))], fileIn: "root"
        )
        XCTAssertTrue(result.fileToCourse.isEmpty)
    }

    func test_foldersThatContainEachOther_end() async throws {
        let result = try await self.resolve(
            folders: [self.folder("a", parent: "b"), self.folder("b", parent: "a")], fileIn: "a"
        )
        XCTAssertTrue(result.fileToCourse.isEmpty)
    }
}
