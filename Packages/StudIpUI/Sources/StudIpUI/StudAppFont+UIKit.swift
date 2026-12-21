//
//  StudAppFont+UIKit.swift
//  StudIpUI
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

#if canImport(UIKit)

    import SwiftUI
    import UIKit

    public extension StudAppFont {
        /// UIKit face matching ``lato(size:weight:italic:)``, scaled for a
        /// Dynamic Type size – for measuring text before it is laid out.
        ///
        /// - Parameters:
        ///   - size: Point size at the default content size.
        ///   - weight: Requested weight; collapses onto Lato Regular / Bold.
        ///   - italic: Italic face.
        ///   - textStyle: Style the size scales with (as in `relativeTo:`).
        ///   - dynamicTypeSize: Content size to scale for.
        static func latoUIFont(
            size: CGFloat,
            weight: Font.Weight = .regular,
            italic: Bool = false,
            textStyle: UIFont.TextStyle,
            dynamicTypeSize: DynamicTypeSize
        ) -> UIFont {
            let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(dynamicTypeSize))
            let scaled = UIFontMetrics(forTextStyle: textStyle).scaledValue(for: size, compatibleWith: traits)
            return UIFont(name: self.faceName(weight: weight, italic: italic), size: scaled)
                ?? .systemFont(ofSize: scaled, weight: weight == .regular ? .regular : .bold)
        }
    }

#endif
