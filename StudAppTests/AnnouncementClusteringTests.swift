//
//  AnnouncementClusteringTests.swift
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
final class AnnouncementClusteringTests: XCTestCase {
    private func announcement(
        _ id: String,
        seminarId: String? = nil,
        topic: String = "Topic",
        body: String = "",
        age: TimeInterval
    ) -> Announcement {
        let date = Date(timeIntervalSince1970: 1_000_000 - age)
        return Announcement(
            id: id,
            orgId: "org",
            seminarId: seminarId,
            topic: topic,
            bodyHtml: body,
            bodyPlain: body,
            mkdate: date,
            chdate: date
        )
    }

    private func clusters(
        _ items: [Announcement],
        search: String = "",
        titles: [String: String] = ["c1": "Analysis", "c2": "Physik"],
        read: Set<String> = []
    ) -> [AnnouncementCluster] {
        AnnouncementClustering.clusters(
            from: items,
            searchText: search,
            courseTitles: titles,
            isRead: { read.contains($0.id) },
            fixedTitles: .init(global: "Global", unknownCourse: "Unknown")
        )
    }

    func test_globalClusterComesFirstThenCoursesByNewestPost() {
        let result = self.clusters([
            self.announcement("old-c1", seminarId: "c1", age: 500),
            self.announcement("new-c2", seminarId: "c2", age: 10),
            self.announcement("global", age: 900)
        ])
        XCTAssertEqual(result.map(\.id), ["global", "course:c2", "course:c1"])
        XCTAssertEqual(result.map(\.title), ["Global", "Physik", "Analysis"])
    }

    func test_emptySeminarIdCountsAsGlobal() {
        let result = self.clusters([self.announcement("a", seminarId: "", age: 1)])
        XCTAssertEqual(result.map(\.kind), [.global])
    }

    func test_unreadBeforeReadThenNewestFirst() {
        let result = self.clusters(
            [
                self.announcement("read-new", age: 1),
                self.announcement("unread-old", age: 100),
                self.announcement("unread-new", age: 50)
            ],
            read: ["read-new"]
        )
        XCTAssertEqual(result.first?.items.map(\.id), ["unread-new", "unread-old", "read-new"])
    }

    func test_unknownCourseUsesFallbackTitle() {
        let result = self.clusters([self.announcement("a", seminarId: "c9", age: 1)])
        XCTAssertEqual(result.first?.title, "Unknown")
    }

    func test_searchMatchesTopicBodyAndCourseTitleCaseInsensitive() {
        let items = [
            self.announcement("topic", topic: "Klausurtermin", age: 1),
            self.announcement("body", body: "Die KLAUSUR fällt aus", age: 2),
            self.announcement("course", seminarId: "c1", topic: "Info", age: 3),
            self.announcement("miss", topic: "Mensa", age: 4)
        ]
        XCTAssertEqual(
            Set(self.clusters(items, search: "  klausur ").flatMap(\.items).map(\.id)),
            ["topic", "body"]
        )
        XCTAssertEqual(self.clusters(items, search: "analysis").flatMap(\.items).map(\.id), ["course"])
    }

    func test_searchWithoutMatchesYieldsNoClusters() {
        XCTAssertTrue(self.clusters([self.announcement("a", age: 1)], search: "xyz").isEmpty)
    }
}
