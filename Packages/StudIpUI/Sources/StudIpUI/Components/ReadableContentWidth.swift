//
//  ReadableContentWidth.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Caps content to a comfortable reading width on regular-width layouts
//  (iPad, unfolded iPhone Duo) so the detail column does not stretch
//  long-form text and forms across its full width. A no-op on compact
//  width, where content fills the screen as before.
//

import SwiftUI

/// Centers content and caps its width on regular-width layouts. On compact
/// width it passes the content through unchanged.
public struct ReadableContentWidthModifier: ViewModifier {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    /// Largest width the content is allowed to take on regular width.
    private let maxWidth: CGFloat

    /// Creates the modifier with an upper width bound.
    public init(maxWidth: CGFloat) {
        self.maxWidth = maxWidth
    }

    /// Applies the width cap on regular width; leaves compact untouched.
    public func body(content: Content) -> some View {
        if self.horizontalSizeClass == .regular {
            content
                .frame(maxWidth: self.maxWidth)
                .frame(maxWidth: .infinity)
        } else {
            content
        }
    }
}

public extension View {
    /// Caps the content to a comfortable reading width and centers it on
    /// regular-width layouts (iPad, unfolded iPhone Duo); a no-op on
    /// compact width (iPhone, folded Duo).
    ///
    /// - Parameter maxWidth: Upper width bound on regular width. The
    ///   default suits long-form reading text and single-column forms.
    func readableContentWidth(_ maxWidth: CGFloat = 720) -> some View {
        modifier(ReadableContentWidthModifier(maxWidth: maxWidth))
    }
}
