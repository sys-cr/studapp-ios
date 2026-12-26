//
//  UserDefaultsBlubberDraftStoreTests.swift
//  StudIpPlatformTests / Sync
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import StudIpCore
import StudIpPlatform
import XCTest

final class UserDefaultsBlubberDraftStoreTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!
    private var store: UserDefaultsBlubberDraftStore!

    override func setUp() {
        super.setUp()
        self.suiteName = "test.de.studapp2.open.blubber-draft.\(UUID().uuidString)"
        self.defaults = UserDefaults(suiteName: self.suiteName)
        self.store = UserDefaultsBlubberDraftStore(defaults: self.defaults)
    }

    override func tearDown() {
        self.defaults.removePersistentDomain(forName: self.suiteName)
        self.defaults = nil
        super.tearDown()
    }

    func test_save_keepsEveryStepPerOrganisation() {
        let lena = UserSummary(id: "u-2", orgId: "org", username: "lena", formattedName: "Lena Testfeld")
        var draft = BlubberPrivateChatDraft(threadId: "t-1", invited: true, participants: [lena], message: "Hallo")
        draft.knownThreadIds = ["t-0"]
        draft.messageAttempted = true

        self.store.save(draft, forOrgId: "org")

        XCTAssertEqual(self.store.load(forOrgId: "org"), draft)
        XCTAssertNil(self.store.load(forOrgId: "other"))
    }

    func test_saveNil_removesTheKey() {
        self.store.save(BlubberPrivateChatDraft(participants: [], message: "Hallo"), forOrgId: "org")
        self.store.save(nil, forOrgId: "org")
        XCTAssertNil(self.defaults.object(forKey: UserDefaultsBlubberDraftStore.keyPrefix + "org"))
    }

    func test_load_unreadableDraft_countsAsNone() {
        self.defaults.set(Data("{".utf8), forKey: UserDefaultsBlubberDraftStore.keyPrefix + "org")
        XCTAssertNil(self.store.load(forOrgId: "org"))
    }
}
