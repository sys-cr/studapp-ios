//
//  AppSessionModelLoginTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudApp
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
