//
//  LineBreakWords.swift
//  StudIpUI / Components
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The pieces of a text that a line break must not split. Views lay
//  them out hidden to learn the width of the widest one, so they can
//  pick a layout in which no word is broken across two lines.
//

import SwiftUI

enum LineBreakWords {
    /// Words, split at white space; a hyphenated word also at its
    /// hyphens, with each hyphen kept on the part before it.
    static func pieces(of text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).flatMap { word -> [String] in
            let parts = word.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
            return parts.enumerated().map { index, part in index < parts.count - 1 ? part + "-" : part }
        }
    }
}

/// `text` wrapped over as many lines as it needs, with an ideal width of
/// its widest word in `font`. `ViewThatFits` therefore only picks it
/// where every word fits on a line of its own.
struct WordWrappedText: View {
    let text: Text
    let words: [String]
    let font: Font
    var alignment: HorizontalAlignment = .center

    var body: some View {
        ZStack(alignment: Alignment(horizontal: self.alignment, vertical: .top)) {
            ForEach(Array(self.words.enumerated()), id: \.offset) { _, word in
                Text(verbatim: word)
                    .font(self.font)
                    .fixedSize()
                    .hidden()
            }
            self.text
                .font(self.font)
                .fixedSize(horizontal: false, vertical: true)
                .frame(idealWidth: 0)
        }
    }
}

/// Text whose plain words are known, so a view can keep them whole: a
/// localized key or text people wrote. A ready-made `Text` does not tell
/// its words.
enum TextSource {
    case localized(LocalizedStringResource)
    case verbatim(String)
    case text(Text)

    var text: Text {
        switch self {
        case let .localized(resource): Text(resource)
        case let .verbatim(string): Text(verbatim: string)
        case let .text(text): text
        }
    }

    /// The words as shown in `locale`; `nil` for a ready-made `Text`.
    func words(locale: Locale) -> [String]? {
        switch self {
        case var .localized(resource):
            resource.locale = locale
            return LineBreakWords.pieces(of: String(localized: resource))
        case let .verbatim(string):
            return LineBreakWords.pieces(of: string)
        case .text:
            return nil
        }
    }
}

/// Text that wraps over as many lines as it needs, but only between
/// words. Where its widest word does not fit on one line, it steps down
/// in size until it does; at the smallest step a word may still break.
public struct StudAppWordSafeText: View {
    let source: TextSource
    /// The font at a size factor; 1 is the regular size.
    let font: (CGFloat) -> Font
    var alignment: HorizontalAlignment = .center

    @Environment(\.locale) private var locale

    init(source: TextSource, font: @escaping (CGFloat) -> Font, alignment: HorizontalAlignment = .center) {
        self.source = source
        self.font = font
        self.alignment = alignment
    }

    /// Text people wrote, shown as typed. `font` gives the font at a size
    /// factor, 1 being the regular size.
    public init(verbatim: String, alignment: HorizontalAlignment = .leading, font: @escaping (CGFloat) -> Font) {
        self.init(source: .verbatim(verbatim), font: font, alignment: alignment)
    }

    /// Localized text. `font` gives the font at a size factor, 1 being the
    /// regular size.
    public init(
        _ resource: LocalizedStringResource,
        alignment: HorizontalAlignment = .leading,
        font: @escaping (CGFloat) -> Font
    ) {
        self.init(source: .localized(resource), font: font, alignment: alignment)
    }

    public var body: some View {
        if let words = self.source.words(locale: self.locale) {
            ViewThatFits(in: .horizontal) {
                ForEach(Self.scales, id: \.self) { scale in
                    WordWrappedText(
                        text: self.source.text,
                        words: words,
                        font: self.font(scale),
                        alignment: self.alignment
                    )
                }
            }
        } else {
            self.source.text
                .font(self.font(1))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Size factors to try, largest first.
    private static var scales: [CGFloat] {
        [1, 0.85, 0.7, 0.6, 0.5]
    }
}
