//
// StudAppColorSchemeCard.swift
// StudIpUI / Components
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// One choice in the colour-scheme picker: the band, the nine course
// tones, name and short description. Selection shows as a check mark
// and a stronger rim, never by colour alone.
//

import SwiftUI

/// A card presenting one ``StudAppColorScheme``.
public struct StudAppColorSchemeCard: View {
    private let scheme: StudAppColorScheme
    private let name: Text
    private let detail: Text
    private let isSelected: Bool

    /// Creates a card.
    ///
    /// - Parameters:
    ///   - scheme: the scheme whose band and course tones are shown.
    ///   - name: localised scheme name.
    ///   - detail: one short line describing it.
    ///   - isSelected: whether this is the active scheme.
    public init(scheme: StudAppColorScheme, name: Text, detail: Text, isSelected: Bool) {
        self.scheme = scheme
        self.name = name
        self.detail = detail
        self.isSelected = isSelected
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            RoundedRectangle(cornerRadius: Radius.button, style: .continuous)
                .fill(LinearGradient(
                    colors: self.scheme.band.map { Color(hex: $0) },
                    startPoint: .leading,
                    endPoint: .trailing
                ))
                .frame(height: 30)
                .accessibilityHidden(true)
            HStack(spacing: 4) {
                ForEach(Array(self.scheme.palette.enumerated()), id: \.offset) { _, tone in
                    Circle().fill(Color(hex: tone)).frame(width: 12, height: 12)
                }
            }
            .accessibilityHidden(true)
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    self.name.font(StudAppFont.subheadline.weight(.bold))
                    self.detail
                        .font(StudAppFont.caption)
                        .foregroundStyle(StudAppColor.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if self.isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(StudAppColor.accentOnSoft)
                        .accessibilityHidden(true)
                }
            }
        }
        .padding(Spacing.m)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            StudAppColor.backgroundSecondary,
            in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .strokeBorder(
                    self
                        .isSelected ? AnyShapeStyle(StudAppColor.accentOnSoft) :
                        AnyShapeStyle(StudAppColor.backgroundTertiary),
                    lineWidth: self.isSelected ? 2 : 1
                )
        )
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(self.isSelected ? [.isButton, .isSelected] : .isButton)
    }
}
