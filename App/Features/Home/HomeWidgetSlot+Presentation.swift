// HomeWidgetSlot+Presentation.swift
// App / Features / Home
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// Title and symbol of each home widget slot for the widget catalog.

import StudIpPlatform
import SwiftUI

extension HomeWidgetSlot {
    /// Localized title shown in the "Add widget" toggle list.
    var titleKey: LocalizedStringKey {
        switch self {
        case .today: "feat.home.widget_add.slot.today"
        case .announcements: "feat.home.widget_add.slot.announcements"
        case .recentCourses: "feat.home.widget_add.slot.recent_courses"
        case .recentFiles: "feat.home.widget_add.slot.recent_files"
        case .recentMessages: "feat.home.widget_add.slot.recent_messages"
        case .profile: "feat.home.widget_add.slot.profile"
        case .pinnedCourses: "feat.home.widget_add.slot.pinned_courses"
        case .mensa: "feat.home.widget_add.slot.mensa"
        case .blubber: "feat.home.widget_add.slot.blubber"
        case .forum: "feat.home.widget_add.slot.forum"
        }
    }

    /// SF Symbol shown next to the toggle.
    var systemImageName: String {
        switch self {
        case .today: "calendar.day.timeline.left"
        case .announcements: "newspaper"
        case .recentCourses: "graduationcap"
        case .recentFiles: "folder"
        case .recentMessages: "tray"
        case .profile: "person.crop.circle"
        case .pinnedCourses: "pin.circle"
        case .mensa: "fork.knife"
        case .blubber: "bubble.left.and.bubble.right"
        case .forum: "text.bubble"
        }
    }
}
