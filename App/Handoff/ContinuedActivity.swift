//
//  ContinuedActivity.swift
//  App / Handoff
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  A Spotlight result or a Handoff activity the person opened the app with.
//

import CoreSpotlight
import Foundation
import StudIpPlatform

enum ContinuedActivity: Equatable {
    case spotlight(SpotlightDeepLink)
    /// The id is missing when the sending device left it out; the matching
    /// tab opens all the same.
    case handoff(HandoffCategory, id: String?)

    /// `nil` for an activity the app does not know.
    init?(_ activity: NSUserActivity) {
        if activity.activityType == CSSearchableItemActionType {
            guard
                let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
                let link = SpotlightDeepLink.parse(identifier)
            else { return nil }
            self = .spotlight(link)
        } else if let category = HandoffCategory(rawValue: activity.activityType) {
            self = .handoff(category, id: activity.userInfo?[HandoffUserInfoKey.id] as? String)
        } else {
            return nil
        }
    }
}
