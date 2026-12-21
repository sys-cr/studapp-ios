//
//  CoursewareRowTests.swift
//  StudIpCoreTests / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudIpCore
import XCTest

final class CoursewareRowTests: StudIpTestCase {
    private func text(_ id: String, _ segments: [CoursewareTextSegment], cut: Bool = false) -> CoursewareBlock {
        CoursewareBlock(
            id: id,
            type: "text",
            title: "Text",
            content: .text(CoursewareRichText(segments: segments, isTruncated: cut))
        )
    }

    func test_consecutiveTextBlocks_shareOneHtmlRow() {
        let rows = CoursewareRow.rows(for: [self.text("1", [.html("<p>a</p>")]), self.text("2", [.html("<p>b</p>")])])
        XCTAssertEqual(rows, [.html(id: "t-1-0", html: "<p>a</p>\n<p>b</p>")])
    }

    func test_imagesOtherBlocksAndCuts_endTheRun() {
        let image = CoursewareImage(fileId: String(repeating: "a", count: 32), alt: "")
        let code = CoursewareBlock(id: "3", type: "code", title: "", content: .code(content: "x", language: ""))
        let rows = CoursewareRow.rows(for: [
            self.text("1", [.html("a"), .image(image), .html("b")], cut: true),
            code,
            self.text("4", [.html("c")])
        ])
        XCTAssertEqual(rows, [
            .html(id: "t-1-0", html: "a"),
            .image(id: "t-1-1", image: image),
            .html(id: "t-1-2", html: "b"),
            .truncated(id: "t-1-cut"),
            .block(code),
            .html(id: "t-4-0", html: "c")
        ])
        XCTAssertEqual(Set(rows.map(\.id)).count, rows.count, "ids are unique")
    }

    func test_recordedPage_mergesNothingAcrossOtherBlocks() throws {
        let page = try CoursewareFixtures.page("element-2")
        let rows = CoursewareRow.rows(for: CoursewareFixtures.blocks(page))
        XCTAssertEqual(rows.filter { if case .image = $0 { true } else { false } }.count, 1)
        XCTAssertEqual(rows.first?.id, "b-3")
    }
}
