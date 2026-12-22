//
// StudAppHyphenatedText.swift
// StudIpUI / Components
//
// Course and event titles at large text sizes: a long word is split at a
// syllable with a visible hyphen instead of letter by letter.
//
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

import SwiftUI
#if canImport(UIKit)
    import UIKit
#endif

/// Lato text that fills the available width and hyphenates words wider
/// than a line. VoiceOver reads the original string.
public struct StudAppHyphenatedText: View {
    private let text: String
    private let size: CGFloat
    private let weight: Font.Weight
    private let textStyle: Font.TextStyle
    private let alignment: TextAlignment

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var width: CGFloat = 0

    /// Creates the text.
    ///
    /// - Parameters:
    ///   - text: Plain display text.
    ///   - size: Lato point size at the default content size.
    ///   - weight: Lato weight.
    ///   - textStyle: Dynamic Type style the size scales with.
    ///   - alignment: Alignment of the lines.
    public init(
        _ text: String,
        size: CGFloat,
        weight: Font.Weight = .regular,
        relativeTo textStyle: Font.TextStyle,
        alignment: TextAlignment = .leading
    ) {
        self.text = text
        self.size = size
        self.weight = weight
        self.textStyle = textStyle
        self.alignment = alignment
    }

    public var body: some View {
        Text(verbatim: self.displayText)
            .font(.custom(
                StudAppFont.faceName(weight: self.weight, italic: false),
                size: self.size,
                relativeTo: self.textStyle
            ))
            .multilineTextAlignment(self.alignment)
            .frame(maxWidth: .infinity, alignment: self.alignment == .center ? .center : .leading)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }, action: { self.width = $0 })
            .accessibilityLabel(Text(verbatim: self.text))
    }

    /// Lines pre-broken for the measured width. Titles follow the
    /// institution's language, so German hyphenation rules apply.
    private var displayText: String {
        #if canImport(UIKit)
            self.hyphenatedText
        #else
            self.text
        #endif
    }

    #if canImport(UIKit)
        private var hyphenatedText: String {
            guard self.width > 0 else { return self.text }
            let font = StudAppFont.latoUIFont(
                size: self.size,
                weight: self.weight,
                textStyle: self.textStyle.uiTextStyle,
                dynamicTypeSize: self.dynamicTypeSize
            )
            return Hyphenation.lines(
                of: self.text,
                maxWidth: self.width,
                locale: Locale(identifier: "de"),
                measure: { ($0 as NSString).size(withAttributes: [.font: font]).width }
            )
            .joined(separator: "\n")
        }
    #endif
}

#if canImport(UIKit)
    private extension Font.TextStyle {
        var uiTextStyle: UIFont.TextStyle {
            switch self {
            case .largeTitle: .largeTitle
            case .title: .title1
            case .title2: .title2
            case .title3: .title3
            case .headline: .headline
            case .subheadline: .subheadline
            case .callout: .callout
            case .footnote: .footnote
            case .caption: .caption1
            case .caption2: .caption2
            default: .body
            }
        }
    }
#endif
