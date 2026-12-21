//
//  FolderDisplayNameTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Wiring tests for `Folder.displayName`. The algorithm itself is
//  covered by `EventTitleCleanerTests`; these cases just verify that
//  the computed property delegates and that the raw `name` stays
//  intact for persistence + JSON:API roundtrips.
//

@testable import StudIpCore
import XCTest

final class FolderDisplayNameTests: StudIpTestCase {
    func test_displayName_stripsCourseCompositeFromRootFolderName() {
        let folder = Self.folder(name: "Vorlesung: ANSS26.174 American Studies II")
        XCTAssertEqual(folder.displayName, "Vorlesung: American Studies II")
    }

    func test_displayName_leavesPlainSubfolderNamesAlone() {
        let folder = Self.folder(name: "01_Organisatorisches")
        XCTAssertEqual(folder.displayName, "01_Organisatorisches")
    }

    func test_displayName_isPureDerivedField_rawNameUntouched() {
        let raw = "Vorlesung: ANSS26.174 American Studies II"
        let folder = Self.folder(name: raw)
        XCTAssertEqual(folder.name, raw)
        XCTAssertNotEqual(folder.name, folder.displayName)
    }

    // MARK: - Helper

    private static func folder(name: String) -> Folder {
        let stamp = Date(timeIntervalSince1970: 1_716_400_000)
        return Folder(
            id: "f-1",
            orgId: "dev",
            parentId: nil,
            rangeId: "course-1",
            rangeType: "courses",
            folderType: "RootFolder",
            name: name,
            mkdate: stamp,
            chdate: stamp
        )
    }
}
