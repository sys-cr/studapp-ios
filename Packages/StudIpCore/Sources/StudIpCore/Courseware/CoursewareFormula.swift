//
//  CoursewareFormula.swift
//  StudIpCore
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Finds the formulas Stud.IP's editor writes into a text:
//  `<span class="math-tex">\(…\)</span>` within a line, `\[…\]` or `$$…$$`
//  on a line of its own. Works on the canonical output of
//  `HtmlBodySanitizer`. A formula with nested markup, without delimiters or
//  beyond the limit stays as it is, and so does one that cannot be typeset:
//  the person then reads its LaTeX. Same rules as Android's
//  `CoursewareFormulas`.
//

import Foundation

/// A formula of a text block: its LaTeX without the delimiters.
public struct CoursewareFormula: Hashable, Sendable {
    /// Longest LaTeX that is typeset.
    public static let maxLength = 4_000
    /// Class of the box around a formula on its own line; it scrolls sideways when too wide.
    public static let displayClass = "studapp-formula-display"

    /// LaTeX without the delimiters, entities decoded.
    public let latex: String
    /// Whether it stands on a line of its own.
    public let isDisplay: Bool

    /// Creates a formula.
    public init(latex: String, isDisplay: Bool) {
        self.latex = latex
        self.isDisplay = isDisplay
    }
}

public extension CoursewareFormula {
    /// Whether `html` may hold a formula.
    static func mayOccur(in html: String) -> Bool {
        html.contains("math-tex")
    }

    /// `html` with each formula replaced by what `typeset` makes of it; `nil` keeps the LaTeX.
    static func replacing(in html: String, typeset: (CoursewareFormula) -> String?) -> String {
        guard self.mayOccur(in: html) else { return html }
        return html.replacing(self.span) { match in
            guard match.1.split(separator: " ").contains("math-tex"),
                  let formula = Self(delimited: String(match.2)),
                  let markup = typeset(formula)
            else { return String(match.0) }
            return formula.isDisplay ? "<span class=\"\(Self.displayClass)\">\(markup)</span>" : markup
        }
    }

    private static var span: Regex<(Substring, Substring, Substring)> {
        #/<span\b[^<>]*\bclass="([^"<>]*)"[^<>]*>([^<]*)</span>/#
    }

    private init?(delimited content: String) {
        let text = CoursewareHtmlImages.decodeEntities(content)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "\u{A0}", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let delimiters = [(#"\("#, #"\)"#, false), (#"\["#, #"\]"#, true), ("$$", "$$", true)]
        guard let (open, close, isDisplay) = delimiters.first(where: { open, close, _ in
            text.count >= open.count + close.count && text.hasPrefix(open) && text.hasSuffix(close)
        }) else { return nil }
        let latex = text.dropFirst(open.count).dropLast(close.count).trimmingCharacters(in: .whitespacesAndNewlines)
        guard latex.isEmpty == false, latex.count <= Self.maxLength else { return nil }
        self.init(latex: latex, isDisplay: isDisplay)
    }
}
