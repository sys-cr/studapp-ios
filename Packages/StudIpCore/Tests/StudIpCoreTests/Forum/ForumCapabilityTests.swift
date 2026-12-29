// ForumCapabilityTests.swift
// StudIpCoreTests / Forum
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// The forum is opt-in per site: the app shows it only where the site
// announces it.

@testable import StudIpCore
import XCTest

final class ForumCapabilityTests: StudIpTestCase {
    func test_forum_isOnOnlyWhereTheSiteAnnouncesIt() {
        XCTAssertFalse(ForumCapability.isEnabled(for: self.organization(features: ["courses"])))
        XCTAssertTrue(ForumCapability.isEnabled(for: self.organization(features: ["courses", "forum"])))
    }

    func test_overview_needsTheSwitchAndAForumTheAppCanRead() {
        XCTAssertTrue(ForumCapability.isOverviewAvailable(for: self.organization(features: ["forum"])))
        XCTAssertFalse(ForumCapability.isOverviewAvailable(for: self.organization(features: [])))
        XCTAssertFalse(
            ForumCapability.isOverviewAvailable(for: self.organization(features: ["forum"], studipVersion: "6.0"))
        )
    }

    private func organization(features: Set<String>, studipVersion: String = "6.3") -> Organization {
        Organization(
            id: "studip.example.org",
            title: "Uni",
            shortTitle: "",
            jsonApiBaseUrl: URL(string: "https://studip.example.org/jsonapi.php/v1/")!,
            oauth2AuthorizeUrl: URL(string: "https://studip.example.org/dispatch.php/api/oauth2/authorize")!,
            oauth2TokenUrl: URL(string: "https://studip.example.org/jsonapi.php/v1/app-connect/token")!,
            oauth2ClientId: "7",
            oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["api"],
            studipVersion: studipVersion,
            features: features
        )
    }
}
