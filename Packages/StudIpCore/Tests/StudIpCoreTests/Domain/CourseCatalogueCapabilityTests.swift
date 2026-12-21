//
//  CourseCatalogueCapabilityTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The catalogue stays unless the site switches it off: a site that names
//  no `courseCatalogue` keeps the app's default.
//

@testable import StudIpCore
import XCTest

final class CourseCatalogueCapabilityTests: StudIpTestCase {
    func test_switchedOff_hidesTheCatalogue() {
        let org = self.organization(features: ["courses"], switchedOff: ["courseCatalogue"])
        XCTAssertFalse(CourseCatalogueCapability.isAvailable(for: org))
    }

    func test_announcedOn_keepsTheCatalogue() {
        let org = self.organization(features: ["courses", "courseCatalogue"], switchedOff: [])
        XCTAssertTrue(CourseCatalogueCapability.isAvailable(for: org))
    }

    func test_notNamed_keepsTheCatalogue() {
        // An older plugin, or a record without discovery data.
        XCTAssertTrue(CourseCatalogueCapability.isAvailable(for: self.organization(features: [], switchedOff: [])))
        XCTAssertTrue(CourseCatalogueCapability.isAvailable(
            for: self.organization(features: ["courses"], switchedOff: ["blubber"])
        ))
        XCTAssertTrue(CourseCatalogueCapability.isAvailable(for: nil))
    }

    func test_switchedOffFeatures_surviveTheSnapshot_andOlderSnapshotsReadAsNone() throws {
        let org = self.organization(features: ["courses"], switchedOff: ["courseCatalogue"])
        let data = try JSONEncoder().encode(org)
        let decoded = try JSONDecoder().decode(Organization.self, from: data)
        XCTAssertEqual(decoded.switchedOffFeatures, ["courseCatalogue"])

        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacy.removeValue(forKey: "switchedOffFeatures")
        let older = try JSONDecoder().decode(
            Organization.self,
            from: JSONSerialization.data(withJSONObject: legacy)
        )
        XCTAssertTrue(older.switchedOffFeatures.isEmpty)
        XCTAssertTrue(CourseCatalogueCapability.isAvailable(for: older))
    }

    private func organization(features: Set<String>, switchedOff: Set<String>) -> Organization {
        Organization(
            id: "uni.example",
            title: "Uni",
            shortTitle: "",
            jsonApiBaseUrl: URL.assert("https://uni.example/jsonapi.php/v1/"),
            oauth2AuthorizeUrl: URL.assert("https://uni.example/dispatch.php/api/oauth2/authorize"),
            oauth2TokenUrl: URL.assert("https://uni.example/jsonapi.php/v1/app-connect/token"),
            oauth2ClientId: "7",
            oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["api"],
            studipVersion: "6.3",
            features: features,
            switchedOffFeatures: switchedOff
        )
    }
}
