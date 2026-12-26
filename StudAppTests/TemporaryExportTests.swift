//
//  TemporaryExportTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Files for the share sheet. The simulator does not report the protection
//  class of a file, so the test checks what is asked for. That no other
//  source writes to the temporary directory is `StorageInventoryGuardTests`.
//

@testable import StudApp
import XCTest

final class TemporaryExportTests: XCTestCase {
    func test_exports_areUnreadableWhileTheDeviceIsLocked() {
        XCTAssertTrue(TemporaryExport.writingOptions.contains(.completeFileProtection))
    }

    func test_write_replacesAnEarlierExportOfTheSameName() throws {
        let name = "export-\(UUID().uuidString).csv"
        _ = try TemporaryExport.write(Data("old, longer".utf8), filename: name)
        let url = try TemporaryExport.write(Data("new".utf8), filename: name)
        defer { try? FileManager.default.removeItem(at: url) }

        XCTAssertEqual(try Data(contentsOf: url), Data("new".utf8))
        XCTAssertEqual(url.deletingLastPathComponent().path, TemporaryExport.directory.path)

        TemporaryExport.remove(url)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }
}
