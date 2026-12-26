//
//  AccessibilityReportView.swift
//  App / Features / Settings
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Accessibility statement and reporting function per BFSG / EAA
//  (German Accessibility Strengthening Act, applies to mobile apps
//  from 2025-06-28).
//
//  Content:
//    1. Short explanation: what is an accessibility statement and why
//       it exists.
//    2. Status note: which WCAG 2.2 AA requirements we commit to and
//       where we currently stand.
//    3. Report button: opens mailto to the app's own support
//       address (organization record) with a prefilled subject; hidden
//       when the organization carries no support address.
//    4. Pointer to the responsible enforcement authority (BFSG
//       requirement).
//
//  Constraints:
//    - Hit targets >= 44 pt, VoiceOver compliant
//    - 375 pt overflow-free
//    - All strings via Localizable.xcstrings
//

import StudIpCore
import StudIpUI
import SwiftUI

struct AccessibilityReportView: View {
    /// The app's own support; barriers in the app are reported there.
    var supportEmail: String = ProjectAttribution.current.supportEmail

    @Environment(\.openURL) private var openURL
    @State private var unreachableAddress: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                // 1) Explanation
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("feat.settings.legal.accessibility.intro.title")
                        .font(StudAppFont.title3.weight(.semibold))
                    Text("feat.settings.legal.accessibility.intro.body")
                        .font(StudAppFont.body)
                        .foregroundStyle(.primary)
                }

                // 2) Status
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("feat.settings.legal.accessibility.status.title")
                        .font(StudAppFont.headline)
                    Text("feat.settings.legal.accessibility.status.body")
                        .font(StudAppFont.body)
                        .foregroundStyle(.primary)
                }

                // 3) Report button
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("feat.settings.legal.accessibility.report.title")
                        .font(StudAppFont.headline)
                    Text("feat.settings.legal.accessibility.report.body")
                        .font(StudAppFont.body)
                        .foregroundStyle(.primary)

                    if let reportURL = self.reportMailtoURL {
                        Button {
                            self.openURL(reportURL) { accepted in
                                if accepted == false { self.unreachableAddress = self.supportEmail }
                            }
                        } label: {
                            HStack(spacing: Spacing.s) {
                                Image(systemName: "envelope.badge")
                                    .accessibilityHidden(true)
                                Text("feat.settings.legal.accessibility.report.button")
                                    .fontWeight(.semibold)
                                Spacer()
                                Image(systemName: "arrow.up.right.square")
                                    .studAppSymbolFont(size: 13, relativeTo: .footnote)
                                    .foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                            }
                            .padding(.horizontal, Spacing.m)
                            .padding(.vertical, Spacing.s)
                            .frame(minHeight: HitTarget.minimum)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(StudAppColor.brand.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
                            .foregroundStyle(StudAppColor.brand)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(Text("feat.settings.legal.accessibility.report.a11y_hint"))
                    }
                }

                // 4) Enforcement authority (BFSG §16 requirement)
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("feat.settings.legal.accessibility.enforcement.title")
                        .font(StudAppFont.headline)
                    Text("feat.settings.legal.accessibility.enforcement.body")
                        .font(StudAppFont.footnote)
                        .foregroundStyle(StudAppColor.textSecondary)
                }
            }
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.l)
        }
        .background(StudAppColor.background.ignoresSafeArea())
        .noMailAppAlert(address: self.$unreachableAddress)
        .studAppPushedNavBar(title: "feat.settings.legal.accessibility.title", backTitle: "tab.settings.title")
    }

    /// Mailto URL for accessibility reports with a prefilled subject,
    /// addressed to the app's support.
    private var reportMailtoURL: URL? {
        SettingsView.mailtoURL(
            address: self.supportEmail,
            subject: String(localized: "feat.settings.legal.accessibility.report.subject")
        )
    }
}

#Preview("Default") {
    NavigationStack {
        AccessibilityReportView()
    }
}

#Preview("Dark Mode") {
    NavigationStack {
        AccessibilityReportView()
    }
    .preferredColorScheme(.dark)
}

#Preview("Dynamic Type XXL") {
    NavigationStack {
        AccessibilityReportView()
    }
    .environment(\.dynamicTypeSize, .accessibility3)
}
