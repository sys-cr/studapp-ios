//
//  AppSessionModelLoginTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudApp
import StudIpCore
import StudIpPlatform
import StudIpUI
import XCTest

@MainActor
final class AppSessionModelLoginTests: XCTestCase {
    private func makeModel() -> AppSessionModel {
        AppSessionModel(dependencies: AppDependencies.makeDefault())
    }

    /// A second sign-in in the same process must be observable: the login
    /// view model after a logout may not carry the previous completion flag.
    func test_logout_providesFreshLoginViewModel() async throws {
        let model = self.makeModel()
        await model.bootstrap()
        let first = try XCTUnwrap(model.loginViewModel)

        await model.logout()

        let second = try XCTUnwrap(model.loginViewModel)
        XCTAssertFalse(first === second)
        XCTAssertFalse(second.didCompleteLogin)
        XCTAssertNil(second.authorizing)
        XCTAssertEqual(model.state, .needsLogin)
    }

    /// The tabs open in the school's colours right after the sign-in, not
    /// only after the next start of the app.
    func test_completeLogin_appliesTheSchoolsColours() async throws {
        let orgId = "colour-probe.example"
        let deps = AppDependencies.makeDefault()
        let base = try XCTUnwrap(URL(string: "https://\(orgId)/"))
        let organization = Organization(
            id: orgId, title: "Colour probe", shortTitle: "Colours",
            jsonApiBaseUrl: base, oauth2AuthorizeUrl: base, oauth2TokenUrl: base,
            oauth2ClientId: "probe", oauth2RedirectUri: "de.studapp2.open:/oauth2/callback",
            oauth2Scopes: ["api"], studipVersion: "6.0", features: [],
            accentColorHex: "#7A0000"
        )
        let now = Date()
        try await deps.sessionStateRepository.save(SessionState(
            orgId: orgId, loggedInAt: now, lastForegroundAt: now,
            orgSnapshot: JSONEncoder().encode(organization)
        ))
        let model = AppSessionModel(dependencies: deps)
        XCTAssertNil(deps.colorSchemeProvider.location)

        await model.completeLogin()

        XCTAssertEqual(model.state, .loggedIn)
        XCTAssertEqual(deps.colorSchemeProvider.location, StudAppColorScheme.location(accentHex: "#7A0000"))
        await model.logout()
        XCTAssertNil(deps.colorSchemeProvider.location)
    }

    func test_hardReset_providesFreshLoginViewModel() async throws {
        let model = self.makeModel()
        await model.bootstrap()
        let first = try XCTUnwrap(model.loginViewModel)

        await model.hardReset()

        let second = try XCTUnwrap(model.loginViewModel)
        XCTAssertFalse(first === second)
        XCTAssertEqual(model.state, .needsLogin)
    }
}
