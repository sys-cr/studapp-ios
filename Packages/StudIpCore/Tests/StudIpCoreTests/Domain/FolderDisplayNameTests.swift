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
        let folder = Self.folder(name: "Vorlesung: KURS26.174 Beispielseminar II")
        XCTAssertEqual(folder.displayName, "Vorlesung: Beispielseminar II")
    }

    func test_displayName_leavesPlainSubfolderNamesAlone() {
        let folder = Self.folder(name: "01_Organisatorisches")
        XCTAssertEqual(folder.displayName, "01_Organisatorisches")
    }

    func test_displayName_isPureDerivedField_rawNameUntouched() {
        let raw = "Vorlesung: KURS26.174 Beispielseminar II"
        let folder = Self.folder(name: raw)
        XCTAssertEqual(folder.name, raw)
        XCTAssertNotEqual(folder.name, folder.displayName)
    }

    func test_displayName_keepsSubfoldersApart() {
        for name in ["WS24.1 Skript", "WS24.2 Skript", "V1.0 Entwurf"] {
            XCTAssertEqual(Self.folder(name: name, parentId: "root").displayName, name)
        }
    }

    // MARK: - Helper

    private static func folder(name: String, parentId: String? = nil) -> Folder {
        let stamp = Date(timeIntervalSince1970: 1_716_400_000)
        return Folder(
            id: "f-1",
            orgId: "dev",
            parentId: parentId,
            rangeId: "course-1",
            rangeType: "courses",
            folderType: parentId == nil ? "RootFolder" : "StandardFolder",
            name: name,
            mkdate: stamp,
            chdate: stamp
        )
    }
}
