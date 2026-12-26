//
//  SettingsDetailsTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudApp
import StudIpCore
import StudIpPlatform
import SwiftUI
import XCTest

@MainActor
final class SettingsDetailsTests: XCTestCase {
    private let orgId = "settings-details.example"

    func test_signOut_forgetsTheLanguageOfTheStudIpProfile_andKeepsTheSwitch() throws {
        let suite = "SettingsDetailsTests"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("en", forKey: AppLanguagePreference.resolvedKey)
        defaults.set(true, forKey: AppLanguagePreference.followKey)

        DeviceTraces.removeTenantKeys(from: defaults)

        XCTAssertNil(defaults.string(forKey: AppLanguagePreference.resolvedKey))
        XCTAssertTrue(defaults.bool(forKey: AppLanguagePreference.followKey))
    }

    func test_directoryLink_isShownAsWritten_withASymbolTheSystemKnows() throws {
        let known = try self.link(label: "tab.settings.title", icon: "globe")
        XCTAssertEqual(known.displayLabel, Text(verbatim: "tab.settings.title"))
        XCTAssertEqual(known.symbolName, "globe")

        let unknown = try self.link(label: nil, icon: "no.such.symbol")
        XCTAssertEqual(unknown.symbolName, ExternalLinkType.library.defaultSymbolName)
    }

    func test_profile_isShownBeforeTheLanguageArrives() async throws {
        CannedServer.reset()
        defer { CannedServer.reset() }
        let before = UserDefaults.standard.string(forKey: AppLanguagePreference.resolvedKey)
        defer { UserDefaults.standard.set(before, forKey: AppLanguagePreference.resolvedKey) }
        CannedServer.respond { _ in
            .init(json: #"{"data":{"type":"users","id":"me","attributes":{"username":"me","formatted-name":"Me"}}}"#)
        }
        CannedServer.hold(UserLanguageCapability.route)
        let controller = PersistenceController(inMemory: true)
        let sessions = CoreDataSessionStateRepository(controller: controller)
        try await sessions.save(self.session())
        let viewModel = ProfileViewModel(
            profileRepository: CoreDataUserProfileRepository(controller: controller),
            jsonApiClientFactory: CannedClientFactory.make(orgId: self.orgId),
            sessionStateRepository: sessions
        )

        let load = Task { await viewModel.load() }
        await CannedServer.waitForRequest(containing: UserLanguageCapability.route)

        if case .loaded = viewModel.viewState {} else { XCTFail("not shown yet: \(viewModel.viewState)") }
        CannedServer.release(UserLanguageCapability.route)
        await load.value
    }

    private func link(label: String?, icon: String?) throws -> ExternalLink {
        try ExternalLink(
            type: .library, label: label, url: XCTUnwrap(URL(string: "https://library.example.org")), icon: icon
        )
    }

    private func session() throws -> SessionState {
        let base = try XCTUnwrap(URL(string: "https://\(self.orgId)/"))
        let organization = Organization(
            id: self.orgId, title: "Probe", shortTitle: "Probe",
            jsonApiBaseUrl: base, oauth2AuthorizeUrl: base, oauth2TokenUrl: base,
            oauth2ClientId: "probe", oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["api"], studipVersion: "6.0", features: [UserLanguageCapability.featureKey]
        )
        return try SessionState(
            orgId: self.orgId, loggedInAt: Date(), lastForegroundAt: Date(),
            orgSnapshot: JSONEncoder().encode(organization)
        )
    }
}
