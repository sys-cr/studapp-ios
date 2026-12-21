//
//  AllFilesByCourseFilterTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudApp
import StudIpCore
import XCTest

@MainActor
final class AllFilesByCourseFilterTests: XCTestCase {
    private typealias Group = AllFilesByCourseViewModel.Group

    private func file(_ name: String) -> FileRef {
        FileRef(id: name, orgId: "org", folderId: "f", name: name, mkdate: Date(), chdate: Date())
    }

    private var groups: [Group] = []

    override func setUp() async throws {
        self.groups = [
            Group(
                id: "c1",
                title: "Analysis",
                courseRef: nil,
                files: [self.file("Blatt1.pdf"), self.file("Skript.pdf")]
            ),
            Group(id: "c2", title: "Physik", courseRef: nil, files: [self.file("Uebung.pdf"), self.file("blatt2.pdf")])
        ]
    }

    func test_emptySearchPassesGroupsThrough() {
        XCTAssertEqual(AllFilesByCourseViewModel.filter(self.groups, searchText: "   "), self.groups)
    }

    func test_titleMatchKeepsAllFilesOfGroup() {
        let result = AllFilesByCourseViewModel.filter(self.groups, searchText: "ANALY")
        XCTAssertEqual(result.map(\.id), ["c1"])
        XCTAssertEqual(result.first?.files.count, 2)
    }

    func test_fileNameMatchKeepsOnlyMatchingFiles() {
        let result = AllFilesByCourseViewModel.filter(self.groups, searchText: "blatt")
        XCTAssertEqual(result.map(\.id), ["c1", "c2"])
        XCTAssertEqual(result.map { $0.files.map(\.name) }, [["Blatt1.pdf"], ["blatt2.pdf"]])
    }

    func test_noMatchDropsAllGroups() {
        XCTAssertTrue(AllFilesByCourseViewModel.filter(self.groups, searchText: "chemie").isEmpty)
    }
}
