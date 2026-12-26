//
//  DSGVOExportForumTests.swift
//  StudIpCoreTests / Privacy
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The data export (Art. 15 / Art. 20) carries the locally kept forum since
//  format version 4.
//

@testable import StudIpCore
import XCTest

final class DSGVOExportForumTests: StudIpTestCase {
    private typealias F = ForumFixtures

    func test_bundle_encodesDiscussionsPostingsAndReactions() throws {
        let bundle = ExportBundle(
            version: DSGVODataExporter.formatVersion, exportedAt: F.now, orgId: F.orgId, userProfile: nil,
            courseMemberships: [], messages: [], openedFiles: [],
            forumDiscussions: [F.discussion("discussion-1")],
            forumPostings: [F.posting("p", reactions: [F.reaction("1", emoji: "👍", by: "user-me")])],
            appSettings: ExportedAppSettings(matomoOptIn: false)
        )

        let data = try DSGVODataExporter.encodeJSON(bundle: bundle)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        XCTAssertEqual(json["version"] as? Int, DSGVODataExporter.formatVersion)
        let discussions = try XCTUnwrap(json["forumDiscussions"] as? [[String: Any]])
        XCTAssertEqual(discussions.first?["title"] as? String, "discussion-1")
        let posting = try XCTUnwrap((json["forumPostings"] as? [[String: Any]])?.first)
        XCTAssertEqual(posting["bodyPlain"] as? String, "Hallo")
        XCTAssertEqual((posting["author"] as? [String: Any])?["name"] as? String, "Name user-other")
        XCTAssertEqual((posting["reactions"] as? [[String: Any]])?.first?["emoji"] as? String, "👍")
    }
}
