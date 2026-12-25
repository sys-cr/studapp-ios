//
//  CoursesRootModelTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The catalogue segment of the courses tab: gone for a lecturer and on a
//  site whose discovery switches `courseCatalogue` off; kept when the site
//  does not name the feature or no organisation can be read.
//

@testable import StudApp
import StudIpCore
import XCTest

@MainActor
final class CoursesRootModelTests: XCTestCase {
    func test_catalogueSwitchedOff_hidesTheSegment_andFallsBackToEnrolled() async {
        let model = self.model(organization: Self.organization(switchedOff: ["courseCatalogue"]))

        await model.loadAvailability()

        XCTAssertFalse(model.isCatalogueAvailable)
        XCTAssertFalse(model.showsViewModePicker)
        XCTAssertEqual(model.effectiveViewMode(.catalogue), .enrolled)
    }

    func test_catalogueNotNamed_keepsTheSegment() async {
        let model = self.model(organization: Self.organization(switchedOff: ["blubber"]))

        await model.loadAvailability()

        XCTAssertTrue(model.showsViewModePicker)
        XCTAssertEqual(model.effectiveViewMode(.catalogue), .catalogue)
    }

    func test_withoutOrganization_keepsTheSegment() async {
        let model = self.model(organization: nil)

        await model.loadAvailability()

        XCTAssertTrue(model.showsViewModePicker)
    }

    func test_lecturer_seesNoSegment_evenWithTheCatalogueOn() async {
        let model = self.model(organization: Self.organization(switchedOff: []), role: .dozent)

        await model.loadAvailability()
        await model.loadRole()

        XCTAssertFalse(model.showsViewModePicker)
        XCTAssertEqual(model.effectiveViewMode(.catalogue), .enrolled)
    }

    func test_forumOverview_needsASiteThatSwitchedTheForumOn() async {
        let unread = self.model(organization: nil)
        await unread.loadAvailability()
        XCTAssertFalse(unread.isForumOverviewAvailable)

        let unnamed = self.model(organization: Self.organization(switchedOff: []))
        await unnamed.loadAvailability()
        XCTAssertFalse(unnamed.isForumOverviewAvailable, "an older plugin does not name the forum")

        let on = self.model(organization: Self.organization(switchedOff: [], features: ["forum"]))
        await on.loadAvailability()
        XCTAssertTrue(on.isForumOverviewAvailable)

        let off = self.model(organization: Self.organization(switchedOff: ["forum"]))
        await off.loadAvailability()
        XCTAssertFalse(off.isForumOverviewAvailable)
    }

    // MARK: - Helpers

    private func model(organization: Organization?, role: GlobalRole? = .autor) -> CoursesRootModel {
        CoursesRootModel(
            loadCurrentRole: { role },
            clientProvider: { _ in throw CancellationError() },
            orgIdProvider: { nil },
            webRootProvider: { nil },
            organizationProvider: { organization }
        )
    }

    private static func organization(switchedOff: Set<String>, features: Set<String> = ["courses"]) -> Organization {
        Organization(
            id: "uni.example",
            title: "Uni",
            shortTitle: "",
            jsonApiBaseUrl: URL(string: "https://uni.example/jsonapi.php/v1/")!,
            oauth2AuthorizeUrl: URL(string: "https://uni.example/dispatch.php/api/oauth2/authorize")!,
            oauth2TokenUrl: URL(string: "https://uni.example/jsonapi.php/v1/app-connect/token")!,
            oauth2ClientId: "7",
            oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["api"],
            studipVersion: "6.3",
            features: features,
            switchedOffFeatures: switchedOff
        )
    }
}
