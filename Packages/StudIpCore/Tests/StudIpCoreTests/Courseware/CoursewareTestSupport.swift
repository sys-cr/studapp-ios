//
//  CoursewareTestSupport.swift
//  StudIpCoreTests / Courseware
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Fixture loading and decoding helpers for the Courseware tests. The
//  fixtures are real Stud.IP 6.2 answers recorded against the local test
//  instance, host neutralised to studip.example.org.
//

import Foundation
@testable import StudIpCore
import XCTest

enum CoursewareFixtures {
    static let host = "studip.example.org"
    static let baseURL = URL(string: "https://studip.example.org/jsonapi.php/v1/")!
    static let courseId = "a07535cf2f8a72df33c12ddfa4b53dde"

    static func data(_ name: String) throws -> Data {
        guard let url = Bundle.module.url(forResource: "courseware-\(name)", withExtension: "json") else {
            throw MissingFixture(name: "courseware-\(name)")
        }
        return try Data(contentsOf: url)
    }

    static func page(_ name: String) throws -> CoursewarePage {
        try CoursewareDecoder.page(CoursewareDocument(data: self.data(name)), instanceHost: self.host)
    }

    static func units() throws -> [CoursewareUnit] {
        let document = try CoursewareDocument(data: self.data("units"))
        return CoursewareDecoder.units(primary: document.primary, included: document.included)
    }

    static func tree(unit index: Int = 0, descendants name: String = "descendants-unit1") throws -> CoursewareTree {
        let unit = try self.units()[index]
        let document = try CoursewareDocument(data: self.data(name))
        return CoursewareTree(
            root: CoursewareStore.rootNode(of: unit),
            descendants: CoursewareDecoder.nodes(document.primary)
        )
    }

    /// All blocks of a page in reading order.
    static func blocks(_ page: CoursewarePage) -> [CoursewareBlock] {
        page.containers.flatMap { $0.sections.flatMap(\.blocks) }
    }

    /// Wraps blocks into a page document with one list container.
    static func pageDocument(blocks: [[String: Any]], sections: [[String: Any]]? = nil, type: String = "list") -> Data {
        let ids = blocks.compactMap { $0["id"] as? String }
        var included: [[String: Any]] = [[
            "type": "courseware-containers",
            "id": "900",
            "attributes": [
                "position": 0,
                "container-type": type,
                "payload": ["sections": sections ?? [["name": "", "blocks": ids]]]
            ],
            "relationships": ["structural-element": ["data": ["type": "courseware-structural-elements", "id": "77"]]]
        ]]
        included += blocks.map { block in
            var block = block
            block["type"] = "courseware-blocks"
            var relationships = block["relationships"] as? [String: Any] ?? [:]
            relationships["container"] = ["data": ["type": "courseware-containers", "id": "900"]]
            block["relationships"] = relationships
            return block
        }
        let root: [String: Any] = [
            "data": [
                "type": "courseware-structural-elements",
                "id": "77",
                "attributes": ["title": "Seite", "can-visit": true, "purpose": "content"]
            ],
            "included": included
        ]
        return (try? JSONSerialization.data(withJSONObject: root)) ?? Data()
    }

    static func block(
        _ id: String,
        type: String,
        payload: [String: Any],
        position: Int = 0,
        visible: Any = true
    ) -> [String: Any] {
        [
            "id": id,
            "attributes": [
                "block-type": type, "title": type, "position": position, "visible": visible, "payload": payload
            ]
        ]
    }

    /// Decodes one block from its payload.
    static func content(type: String, payload: [String: Any]) throws -> CoursewareBlockContent {
        let data = self.pageDocument(blocks: [self.block("1", type: type, payload: payload)])
        let page = try CoursewareDecoder.page(CoursewareDocument(data: data), instanceHost: self.host)
        return try XCTUnwrap(self.blocks(page).first).content
    }
}
