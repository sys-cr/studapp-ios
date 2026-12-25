//
//  MensaRegistryGateTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Without the registry feature `mensa` and a usable `links.mensa`
//  there is no mensa source, so no tile, no OpenMensa request and no entry in
//  the home tile catalogue.
//

@testable import StudApp
import StudIpCore
import StudIpPlatform
import XCTest

@MainActor
final class MensaRegistryGateTests: XCTestCase {
    private static let openmensa = MensaProvider(kind: .openmensa, canteenIds: [6, 7])

    private static func organization(features: Set<String>, mensa: MensaProvider?) -> Organization {
        Organization(
            id: "gate-probe",
            title: "Gate Probe",
            shortTitle: "probe",
            jsonApiBaseUrl: URL(string: "https://studip.gate.invalid/jsonapi.php/v1/")!,
            oauth2AuthorizeUrl: URL(string: "https://studip.gate.invalid/authorize")!,
            oauth2TokenUrl: URL(string: "https://studip.gate.invalid/token")!,
            oauth2ClientId: "1",
            oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["api"],
            studipVersion: "6.2.6",
            features: features,
            mensaProvider: mensa
        )
    }

    private func gated(features: Set<String>, mensa: MensaProvider?) -> MensaProvider? {
        let org = Self.organization(features: features, mensa: mensa)
        return MainTabShellModel.mensaProvider(of: org, presentation: OrgSnapshotPresentation.resolve(from: org))
    }

    // MARK: - Source

    func test_featureAndLink_yieldTheSource() {
        XCTAssertEqual(self.gated(features: ["courses", "mensa"], mensa: Self.openmensa), Self.openmensa)
    }

    func test_linkWithoutFeature_yieldsNoSource() {
        XCTAssertNil(self.gated(features: ["courses"], mensa: Self.openmensa))
    }

    func test_featureWithoutLink_yieldsNoSource() {
        XCTAssertNil(self.gated(features: ["courses", "mensa"], mensa: nil))
    }

    // MARK: - Tile catalogue

    func test_catalogue_listsMensaOnlyWhenAvailable() {
        let with = HomeWidgetAddSheet.offeredSlots(
            isBlubberAvailable: false, isMensaAvailable: true, isForumAvailable: false
        )
        let without = HomeWidgetAddSheet.offeredSlots(
            isBlubberAvailable: false, isMensaAvailable: false, isForumAvailable: false
        )

        XCTAssertTrue(with.contains(.mensa))
        XCTAssertFalse(without.contains(.mensa))
        XCTAssertEqual(with.filter { $0 != .mensa }, without, "nothing else depends on the mensa")
    }

    func test_catalogue_keepsTheChatGateIndependent() {
        let slots = HomeWidgetAddSheet.offeredSlots(
            isBlubberAvailable: true, isMensaAvailable: false, isForumAvailable: false
        )
        XCTAssertTrue(slots.contains(.blubber))
        XCTAssertFalse(slots.contains(.mensa))
    }

    func test_catalogue_listsForumOnlyWhereTheAppCanReadIt() {
        let with = HomeWidgetAddSheet.offeredSlots(
            isBlubberAvailable: false, isMensaAvailable: false, isForumAvailable: true
        )
        let without = HomeWidgetAddSheet.offeredSlots(
            isBlubberAvailable: false, isMensaAvailable: false, isForumAvailable: false
        )
        XCTAssertEqual(with.filter { $0 != .forum }, without)
        XCTAssertTrue(with.contains(.forum))
        XCTAssertFalse(HomeWidgetSlot.defaultVisible().contains(.forum), "opt-in")
    }

    /// Going back to the default layout hides the chats and deletes their
    /// local data, so it asks like the toggle does.
    func test_resettingTheLayout_asksOnlyWhenChatsAreShown() {
        XCTAssertTrue(HomeWidgetAddSheet.resetRemovesBlubber(from: [.today, .blubber]))
        XCTAssertFalse(HomeWidgetAddSheet.resetRemovesBlubber(from: [.today]))
    }
}
