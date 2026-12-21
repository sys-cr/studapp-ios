//
//  FileRefSyncDiffTests.swift
//  StudIpCoreTests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests for ``FileRefSyncDiff`` – the purely arithmetic domain layer
//  of the background sync. Service integration with mock repos is tested separately.
//

@testable import StudIpCore
import XCTest

final class FileRefSyncDiffTests: StudIpTestCase {
    // MARK: - isEmpty

    func test_SYNC_isEmpty_trueOnDefaultInit() {
        XCTAssertTrue(FileRefSyncDiff().isEmpty)
    }

    func test_SYNC_isEmpty_falseOnAnyAdd() {
        XCTAssertFalse(FileRefSyncDiff(newFileRefIds: ["f1"]).isEmpty)
        XCTAssertFalse(FileRefSyncDiff(updatedFileRefIds: ["f1"]).isEmpty)
        XCTAssertFalse(FileRefSyncDiff(removedFileRefIds: ["f1"]).isEmpty)
    }

    // MARK: - warrantsNotification

    func test_SYNC_warrantsNotification_falseWhenFirstRun() {
        let diff = FileRefSyncDiff(
            newFileRefIds: ["f1"],
            coursesAffectedByAddOrUpdate: ["c1"],
            isFirstRun: true
        )
        XCTAssertFalse(
            diff.warrantsNotification,
            "Erster Sync-Lauf darf NIE eine User-sichtbare Notification produzieren – wäre Cold-Start-Spam."
        )
    }

    func test_SYNC_warrantsNotification_falseWhenOnlyUpdates() {
        let diff = FileRefSyncDiff(
            updatedFileRefIds: ["f1", "f2"],
            coursesAffectedByAddOrUpdate: ["c1"],
            isFirstRun: false
        )
        XCTAssertFalse(
            diff.warrantsNotification,
            "Reine Updates (Umbenennung, Re-Upload) sind kein Push-Anlass – nur echte neue Dateien."
        )
    }

    func test_SYNC_warrantsNotification_falseWhenNoCoursesAffected() {
        let diff = FileRefSyncDiff(
            newFileRefIds: ["f1"],
            coursesAffectedByAddOrUpdate: [],
            isFirstRun: false
        )
        XCTAssertFalse(
            diff.warrantsNotification,
            "Ohne Course-Kontext kann der Notification-Body nicht menschenlesbar formuliert werden."
        )
    }

    func test_SYNC_warrantsNotification_trueOnNewFilesAfterFirstRun() {
        let diff = FileRefSyncDiff(
            newFileRefIds: ["f1", "f2"],
            coursesAffectedByAddOrUpdate: ["c1"],
            isFirstRun: false
        )
        XCTAssertTrue(diff.warrantsNotification)
    }

    // MARK: - merged

    func test_SYNC_merged_unionsAllSets() {
        let a = FileRefSyncDiff(
            newFileRefIds: ["f1"],
            updatedFileRefIds: ["f2"],
            removedFileRefIds: ["f3"],
            coursesAffectedByAddOrUpdate: ["c1"],
            isFirstRun: false
        )
        let b = FileRefSyncDiff(
            newFileRefIds: ["f4"],
            updatedFileRefIds: ["f5"],
            removedFileRefIds: ["f6"],
            coursesAffectedByAddOrUpdate: ["c2"],
            isFirstRun: false
        )
        let merged = a.merged(with: b)
        XCTAssertEqual(merged.newFileRefIds, ["f1", "f4"])
        XCTAssertEqual(merged.updatedFileRefIds, ["f2", "f5"])
        XCTAssertEqual(merged.removedFileRefIds, ["f3", "f6"])
        XCTAssertEqual(merged.coursesAffectedByAddOrUpdate, ["c1", "c2"])
    }

    func test_SYNC_merged_isFirstRunOnlyIfBothFirst() {
        let firstA = FileRefSyncDiff(isFirstRun: true)
        let firstB = FileRefSyncDiff(isFirstRun: true)
        let secondC = FileRefSyncDiff(isFirstRun: false)

        XCTAssertTrue(firstA.merged(with: firstB).isFirstRun)
        XCTAssertFalse(
            firstA.merged(with: secondC).isFirstRun,
            "Sobald irgend ein Per-Course-Diff schon aus einem post-firstRun-Lauf stammt, ist der Aggregat-Diff KEIN First-Run mehr."
        )
    }
}
