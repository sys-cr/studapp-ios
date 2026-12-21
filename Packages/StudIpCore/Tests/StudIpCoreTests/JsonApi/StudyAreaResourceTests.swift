//
//  StudyAreaResourceTests.swift
//  StudIpCoreTests / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Decoder freeze tests for `StudyAreaResource`. Stud.IP 6.x
//  serves study-area rows through the `TreeNode` schema, which
//  emits `description` / `has-children` / `assignable` / `visible`
//  (not the legacy `info` / `priority` / `type-name` of the
//  6.0/6.1 `StudyArea` schema). These tests pin both shapes so
//  the catalogue's browse-tree keeps working across versions.
//

@testable import StudIpCore
import XCTest

final class StudyAreaResourceTests: StudIpTestCase {
    /// Modern Stud.IP 6.x wire format (TreeNode schema). This is
    /// what the demo + production servers actually emit today.
    func test_decodesTreeNodeWireFormat() throws {
        let json = #"""
        {
          "id": "sa-1",
          "name": "Fakultät für Mathematik & Informatik",
          "description": "Top-level faculty",
          "description-formatted": "<p>Top-level faculty</p>",
          "has-children": true,
          "ancestors": [],
          "classname": "StudipStudyArea",
          "visible": true,
          "editable": false,
          "assignable": false
        }
        """#
        let resource = try JSONDecoder().decode(StudyAreaResource.self, from: Data(json.utf8))
        XCTAssertEqual(resource.id, "sa-1")
        XCTAssertEqual(resource.name, "Fakultät für Mathematik & Informatik")
        XCTAssertEqual(resource.description, "Top-level faculty")
        XCTAssertTrue(resource.hasChildren)
        XCTAssertFalse(resource.assignable)
        XCTAssertTrue(resource.visible)
    }

    /// Leaf node – the catalogue uses `hasChildren == false` to
    /// decide between drilling further (`children` route) and
    /// opening the courses list (`courses` route).
    func test_decodesLeafWithoutChildren() throws {
        let json = #"""
        {
          "id": "sa-leaf",
          "name": "Algorithmen",
          "description": "",
          "has-children": false,
          "assignable": true,
          "visible": true
        }
        """#
        let resource = try JSONDecoder().decode(StudyAreaResource.self, from: Data(json.utf8))
        XCTAssertFalse(resource.hasChildren)
        XCTAssertTrue(resource.assignable)
    }

    /// Legacy Stud.IP 6.0/6.1 wire (StudyArea schema). The
    /// decoder is intentionally lenient so an older institution
    /// still works – `info` falls back to `description`, missing
    /// `assignable` / `visible` default to `true`.
    func test_decodesLegacyStudyAreaWireFormat() throws {
        let json = #"""
        {
          "id": "sa-legacy",
          "name": "Anglistik",
          "info": "Studienprogramm Anglistik (B.A.)",
          "priority": 50,
          "type-name": "Studienprogramm",
          "has-children": true
        }
        """#
        let resource = try JSONDecoder().decode(StudyAreaResource.self, from: Data(json.utf8))
        XCTAssertEqual(resource.id, "sa-legacy")
        XCTAssertEqual(resource.description, "Studienprogramm Anglistik (B.A.)")
        XCTAssertTrue(resource.hasChildren)
        XCTAssertTrue(resource.assignable, "default for legacy wire without `assignable`")
        XCTAssertTrue(resource.visible, "default for legacy wire without `visible`")
    }

    /// Bare-minimum payload – only `id` + `name` are required.
    /// Used by JSON:API responses that only return identity fields
    /// from `relationships`-include paths.
    func test_decodesMinimalPayload() throws {
        let json = #"""
        {
          "id": "sa-min",
          "name": "Minimal"
        }
        """#
        let resource = try JSONDecoder().decode(StudyAreaResource.self, from: Data(json.utf8))
        XCTAssertEqual(resource.id, "sa-min")
        XCTAssertEqual(resource.description, "")
        XCTAssertFalse(resource.hasChildren)
    }

    func test_resourceType_isFrozen() {
        XCTAssertEqual(StudyAreaResource.type, "study-areas")
    }
}
