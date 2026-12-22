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
    private let image = CoursewareImage(fileId: String(repeating: "a", count: 32), alt: "")

    private func text(
        _ id: String,
        _ html: String,
        images: [CoursewareImage] = [],
        cut: Bool = false
    ) -> CoursewareBlock {
        CoursewareBlock(
            id: id,
            type: "text",
            title: "Text",
            content: .text(CoursewareRichText(html: html, images: images, isTruncated: cut))
        )
    }

    func test_consecutiveTextBlocks_shareOneRow_withTheirPictures() {
        let rows = CoursewareRow.rows(for: [
            self.text("1", "<p>a</p>"),
            self.text("2", "<p><img src=\"\(self.image.placeholderSource)\"></p>", images: [self.image])
        ])
        XCTAssertEqual(rows, [.richText(id: "t-1", text: CoursewareRichText(
            html: "<p>a</p>\n<p><img src=\"\(self.image.placeholderSource)\"></p>",
            images: [self.image]
        ))])
    }

    func test_otherBlocksAndCuts_endTheRun() {
        let code = CoursewareBlock(id: "3", type: "code", title: "", content: .code(content: "x", language: ""))
        let rows = CoursewareRow.rows(for: [
            self.text("1", "a", cut: true),
            code,
            self.text("4", "c")
        ])
        XCTAssertEqual(rows, [
            .richText(id: "t-1", text: CoursewareRichText(html: "a")),
            .truncated(id: "t-1-cut"),
            .block(code),
            .richText(id: "t-4", text: CoursewareRichText(html: "c"))
        ])
        XCTAssertEqual(Set(rows.map(\.id)).count, rows.count, "ids are unique")
    }

    func test_emptyText_makesNoRow() {
        XCTAssertEqual(CoursewareRow.rows(for: [self.text("1", "<p> </p>")]), [])
    }

    func test_recordedPage_keepsThePictureInItsText() throws {
        let page = try CoursewareFixtures.page("element-2")
        let rows = CoursewareRow.rows(for: CoursewareFixtures.blocks(page))
        let texts = rows.compactMap { row -> CoursewareRichText? in
            if case let .richText(_, text) = row { text } else { nil }
        }
        XCTAssertEqual(texts.flatMap(\.images).count, 1)
        XCTAssertEqual(rows.first?.id, "b-3")
    }

    func test_halfWidthContainers_pairUp_otherwiseOnePerRow() {
        func container(_ id: String, _ width: CoursewareContainer.Width) -> CoursewareContainer {
            CoursewareContainer(id: id, kind: .list, sections: [], width: width)
        }
        let rows = CoursewareContainer.rows([
            container("a", .half), container("b", .half), container("c", .half),
            container("d", .full), container("e", .half), container("f", .halfCenter), container("g", .half)
        ])
        XCTAssertEqual(rows.map { $0.map(\.id) }, [["a", "b"], ["c"], ["d"], ["e"], ["f"], ["g"]])
    }
}
