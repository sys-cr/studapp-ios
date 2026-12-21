//
//  UserSummaryTests.swift
//  StudIpCore / Tests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests for ``UserSummary.from(resource:orgId:)``.
//
//  Focus: the display-name fallback chain, because Stud.IP privacy
//  filters can render `formatted-name` empty – without a fallback the
//  recipient picker chip would look empty, which is hard to interpret
//  in the composer.
//

@testable import StudIpCore
import XCTest

final class UserSummaryTests: StudIpTestCase {
    func test_from_usesFormattedNameWhenPresent() {
        let resource = UserMeResource(
            id: "u-1",
            username: "muellis",
            formattedName: "Prof. Dr. Lisa Müller",
            givenName: "Lisa",
            familyName: "Müller",
            namePrefix: "Prof. Dr.",
            nameSuffix: "",
            permission: "dozent"
        )
        let summary = UserSummary.from(resource: resource, orgId: "dev")
        XCTAssertEqual(summary.id, "u-1")
        XCTAssertEqual(summary.orgId, "dev")
        XCTAssertEqual(summary.username, "muellis")
        XCTAssertEqual(summary.formattedName, "Prof. Dr. Lisa Müller")
    }

    func test_from_fallsBackToCombinedNameWhenFormattedEmpty() {
        // The Stud.IP server's privacy filter may blank out
        // `formatted-name` (e.g. when the university has configured
        // getFullName with stricter visibility). We construct a display
        // name from given + family.
        let resource = UserMeResource(
            id: "u-2",
            username: "jdoe",
            formattedName: "  ",
            givenName: "John",
            familyName: "Doe"
        )
        let summary = UserSummary.from(resource: resource, orgId: "dev")
        XCTAssertEqual(summary.formattedName, "John Doe")
    }

    func test_from_fallsBackToUsernameWhenNamesAllEmpty() {
        // Last fallback: the server delivers nothing but the username.
        // We show the username so the chip is not empty.
        let resource = UserMeResource(
            id: "u-3",
            username: "ghost",
            formattedName: "",
            givenName: "",
            familyName: ""
        )
        let summary = UserSummary.from(resource: resource, orgId: "dev")
        XCTAssertEqual(summary.formattedName, "ghost")
    }

    func test_from_orgIdIsTenantBound() {
        // Tenant isolation: orgId is passed verbatim, not derived from
        // the resource (the resource has no orgId).
        let resource = UserMeResource(id: "u-4", username: "x", formattedName: "X")
        let dev = UserSummary.from(resource: resource, orgId: "dev")
        let nord = UserSummary.from(resource: resource, orgId: "nord")
        XCTAssertEqual(dev.orgId, "dev")
        XCTAssertEqual(nord.orgId, "nord")
        // Identical ID + different org → distinct domain records.
        XCTAssertNotEqual(dev, nord)
    }
}
