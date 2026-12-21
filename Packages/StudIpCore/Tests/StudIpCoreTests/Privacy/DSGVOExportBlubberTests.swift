// DSGVOExportBlubberTests.swift
// StudIpCoreTests / Privacy
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// The data export (Art. 15 / Art. 20) carries the locally kept Blubber
// channels and comment windows since format version 2.

@testable import StudIpCore
import XCTest

final class DSGVOExportBlubberTests: StudIpTestCase {
    func test_bundle_encodesBlubberChannelsAndComments() throws {
        let channel = ExportedBlubberChannel(
            id: "t1", name: "Mediävistik II", contextType: .course, contextId: "c1", localVisitedAt: BlubberFixtures.now
        )
        let comment = BlubberFixtures.comment("k1", mkdate: BlubberFixtures.at(60), body: "Hallo")
        let bundle = ExportBundle(
            version: DSGVODataExporter.formatVersion,
            exportedAt: BlubberFixtures.now,
            orgId: "demo",
            userProfile: nil,
            courseMemberships: [],
            messages: [],
            openedFiles: [],
            blubberChannels: [channel],
            blubberComments: [comment],
            appSettings: ExportedAppSettings(matomoOptIn: false)
        )

        let data = try JSONEncoder().encode(bundle)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        XCTAssertEqual(json["version"] as? Int, DSGVODataExporter.formatVersion)
        let channels = try XCTUnwrap(json["blubberChannels"] as? [[String: Any]])
        XCTAssertEqual(channels.first?["contextType"] as? String, "course")
        XCTAssertEqual(channels.first?["contextId"] as? String, "c1")
        let comments = try XCTUnwrap(json["blubberComments"] as? [[String: Any]])
        XCTAssertEqual(comments.first?["bodyPlain"] as? String, "Hallo")
        XCTAssertEqual(comments.first?["threadId"] as? String, BlubberFixtures.threadId)
    }

    func test_bundle_defaultsToNoBlubberData() {
        let bundle = ExportBundle(
            version: 2, exportedAt: BlubberFixtures.now, orgId: "demo", userProfile: nil,
            courseMemberships: [], messages: [], openedFiles: [], appSettings: ExportedAppSettings(matomoOptIn: false)
        )
        XCTAssertTrue(bundle.blubberChannels.isEmpty)
        XCTAssertTrue(bundle.blubberComments.isEmpty)
    }
}
