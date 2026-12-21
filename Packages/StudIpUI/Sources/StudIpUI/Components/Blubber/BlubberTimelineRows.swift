//
// BlubberTimelineRows.swift
// StudIpUI / Components / Blubber
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
// Rows a channel timeline inserts between bubbles: the unread divider
// and the gap row that loads older history on demand.
//

import SwiftUI

/// "N new messages" divider; a real element for VoiceOver.
public struct BlubberUnreadDivider: View {
    private let text: String

    /// Creates the divider with the already-localised, pluralised text.
    public init(text: String) {
        self.text = text
    }

    /// The rendered view.
    ///
    /// One arrangement for every type size: the rules give way and the
    /// label wraps downwards. Switching the layout by size would give the
    /// label a second identity, and the accessibility audit then reads the
    /// first one as a label that never grows.
    public var body: some View {
        HStack(spacing: Spacing.s) {
            self.line
            self.label
            self.line
        }
        .padding(.vertical, Spacing.xs)
    }

    /// The label is the accessibility element itself – wrapping it in a
    /// substitute container hides its font from the accessibility audit,
    /// which then reads the divider as not following the type size.
    private var label: some View {
        Text(self.text)
            .font(StudAppFont.footnote.weight(.semibold))
            .foregroundStyle(StudAppColor.accentOnSoft)
            .padding(.horizontal, Spacing.s)
            .padding(.vertical, Spacing.xxs)
            .fixedSize(horizontal: false, vertical: true)
            .background(StudAppColor.accentSoft, in: Capsule())
            .accessibilityAddTraits(.isHeader)
    }

    private var line: some View {
        Rectangle()
            .fill(StudAppColor.accent.opacity(0.4))
            .frame(minWidth: Spacing.m, maxWidth: .infinity)
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

/// Gap between two known windows: names the period and loads it on tap.
public struct BlubberGapRow: View {
    private let title: LocalizedStringKey
    private let periodText: String
    private let isLoading: Bool
    private let action: () -> Void

    /// Creates the row; `periodText` is the formatted date range.
    public init(title: LocalizedStringKey, periodText: String, isLoading: Bool, action: @escaping () -> Void) {
        self.title = title
        self.periodText = periodText
        self.isLoading = isLoading
        self.action = action
    }

    /// The rendered view.
    public var body: some View {
        Button(action: self.action) {
            HStack(spacing: Spacing.s) {
                if self.isLoading {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "arrow.up.circle").accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(self.title).font(StudAppFont.footnote.weight(.semibold))
                    Text(self.periodText).font(StudAppFont.caption).foregroundStyle(StudAppColor.textSecondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, Spacing.s)
            .frame(maxWidth: .infinity, minHeight: HitTarget.minimum)
            .background(StudAppColor.backgroundSecondary, in: RoundedRectangle(cornerRadius: Radius.button))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(self.isLoading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("blubber.timeline.load_older")
    }
}
