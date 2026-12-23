//
//  StudAppAdaptiveRow.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  List row of an icon, text and a trailing mark (badge, chevron). Side
//  by side, at accessibility sizes the icon and the mark would leave the
//  text a narrow strip, so there they share a row above the text, which
//  then has the full width.
//

import SwiftUI

/// Leading icon, content and trailing marks; stacked at accessibility sizes.
public struct StudAppAdaptiveRow<Leading: View, Content: View, Trailing: View>: View {
    private let spacing: CGFloat
    private let minTrailingGap: CGFloat
    private let leading: () -> Leading
    private let content: () -> Content
    private let trailing: () -> Trailing

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Creates the row. `minTrailingGap` is the least room between the
    /// content and the trailing marks when they sit side by side.
    public init(
        spacing: CGFloat = Spacing.m,
        minTrailingGap: CGFloat = 0,
        @ViewBuilder leading: @escaping () -> Leading,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder trailing: @escaping () -> Trailing
    ) {
        self.spacing = spacing
        self.minTrailingGap = minTrailingGap
        self.leading = leading
        self.content = content
        self.trailing = trailing
    }

    /// Side by side, or stacked at accessibility sizes.
    public var body: some View {
        if self.dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: Spacing.s) {
                HStack(spacing: self.spacing) {
                    self.leading()
                    Spacer(minLength: 0)
                    self.trailing()
                }
                self.content()
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            HStack(spacing: self.spacing) {
                self.leading()
                self.content()
                Spacer(minLength: self.minTrailingGap)
                self.trailing()
            }
        }
    }
}
