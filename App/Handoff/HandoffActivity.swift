// HandoffActivity.swift
// App / Handoff
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// NSUserActivity factory + SwiftUI helper for Handoff. Each
// detail view (course / announcement / event / file) sets the active
// activity via the `.handoffActivity(...)` modifier – Handoff then
// picks the activity up and offers continuation on nearby Apple
// devices.
// Privacy invariant : `userInfo` only carries the Stud.IP
// UUID + the category name. The display title used by the
// continuation bubble may be PII-shaped (course title), but Apple's
// Handoff stack is end-to-end-encrypted between the devices signed in
// to the same Apple Account – that surface is acceptable for "campus
// title" data.
// Lifecycle:
// - iOS 2.0 is **send-only**: the activity is set as `currentUserActivity`
// while the detail view is on-screen.
// - Receiving continues with iPad 2.2 – registers
// `NSUserActivityTypes` in `Info.plist` and handles
// `onContinueUserActivity` at the App level. Not in scope here.

import Foundation
import StudIpCore
import SwiftUI

// MARK: - Activity categories

/// Categories the app currently supports for Handoff. The raw value
/// maps to the activity-type string used by `NSUserActivityTypes`.
public enum HandoffCategory: String, Sendable, CaseIterable {
    case course = "de.studapp2.open.activity.course"
    case announcement = "de.studapp2.open.activity.announcement"
    case event = "de.studapp2.open.activity.event"
    case file = "de.studapp2.open.activity.file"

    /// User-facing label, used as the activity's `title` (shown in the
    /// continuation bubble on the receiving device).
    public var displayCategory: LocalizedStringKey {
        switch self {
        case .course: "feat.handoff.category.course"
        case .announcement: "feat.handoff.category.announcement"
        case .event: "feat.handoff.category.event"
        case .file: "feat.handoff.category.file"
        }
    }
}

/// Identifier payload that travels via Handoff. Plain
/// (category, id, title) – no PII beyond what would already appear on
/// the screen the user was looking at.
public struct HandoffActivity: Sendable, Hashable {
    public let category: HandoffCategory
    public let id: String
    /// Visible title for the continuation bubble (e.g. course name).
    public let displayTitle: String

    public init(category: HandoffCategory, id: String, displayTitle: String) {
        self.category = category
        self.id = id
        self.displayTitle = displayTitle
    }

    /// Builds the `NSUserActivity` value SwiftUI hands to UIKit. The
    /// activity is eligible for Handoff only. System search is fed by the
    /// app's own CoreSpotlight index, which carries a domain identifier and
    /// is wiped on sign-out; activity entries have no domain and would stay
    /// searchable after sign-out.
    public func makeNSUserActivity() -> NSUserActivity {
        let activity = NSUserActivity(activityType: self.category.rawValue)
        activity.title = self.displayTitle
        activity.userInfo = [
            HandoffUserInfoKey.category: self.category.rawValue,
            HandoffUserInfoKey.id: self.id
        ]
        activity.requiredUserInfoKeys = [HandoffUserInfoKey.category, HandoffUserInfoKey.id]
        activity.isEligibleForHandoff = true
        activity.isEligibleForSearch = false
        activity.isEligibleForPrediction = false // Siri Shortcuts excluded – keeps the system suggestion bar PII-clean.
        return activity
    }
}

/// String constants for the user-info keys. Centralized so the
/// receiving side (iPad 2.2 or future macOS host) reads them via the
/// same constants – no string typos across the API boundary.
public enum HandoffUserInfoKey {
    public static let category = "category"
    public static let id = "id"
}

// MARK: - SwiftUI helper

public extension View {
    /// Marks the receiver's lifetime as an active Handoff activity.
    /// SwiftUI handles activation / suspension automatically – the
    /// activity is set as `current` when the view appears and
    /// resigned when it leaves the hierarchy.
    /// - Parameters:
    ///   - activity: When `nil` (e.g. detail view still loading) the
    ///     modifier is a no-op so the receiver does not advertise an
    ///     incomplete activity to the system.
    ///   - category: The kind of activity, which decides the type the
    ///     system sees and therefore what another device can continue.
    func handoffActivity(_ activity: HandoffActivity?, for category: HandoffCategory) -> some View {
        // SwiftUI's `userActivity(_:isActive:_:)` handles the active
        // / suspended flip; we just project the optional payload
        // through it. Note that the `category` argument is the
        // statically-known activity type – needed so SwiftUI keeps
        // the same `NSUserActivity` instance across body re-renders
        // (otherwise it would create + destroy activities on every
        // `viewState` change).
        self.userActivity(
            category.rawValue,
            isActive: activity != nil,
            { ns in
                guard let activity else { return }
                ns.title = activity.displayTitle
                ns.userInfo = [
                    HandoffUserInfoKey.category: activity.category.rawValue,
                    HandoffUserInfoKey.id: activity.id
                ]
                ns.requiredUserInfoKeys = [HandoffUserInfoKey.category, HandoffUserInfoKey.id]
                ns.isEligibleForHandoff = true
                ns.isEligibleForSearch = false
                ns.isEligibleForPrediction = false
            }
        )
    }
}
