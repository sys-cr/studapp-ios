//
//  HelpOverviewView.swift
//  App / Features / Settings
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Every in-app help topic in one list, reached from the settings'
//  quick access. The same short texts the screens offer in their menus.
//

import StudIpUI
import SwiftUI

struct HelpOverviewView: View {
    /// In the order a newcomer meets the screens.
    private static let topics: [HelpTopic] = [
        .home, .schedule, .files, .messages, .coursesAndSemester, .courseDetail, .announcements, .blubber, .profile
    ]

    @State private var selected: HelpTopic?

    var body: some View {
        ScrollView {
            StudAppSettingsGroup {
                ForEach(Array(Self.topics.enumerated()), id: \.element.id) { index, topic in
                    if index > 0 { StudAppSettingsDivider() }
                    Button { self.selected = topic } label: {
                        StudAppSettingsLinkLabel(topic.title, symbol: .systemImage(topic.systemImage))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settings.help.\(topic.id)")
                }
            }
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.m)
        }
        .background(StudAppColor.background)
        .studAppPushedNavBar(title: "feat.settings.quick.help", backTitle: "tab.settings.title")
        .helpSheet(topic: self.$selected)
    }
}
