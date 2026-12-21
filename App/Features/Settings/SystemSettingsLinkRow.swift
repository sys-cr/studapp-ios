//
//  SystemSettingsLinkRow.swift
//  App / Features / Settings
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  A settings row that leaves the app for its own page in the iOS Settings
//  app. Permissions and the per-app language live there, not in the app, so
//  the rows that explain them offer the way there instead of only naming it.
//

import StudIpUI
import SwiftUI
import UIKit

/// The app's own page in the iOS Settings app.
enum SystemSettingsLink {
    /// `nil` only if the system constant ever stopped being a URL.
    static var url: URL? {
        URL(string: UIApplication.openSettingsURLString)
    }
}

/// Row that opens the app's page in the iOS Settings app.
struct SystemSettingsLinkRow: View {
    let title: LocalizedStringKey

    @Environment(\.openURL) private var openURL
    @Environment(\.isEnabled) private var isEnabled

    init(_ title: LocalizedStringKey) {
        self.title = title
    }

    var body: some View {
        Button {
            guard let url = SystemSettingsLink.url else { return }
            self.openURL(url)
        } label: {
            HStack(spacing: Spacing.s) {
                Text(self.title)
                    .font(StudAppFont.body)
                    .foregroundStyle(self.isEnabled ? StudAppColor.brand : StudAppColor.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.up.right.square")
                    .studAppSymbolFont(size: 13, relativeTo: .footnote)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: HitTarget.minimum)
            .padding(.vertical, Spacing.xs)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text("feat.settings.open_system.a11y_hint"))
    }
}
