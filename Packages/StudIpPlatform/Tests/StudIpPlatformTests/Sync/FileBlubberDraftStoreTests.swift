//
//  FileBlubberDraftStoreTests.swift
//  StudIpPlatformTests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import StudIpCore
import StudIpPlatform
import XCTest

final class FileBlubberDraftStoreTests: XCTestCase {
    private var directory: URL!
    private var store: FileBlubberDraftStore!

    override func setUp() {
        super.setUp()
        self.directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("blubber-draft-\(UUID().uuidString)", isDirectory: true)
        self.store = FileBlubberDraftStore(directory: self.directory)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: self.directory)
        super.tearDown()
    }

    private var files: [URL] {
        (try? FileManager.default.contentsOfDirectory(at: self.directory, includingPropertiesForKeys: nil)) ?? []
    }

    func test_save_keepsEveryStepPerOrganisation() throws {
        let lena = UserSummary(id: "u-2", orgId: "org", username: "lena", formattedName: "Lena Testfeld")
        var draft = BlubberPrivateChatDraft(threadId: "t-1", invited: true, participants: [lena], message: "Hallo")
        draft.knownThreadIds = ["t-0"]
        draft.messageAttempted = true

        try self.store.save(draft, forOrgId: "org")

        XCTAssertEqual(self.store.load(forOrgId: "org"), draft)
        XCTAssertNil(self.store.load(forOrgId: "other"))
    }

    func test_saveNil_removesTheFile() throws {
        try self.store.save(BlubberPrivateChatDraft(participants: [], message: "Hallo"), forOrgId: "org")
        try self.store.save(nil, forOrgId: "org")
        XCTAssertTrue(self.files.isEmpty)
    }

    func test_save_withoutADirectoryToWriteTo_throws() throws {
        try Data().write(to: self.directory)
        XCTAssertThrowsError(
            try self.store.save(BlubberPrivateChatDraft(participants: [], message: "Hallo"), forOrgId: "org")
        )
    }

    func test_load_unreadableDraft_countsAsNone() throws {
        try self.store.save(BlubberPrivateChatDraft(participants: [], message: "Hallo"), forOrgId: "org")
        try Data("{".utf8).write(to: XCTUnwrap(self.files.first))
        XCTAssertNil(self.store.load(forOrgId: "org"))
    }

    /// The id of a Stud.IP below a path contains a slash.
    func test_organisationBelowAPath_hasItsOwnFileInTheDirectory() throws {
        let draft = BlubberPrivateChatDraft(participants: [], message: "Hallo")
        try self.store.save(draft, forOrgId: "hs.example/studip")
        try self.store.save(draft, forOrgId: "../outside")

        XCTAssertEqual(self.store.load(forOrgId: "hs.example/studip"), draft)
        XCTAssertNil(self.store.load(forOrgId: "hs.example"))
        XCTAssertEqual(self.files.count, 2)
    }

    func test_removeAll_leavesNothing() throws {
        try self.store.save(BlubberPrivateChatDraft(participants: [], message: "Hallo"), forOrgId: "org")
        self.store.removeAll()
        XCTAssertNil(self.store.load(forOrgId: "org"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: self.directory.path))
    }

    func test_directory_staysOutOfBackups_alsoAfterASecondSave() throws {
        for text in ["Hallo", "Hallo zusammen"] {
            try self.store.save(BlubberPrivateChatDraft(participants: [], message: text), forOrgId: "org")
            var directory = try XCTUnwrap(self.directory)
            directory.removeAllCachedResourceValues()
            let values = try directory.resourceValues(forKeys: [.isExcludedFromBackupKey])
            XCTAssertEqual(values.isExcludedFromBackup, true)
        }
    }
}
