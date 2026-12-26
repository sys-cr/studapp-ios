//
//  StudAppListRow.swift
//  StudIpUI
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Generic list row – title, optional subtitle, optional leading icon
//  (SF Symbol), automatic chevron when navigable.
//
//  Constraints:
//     – Hit target ≥ 44 pt (HIG minimum, here via `frame(minHeight:)`).
//     – Status never via color alone; icon + text always combined.
//

import SwiftUI

/// Configuration of a list row for selection lists or settings lists.
///
/// Used in the org-selection UI and the Settings tab.
/// Concrete feature wrappers (`OrgListRow` etc.) live in feature code,
/// **not** here – `StudIpUI` knows no domain types.
public struct StudAppListRow: View {
    private let title: Text
    private let subtitle: LocalizedStringKey?
    private let leadingSystemImage: String?
    private let leadingTint: Color?
    private let isNavigable: Bool
    private let isSelected: Bool

    /// - Parameters:
    ///   - title: Main label (localized or `LocalizedStringKey("…")`).
    ///   - subtitle: Optional secondary info below the title.
    ///   - leadingSystemImage: Optional SF Symbol name (e.g. `"building.columns"`).
    ///   - leadingTint: Optional override for the icon tint. Default = the colour scheme's accent.
    ///   - isNavigable: If `true`, a chevron `›` is shown on the trailing edge.
    ///   - isSelected: If `true`, the row gets a subtle accent highlight.
    public init(
        title: LocalizedStringKey,
        subtitle: LocalizedStringKey? = nil,
        leadingSystemImage: String? = nil,
        leadingTint: Color? = nil,
        isNavigable: Bool = true,
        isSelected: Bool = false
    ) {
        self.init(
            title: Text(title), subtitle: subtitle, leadingSystemImage: leadingSystemImage,
            leadingTint: leadingTint, isNavigable: isNavigable, isSelected: isSelected
        )
    }

    /// A row with a title that is data, such as a person's name: shown as it
    /// is, never looked up or read as Markdown.
    public init(
        verbatimTitle: String,
        subtitle: LocalizedStringKey? = nil,
        leadingSystemImage: String? = nil,
        isNavigable: Bool = true,
        isSelected: Bool = false
    ) {
        self.init(
            title: Text(verbatim: verbatimTitle), subtitle: subtitle, leadingSystemImage: leadingSystemImage,
            leadingTint: nil, isNavigable: isNavigable, isSelected: isSelected
        )
    }

    private init(
        title: Text,
        subtitle: LocalizedStringKey?,
        leadingSystemImage: String?,
        leadingTint: Color?,
        isNavigable: Bool,
        isSelected: Bool
    ) {
        self.title = title
        self.subtitle = subtitle
        self.leadingSystemImage = leadingSystemImage
        self.leadingTint = leadingTint
        self.isNavigable = isNavigable
        self.isSelected = isSelected
    }

    /// Optional leading icon followed by the row content.
    public var body: some View {
        HStack(spacing: Spacing.m) {
            if let leadingSystemImage {
                Image(systemName: leadingSystemImage)
                    .studAppSymbolFont(size: 22, weight: .medium, relativeTo: .title2)
                    .foregroundStyle(self.iconColor)
                    .frame(width: 28, alignment: .center)
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: Spacing.xxs) {
                self.title
                    .font(StudAppFont.body)
                    .fontWeight(.medium)
                    .foregroundStyle(.primary)
                if let subtitle {
                    Text(subtitle)
                        .font(StudAppFont.subheadline)
                        .foregroundStyle(StudAppColor.textSecondary)
                }
            }

            Spacer(minLength: Spacing.s)

            if self.isNavigable {
                Image(systemName: "chevron.right")
                    .studAppSymbolFont(size: 13, weight: .semibold, relativeTo: .footnote)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.vertical, Spacing.m)
        .padding(.horizontal, Spacing.l)
        .frame(minHeight: HitTarget.minimum)
        .background(self.rowBackground)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(self.isNavigable ? .isButton : [])
    }

    // MARK: - Styling

    private var iconColor: Color {
        if let leadingTint { return leadingTint }
        return StudAppColor.accent
    }

    @ViewBuilder
    private var rowBackground: some View {
        if self.isSelected {
            StudAppColor.accent
                .opacity(0.10)
        } else {
            Color.clear
        }
    }
}

// MARK: - Previews

#Preview("Default") {
    List {
        StudAppListRow(
            title: "Universität Nordstadt",
            subtitle: "NORD",
            leadingSystemImage: "building.columns"
        )
        StudAppListRow(
            title: "Technische Universität Berlin",
            subtitle: "TU Südstadt",
            leadingSystemImage: "building.columns"
        )
        StudAppListRow(
            title: "Universität Weststadt",
            subtitle: "UOS",
            leadingSystemImage: "building.columns"
        )
    }
    .listStyle(.plain)
}

#Preview("Selected") {
    List {
        StudAppListRow(
            title: "Universität Nordstadt",
            subtitle: "NORD",
            leadingSystemImage: "building.columns",
            isSelected: true
        )
    }
    .listStyle(.plain)
}

#Preview("No Icon, Not Navigable") {
    List {
        StudAppListRow(
            title: "App-Version",
            subtitle: "2.0.0 (Build 42)",
            isNavigable: false
        )
    }
    .listStyle(.plain)
}

#Preview("Dark Mode") {
    List {
        StudAppListRow(
            title: "Universität Nordstadt",
            subtitle: "NORD",
            leadingSystemImage: "building.columns"
        )
    }
    .listStyle(.plain)
    .preferredColorScheme(.dark)
}

#Preview("Accessibility XXL") {
    List {
        StudAppListRow(
            title: "Universität Nordstadt",
            subtitle: "NORD",
            leadingSystemImage: "building.columns"
        )
    }
    .listStyle(.plain)
    .environment(\.dynamicTypeSize, .accessibility3)
}
