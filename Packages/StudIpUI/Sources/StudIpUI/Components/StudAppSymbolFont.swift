//
//  StudAppSymbolFont.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Dynamic-Type-aware point sizes for SF Symbols.
//
//  `Font.system(size:weight:)` is a *fixed* size – a glyph set that way
//  stays 13 pt even at the largest accessibility content size, so icons
//  shrink away next to the text they belong to. SwiftUI offers no
//  `relativeTo:` overload for the system font (only `Font.custom` has
//  one), so the scaling is done through `@ScaledMetric`, which reads the
//  content-size category straight out of the environment and therefore
//  also reacts to `.dynamicTypeSize(...)` in previews, snapshot tests and
//  accessibility audits.
//
//  Use it wherever a symbol needs a precise optical size next to Lato
//  text; pick the anchor text style of the text it sits beside.
//

import SwiftUI

/// Applies a system font whose point size grows with Dynamic Type.
public struct StudAppSymbolFont: ViewModifier {
    @ScaledMetric private var scaledSize: CGFloat
    private let weight: Font.Weight
    private let design: Font.Design

    /// - Parameters:
    ///   - size: Point size at the default content size category.
    ///   - weight: Symbol weight.
    ///   - design: Symbol design variant.
    ///   - textStyle: Dynamic Type anchor – usually the style of the
    ///     neighbouring text, so icon and label grow in lockstep.
    public init(
        size: CGFloat,
        weight: Font.Weight = .regular,
        design: Font.Design = .default,
        relativeTo textStyle: Font.TextStyle = .body
    ) {
        self._scaledSize = ScaledMetric(wrappedValue: size, relativeTo: textStyle)
        self.weight = weight
        self.design = design
    }

    /// Applies the scaled system font to the content.
    public func body(content: Content) -> some View {
        content.font(.system(size: self.scaledSize, weight: self.weight, design: self.design))
    }
}

public extension View {
    /// System font at `size` that scales with Dynamic Type, anchored to
    /// `textStyle`. Drop-in replacement for a fixed
    /// `.font(.system(size:weight:))` on `Image(systemName:)`.
    func studAppSymbolFont(
        size: CGFloat,
        weight: Font.Weight = .regular,
        design: Font.Design = .default,
        relativeTo textStyle: Font.TextStyle = .body
    ) -> some View {
        self.modifier(
            StudAppSymbolFont(size: size, weight: weight, design: design, relativeTo: textStyle)
        )
    }
}
