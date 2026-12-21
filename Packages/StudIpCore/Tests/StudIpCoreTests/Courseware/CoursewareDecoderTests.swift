//
//  CoursewareDecoderTests.swift
//  StudIpCoreTests / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Decoder for units, tree, page and every core block type, against the
//  recorded Stud.IP 6.2 answers and the payload variants of
//  `initialPayload()`.
//

@testable import StudIpCore
import XCTest

final class CoursewareDecoderTests: StudIpTestCase {
    // MARK: - Units

    func test_units_sortedByPosition_withRootTitleDescriptionAndProgression() throws {
        let units = try CoursewareFixtures.units()
        XCTAssertEqual(units.map(\.id), ["1", "2"])
        XCTAssertEqual(units[0].rootElementId, "1")
        XCTAssertEqual(units[0].title, "Grundlagen der Informatik")
        XCTAssertTrue(units[0].description.hasPrefix("Einführung in Algorithmen"))
        XCTAssertFalse(units[0].isSequential)
        XCTAssertTrue(units[0].rootCanVisit)
        XCTAssertEqual(units[1].rootElementId, "12")
        XCTAssertTrue(units[1].isSequential)
    }

    func test_units_sortByPositionNotServerOrder_andDropInvalidOrUnreadable() {
        func unit(_ id: String, position: Int, root: String, canRead: Bool = true) -> [String: Any] {
            [
                "type": "courseware-units", "id": id,
                "attributes": ["position": position, "can-read": canRead, "config": ["sequential_progression": "1"]],
                "relationships": ["structural-element": ["data": [
                    "type": "courseware-structural-elements",
                    "id": root
                ]]]
            ]
        }
        func element(_ id: String, _ title: String) -> [String: Any] {
            ["type": "courseware-structural-elements", "id": id, "attributes": ["title": title, "can-visit": "false"]]
        }
        let units = CoursewareDecoder.units(
            primary: [
                unit("5", position: 2, root: "50"), unit("6", position: 1, root: "60"),
                unit("../7", position: 0, root: "70"), unit("8", position: 0, root: "missing"),
                unit("9", position: 0, root: "90", canRead: false)
            ],
            included: [element("50", "B"), element("60", "A"), element("70", "X"), element("90", "Y")]
        )
        XCTAssertEqual(units.map(\.id), ["6", "5"])
        XCTAssertTrue(units[0].isSequential, "\"1\" counts as true")
        XCTAssertFalse(units[0].rootCanVisit, "\"false\" counts as false")
    }

    func test_unitDescription_isPlainAndShortened() {
        let long = String(repeating: "<b>Wort</b> ", count: 200)
        let text = CoursewareDecoder.shortened(CoursewareValue.plain(long))
        XCTAssertLessThanOrEqual(text.count, CoursewareLimits.maxDescriptionLength)
        XCTAssertFalse(text.contains("<"))
        XCTAssertTrue(text.hasSuffix("…"))
    }

    // MARK: - Tree

    func test_tree_isDepthFirst_withSiblingsByPosition() throws {
        let tree = try CoursewareFixtures.tree()
        XCTAssertEqual(tree.order.map(\.id), ["1", "2", "3", "4", "5", "7", "8", "9", "10", "11"])
        XCTAssertEqual(tree.children(of: "1").map(\.id), ["2", "5"])
        XCTAssertEqual(tree.children(of: "5").map(\.id), ["7", "11"])
        XCTAssertEqual(tree.depth(of: "10"), 5)
        XCTAssertEqual(tree.ancestors(of: "10").map(\.id), ["1", "5", "7", "8", "9"])
    }

    func test_tree_previousAndNext_followReadingOrder() throws {
        let tree = try CoursewareFixtures.tree()
        XCTAssertNil(tree.previous(of: "1"))
        XCTAssertEqual(tree.next(of: "1")?.id, "2")
        XCTAssertEqual(tree.next(of: "4")?.id, "5", "after the last page of a chapter comes the next chapter")
        XCTAssertEqual(tree.previous(of: "5")?.id, "4")
        XCTAssertNil(tree.next(of: "11"))
        XCTAssertNil(tree.next(of: "unknown"))
    }

    func test_tree_marksTaskAndLockedPages() throws {
        let tree = try CoursewareFixtures.tree()
        let task = try XCTUnwrap(tree.node("11"))
        XCTAssertEqual(task.purpose, .task)
        XCTAssertFalse(task.canVisit)
        XCTAssertFalse(task.isReadable)
        let sequential = try CoursewareFixtures.tree(unit: 1, descendants: "descendants-unit2")
        XCTAssertEqual(sequential.order.count, 4)
        XCTAssertTrue(sequential.order.dropFirst().allSatisfy { $0.canVisit == false })
    }

    func test_tree_dropsOrphansAndSurvivesCycles() {
        let root = CoursewareNode(id: "1", parentId: nil, title: "R", position: 0)
        let tree = CoursewareTree(root: root, descendants: [
            CoursewareNode(id: "2", parentId: "1", title: "a", position: 1),
            CoursewareNode(id: "3", parentId: "1", title: "b", position: 0),
            CoursewareNode(id: "4", parentId: "6", title: "orphan (parent filtered)", position: 0),
            CoursewareNode(id: "5", parentId: "5", title: "self", position: 0),
            CoursewareNode(id: "1", parentId: "2", title: "cycle to root", position: 0)
        ])
        XCTAssertEqual(tree.order.map(\.id), ["1", "3", "2"])
        XCTAssertNil(tree.node("4"))
    }

    // MARK: - Page structure

    func test_page_unitRoot_hasTextAndTableOfContents() throws {
        let page = try CoursewareFixtures.page("element-1")
        XCTAssertEqual(page.id, "1")
        XCTAssertEqual(CoursewareFixtures.blocks(page).map(\.type), ["text", "table-of-contents"])
        guard case let .tableOfContents(title) = CoursewareFixtures.blocks(page)[1].content else {
            return XCTFail("expected table of contents")
        }
        XCTAssertEqual(title, "Inhalt")
    }

    func test_page_accordionTabsAndList_inPositionOrder_hiddenBlockDropped() throws {
        let page = try CoursewareFixtures.page("element-4")
        XCTAssertEqual(page.containers.map(\.kind), [.accordion, .tabs, .list])
        XCTAssertEqual(page.containers[0].sections.map(\.name), ["Grundbegriffe", "Beispiele"])
        XCTAssertEqual(page.containers[1].sections.map(\.name), ["Theorie", "Praxis"])
        let list = page.containers[2].sections.flatMap(\.blocks)
        XCTAssertFalse(list.map(\.id).contains("37"), "visible: false is not shown")
        XCTAssertEqual(list.map(\.type), [
            "timeline", "confirm", "chart", "dialog-cards", "image-map", "before-after", "canvas", "lti", "blubber"
        ])
    }

    func test_page_lockedPage_reportsCanVisitFalse() throws {
        let page = try CoursewareFixtures.page("element-14-locked")
        XCTAssertFalse(page.canVisit)
    }

    func test_blockOrder_comesFromSections_missingBlocksFollowByPosition() throws {
        let blocks = [
            CoursewareFixtures.block("1", type: "code", payload: ["content": "a"], position: 0),
            CoursewareFixtures.block("2", type: "code", payload: ["content": "b"], position: 1),
            CoursewareFixtures.block("3", type: "code", payload: ["content": "c"], position: 3),
            CoursewareFixtures.block("4", type: "code", payload: ["content": "d"], position: 2)
        ]
        let data = CoursewareFixtures.pageDocument(blocks: blocks, sections: [["name": "", "blocks": [2, "1"]]])
        let page = try CoursewareDecoder.page(CoursewareDocument(data: data), instanceHost: nil)
        XCTAssertEqual(CoursewareFixtures.blocks(page).map(\.id), ["2", "1", "4", "3"])
    }

    func test_visibleFalse_asStringOrBool_isHidden() throws {
        let blocks = [
            CoursewareFixtures.block("1", type: "code", payload: [:], visible: "false"),
            CoursewareFixtures.block("2", type: "code", payload: [:], visible: false),
            CoursewareFixtures.block("3", type: "code", payload: [:], visible: 0),
            CoursewareFixtures.block("4", type: "code", payload: [:], visible: "1")
        ]
        let page = try CoursewareDecoder.page(
            CoursewareDocument(data: CoursewareFixtures.pageDocument(blocks: blocks)), instanceHost: nil
        )
        XCTAssertEqual(CoursewareFixtures.blocks(page).map(\.id), ["4"])
    }

    func test_moreThan300Blocks_keepsFirst300_andCountsTheRest() throws {
        let blocks = (1 ... 305).map { CoursewareFixtures.block(String($0), type: "code", payload: [:], position: $0) }
        let page = try CoursewareDecoder.page(
            CoursewareDocument(data: CoursewareFixtures.pageDocument(blocks: blocks)), instanceHost: nil
        )
        XCTAssertEqual(CoursewareFixtures.blocks(page).count, 300)
        XCTAssertEqual(page.omittedBlockCount, 5)
        XCTAssertEqual(CoursewareFixtures.blocks(page).last?.id, "300")
    }

    func test_page_withoutElement_isRejected() {
        let data = Data(#"{"data":[]}"#.utf8)
        XCTAssertThrowsError(try CoursewareDecoder.page(CoursewareDocument(data: data), instanceHost: nil))
        XCTAssertThrowsError(try CoursewareDocument(data: Data("<html>".utf8)))
    }
}
