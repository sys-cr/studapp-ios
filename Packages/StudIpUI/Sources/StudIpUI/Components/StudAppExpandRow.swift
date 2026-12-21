//
//  StudAppExpandRow.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Footer row for cropped lists. Sits at the bottom of a section that
//  shows only the first N items (Announcements, Courses, Files-per-
//  course). Tapping reveals the rest – in production this triggers
//  paginated loading, not a one-shot expand.
//
//  Visual treatment matches the other liquid-glass cards
//  (`.ultraThinMaterial` + 0.5 pt hairline + soft drop shadow) so the
//  row reads as belonging to the list it terminates.
//

import SwiftUI

/// Tappable footer row labelled "Show N more" with a down chevron.
///
/// The label is a plain `String` (not `LocalizedStringKey`) because the
/// count typically needs interpolation – the caller is responsible for
/// localising the formatted result via `String(localized:)` or a
/// `Localizable.xcstrings` plural entry.
public struct StudAppExpandRow: View {
    private let label: String
    private let action: () -> Void

    /// Creates the row with an already localized label and a tap action.
    public init(
        _ label: String,
        action: @escaping () -> Void
    ) {
        self.label = label
        self.action = action
    }

    /// The label with a down chevron as a button.
    public var body: some View {
        Button(action: self.action) {
            HStack(spacing: Spacing.xs) {
                Text(verbatim: self.label)
                    .font(StudAppFont.lato(size: 15, weight: .semibold))
                Image(systemName: "chevron.down")
                    .studAppSymbolFont(size: 13, weight: .semibold, relativeTo: .footnote)
            }
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Spacing.s + 2)
            .studAppMaterialBackground(
                .ultraThin,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(.secondary.opacity(0.18), lineWidth: 0.5)
            )
            .shadow(color: .black.opacity(0.04), radius: 6, x: 0, y: 2)
        }
        .buttonStyle(.plain)
    }
}

#if DEBUG

    #Preview("Light") {
        VStack(spacing: Spacing.l) {
            StudAppExpandRow("8 weitere anzeigen") {}
            StudAppExpandRow("3 weitere anzeigen") {}
        }
        .padding()
    }

    #Preview("Dark") {
        VStack(spacing: Spacing.l) {
            StudAppExpandRow("8 weitere anzeigen") {}
        }
        .padding()
        .background(StudAppColor.background)
        .preferredColorScheme(.dark)
    }

#endif
