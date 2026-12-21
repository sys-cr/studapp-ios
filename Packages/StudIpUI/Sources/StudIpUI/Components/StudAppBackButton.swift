//
//  StudAppBackButton.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Leading-slot back button for `StudAppUnifiedNavBar` on push-detail
//  screens. Chevron + previous-screen label in `.primary`, always both.
//

import SwiftUI

/// Back-affordance for the unified nav bar. Pass to `leading:` on a
/// push-detail header.
public struct StudAppBackButton: View {
    private let title: LocalizedStringKey
    private let a11yLabel: LocalizedStringKey
    private let action: () -> Void

    /// Creates the back button with a visible title, a VoiceOver label and an action.
    public init(
        title: LocalizedStringKey,
        a11yLabel: LocalizedStringKey,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.a11yLabel = a11yLabel
        self.action = action
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// A chevron plus title button.
    public var body: some View {
        Button(action: self.action) {
            HStack(spacing: Spacing.s) {
                Image(systemName: "chevron.backward")
                    .studAppSymbolFont(size: 17, weight: .semibold, relativeTo: .body)
                // Always labelled: the user sees where the arrow leads.
                // Long names shrink and, at the largest sizes, truncate.
                Text(self.title)
                    .font(StudAppFont.lato(size: 17))
                    .lineLimit(1)
                    .minimumScaleFactor(self.dynamicTypeSize.isAccessibilitySize ? 0.6 : 0.85)
            }
            .foregroundStyle(.primary)
            .contentShape(Rectangle())
            .frame(minHeight: HitTarget.minimum, alignment: .leading)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(self.a11yLabel))
    }
}

#if DEBUG

    #Preview("Light") {
        VStack(alignment: .leading, spacing: Spacing.l) {
            StudAppBackButton(title: "Kurse", a11yLabel: "Zurück zu Kurse") {}
            StudAppBackButton(title: "Übersicht", a11yLabel: "Zurück zur Übersicht") {}
        }
        .padding()
    }

    #Preview("Dark") {
        VStack(alignment: .leading, spacing: Spacing.l) {
            StudAppBackButton(title: "Kurse", a11yLabel: "Zurück zu Kurse") {}
        }
        .padding()
        .background(StudAppColor.background)
        .preferredColorScheme(.dark)
    }

#endif
