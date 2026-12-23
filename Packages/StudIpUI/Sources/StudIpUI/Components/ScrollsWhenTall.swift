//
//  ScrollsWhenTall.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Status views (empty, error) fill the space they are given and centre
//  their content in it. At large text sizes that content can need more
//  height than the space has; squeezed, its texts would end in "…". It
//  scrolls instead.
//

import SwiftUI

struct ScrollsWhenTall: ViewModifier {
    func body(content: Content) -> some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension View {
    /// Fills the available space with the view centred in it, and scrolls
    /// where the view is taller than that space.
    func scrollsWhenTall() -> some View {
        modifier(ScrollsWhenTall())
    }
}

/// Fonts of the status views' title and message at a size factor; 1 is
/// `StudAppFont.title3` and `StudAppFont.subheadline`.
enum StatusTextFont {
    static func title(_ scale: CGFloat) -> Font {
        Font.custom(StudAppFont.faceName(weight: .bold, italic: false), size: 20 * scale, relativeTo: .title3)
    }

    static func message(_ scale: CGFloat) -> Font {
        Font.custom(StudAppFont.faceName(weight: .regular, italic: false), size: 15 * scale, relativeTo: .subheadline)
    }
}
