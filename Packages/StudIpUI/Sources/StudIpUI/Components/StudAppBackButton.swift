//
//  StudAppBackButton.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Leading-slot back button for `StudAppUnifiedNavBar` on push-detail
//  screens. Chevron + previous-screen label in `.primary`; the chevron
//  stands alone where the label does not fit. The label wraps only
//  between words, never inside one.
//

import SwiftUI

/// Back-affordance for the unified nav bar. Pass to `leading:` on a
/// push-detail header.
public struct StudAppBackButton: View {
    private let title: LocalizedStringResource
    private let a11yLabel: LocalizedStringResource
    private let action: () -> Void

    /// Creates the back button with a visible title, a VoiceOver label and an action.
    public init(
        title: LocalizedStringResource,
        a11yLabel: LocalizedStringResource,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.a11yLabel = a11yLabel
        self.action = action
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale

    /// A chevron plus title button.
    public var body: some View {
        Button(action: self.action) {
            // The name is never cut off. Beside the title, where room is
            // short, the chevron stands alone, as in the system navigation
            // bar. At accessibility sizes the bar gives the button a row of
            // its own, and there the name wraps between words; where its
            // widest word does not fit on one line, the chevron stands alone
            // there too. The VoiceOver label always names the screen it
            // returns to.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Spacing.s) {
                    self.chevron
                    self.label.fixedSize()
                }
                if self.dynamicTypeSize.isAccessibilitySize {
                    HStack(alignment: .firstTextBaseline, spacing: Spacing.s) {
                        self.chevron
                        self.wrappingLabel
                    }
                }
                self.chevron
            }
            .foregroundStyle(.primary)
            .frame(minWidth: HitTarget.minimum, minHeight: HitTarget.minimum, alignment: .leading)
            // After the frame, so the tap target and the accessibility frame
            // cover the full 44 pt and not just the glyphs.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(self.a11yLabel))
    }

    private var label: some View {
        Text(self.title)
            .font(Self.font)
    }

    private var wrappingLabel: some View {
        var resource = self.title
        resource.locale = self.locale
        return WordWrappedText(
            text: Text(self.title),
            words: LineBreakWords.pieces(of: String(localized: resource)),
            font: Self.font,
            alignment: .leading
        )
    }

    private static let font = StudAppFont.lato(size: 17)

    private var chevron: some View {
        Image(systemName: "chevron.backward")
            .studAppSymbolFont(size: 17, weight: .semibold, relativeTo: .body)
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
