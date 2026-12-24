//
//  ContinuedActivityTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Spotlight and Handoff activities that launch the app wait for the tabs.
//

import CoreSpotlight
@testable import StudApp
import StudIpCore
import StudIpPlatform
import XCTest

@MainActor
final class ContinuedActivityTests: XCTestCase {
    func test_activityDuringBoot_isKeptUntilHandled() {
        let model = AppSessionModel(dependencies: .makeDefault())
        XCTAssertEqual(model.state, .booting)

        model.continueActivity(HandoffActivity(category: .course, id: "c1", displayTitle: "Kurs").makeNSUserActivity())

        XCTAssertEqual(model.continuedActivity, .handoff(.course, id: "c1"))
        model.continuedActivityHandled()
        XCTAssertNil(model.continuedActivity)
    }

    func test_spotlightResult_isParsed() {
        let activity = NSUserActivity(activityType: CSSearchableItemActionType)
        activity.userInfo = [CSSearchableItemActivityIdentifier: "course:c1"]

        XCTAssertEqual(ContinuedActivity(activity), .spotlight(SpotlightDeepLink(category: .course, id: "c1")))
        XCTAssertNil(ContinuedActivity(NSUserActivity(activityType: "de.example.other")))
    }
}
