//
// StudAppSettingsGroup.swift
// StudIpUI / Components
//
// A group of settings rows: a quiet heading, the rows in one framed block,
// an optional note below. Laid out whole (no lazy list), so every row
// keeps its size and identity while text grows.
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import SwiftUI

/// Heading, framed rows and a note.
public struct StudAppSettingsGroup<Content: View>: View {
    private let title: LocalizedStringKey?
    private let footer: LocalizedStringKey?
    private let content: () -> Content

    /// Creates the group.
    ///
    /// - Parameters:
    ///   - title: Heading above the block; `nil` for none.
    ///   - footer: Note below the block.
    ///   - content: The rows; separate them with ``StudAppSettingsDivider``.
    public init(
        _ title: LocalizedStringKey? = nil,
        footer: LocalizedStringKey? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.footer = footer
        self.content = content
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            if let title {
                StudAppSectionHeading(title)
                    .padding(.horizontal, Spacing.xs)
            }
            VStack(alignment: .leading, spacing: 0) {
                self.content()
            }
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.xs)
            .frame(maxWidth: .infinity, alignment: .leading)
            .studAppAuroraRim()
            if let footer {
                Text(footer)
                    .font(StudAppFont.caption)
                    .foregroundStyle(StudAppColor.textSecondary)
                    .padding(.horizontal, Spacing.xs)
            }
        }
    }
}

/// Hairline between two rows of a ``StudAppSettingsGroup``.
public struct StudAppSettingsDivider: View {
    /// Creates the divider.
    public init() {}

    public var body: some View {
        Divider().padding(.vertical, Spacing.xxs)
    }
}

/// A row that leads to another page: symbol, title, one-line summary and a
/// chevron.
public struct StudAppSettingsLinkLabel: View {
    private let title: LocalizedStringKey
    private let summary: Text?
    private let symbol: StudAppIconTileSource

    /// Creates the label.
    public init(_ title: LocalizedStringKey, summary: Text? = nil, symbol: StudAppIconTileSource) {
        self.title = title
        self.summary = summary
        self.symbol = symbol
    }

    public var body: some View {
        HStack(spacing: Spacing.m) {
            StudAppIconTile(self.symbol)
            VStack(alignment: .leading, spacing: 2) {
                Text(self.title)
                    .font(StudAppFont.body)
                    .foregroundStyle(.primary)
                if let summary {
                    summary
                        .font(StudAppFont.footnote)
                        .foregroundStyle(StudAppColor.textSecondary)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .studAppSymbolFont(size: 13, weight: .semibold, relativeTo: .footnote)
                .foregroundStyle(StudAppColor.textSecondary)
                .accessibilityHidden(true)
        }
        .frame(minHeight: HitTarget.minimum)
        .padding(.vertical, Spacing.xs)
        .contentShape(Rectangle())
    }
}
