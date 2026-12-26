//
// StudAppTargetTile.swift
// StudIpUI / Components
//
// Tiles that only lead somewhere: a symbol, a word and at most a count or
// a "new" marker. Content (lists, menus) belongs in blocks, not tiles.
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import SwiftUI

/// A destination tile. With a `detail` it runs full width with the text
/// beside the symbol; without, it stacks the title below the symbol so a
/// half-width tile never breaks a word.
public struct StudAppTargetTile: View {
    private let title: Text
    private let detail: LocalizedStringKey?
    private let symbol: StudAppIconTileSource
    private let badge: String?
    private let marker: Bool

    /// Creates a tile.
    ///
    /// - Parameters:
    ///   - title: Destination name.
    ///   - detail: One short line under the title (full-width tiles).
    ///   - symbol: Stud.IP icon or SF Symbol.
    ///   - badge: A count, shown as text.
    ///   - marker: A dot for "something new" when there is no count.
    public init(
        title: LocalizedStringKey,
        detail: LocalizedStringKey? = nil,
        symbol: StudAppIconTileSource,
        badge: String? = nil,
        marker: Bool = false
    ) {
        self.init(title: Text(title), detail: detail, symbol: symbol, badge: badge, marker: marker)
    }

    /// Creates a tile from a finished title, such as a verbatim name.
    public init(
        title: Text,
        detail: LocalizedStringKey? = nil,
        symbol: StudAppIconTileSource,
        badge: String? = nil,
        marker: Bool = false
    ) {
        self.title = title
        self.detail = detail
        self.symbol = symbol
        self.badge = badge
        self.marker = marker
    }

    public var body: some View {
        Group {
            if let detail {
                HStack(spacing: Spacing.m) {
                    StudAppIconTile(self.symbol)
                    VStack(alignment: .leading, spacing: 2) {
                        self.title.font(StudAppFont.lato(size: 17, weight: .semibold))
                        Text(detail)
                            .font(StudAppFont.subheadline)
                            .foregroundStyle(StudAppColor.textSecondary)
                    }
                    Spacer(minLength: 0)
                    self.trailing
                }
            } else {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    HStack(alignment: .top) {
                        StudAppIconTile(self.symbol)
                        Spacer(minLength: 0)
                        self.trailing
                    }
                    self.title
                        .font(StudAppFont.lato(size: 17, weight: .semibold))
                }
            }
        }
        .foregroundStyle(.primary)
        .padding(Spacing.m)
        .frame(maxWidth: .infinity, minHeight: 64, maxHeight: .infinity, alignment: .topLeading)
        .studAppAuroraRim()
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var trailing: some View {
        if let badge {
            Text(verbatim: badge)
                .font(StudAppFont.footnote.weight(.bold))
                .foregroundStyle(StudAppColor.textSecondary)
                .fixedSize()
        }
        if self.marker {
            Circle()
                .fill(StudAppColor.accent)
                .frame(width: 10, height: 10)
                .accessibilityHidden(true)
        }
    }
}

/// A course as a destination tile in its course tone; text is black or
/// white, whichever reads better on the tone.
public struct StudAppCourseTile: View {
    private let title: String
    private let detail: String?
    private let colorGroup: Int?

    /// Creates a tile for a course.
    ///
    /// - Parameters:
    ///   - title: Course title (plain text).
    ///   - detail: Optional second line.
    ///   - colorGroup: Stud.IP colour group; `nil` uses the accent.
    public init(title: String, detail: String? = nil, colorGroup: Int?) {
        self.title = title
        self.detail = detail
        self.colorGroup = colorGroup
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            StudAppHyphenatedText(self.title, size: 15, weight: .bold, relativeTo: .subheadline)
            Spacer(minLength: 0)
            if let detail {
                Text(verbatim: detail).font(StudAppFont.caption)
            }
        }
        .foregroundStyle(StudAppColor.courseTextColor(self.colorGroup))
        .padding(Spacing.m)
        .frame(maxWidth: .infinity, minHeight: 76, maxHeight: .infinity, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(StudAppColor.courseGroupColor(self.colorGroup))
        }
        .accessibilityElement(children: .combine)
    }
}
