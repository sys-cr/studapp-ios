//
//  CoursewareFormulaTypesetter.swift
//  StudApp
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Typesets the formulas of Courseware texts on the device: KaTeX, shipped
//  with the app, runs in JavaScriptCore and turns LaTeX into HTML. The web
//  view itself keeps its scripts off and loads nothing; KaTeX's style sheet
//  carries its fonts as data. Formulas follow the text's size and colour.
//
//  KaTeX adds the formula as MathML, unseen, for VoiceOver. Showing that
//  instead would need no fonts, but WebKit drops parts of it, such as the
//  indices of chemical formulas.
//
//  Authors' LaTeX is untrusted: KaTeX escapes what it writes, refuses links
//  and pictures (`trust` is off) and bounds macros and sizes. What it cannot
//  typeset keeps its LaTeX.
//

import Foundation
import JavaScriptCore
import StudIpCore

actor CoursewareFormulaTypesetter {
    static let shared = CoursewareFormulaTypesetter()

    /// KaTeX's `renderToString`, once loaded; `nil` when the scripts are missing.
    private lazy var render: JSValue? = Self.loadRender()

    /// KaTeX's style sheet with its fonts; empty when a file is missing.
    private lazy var styleSheet = Self.loadStyleSheet()

    /// A text with its formulas typeset, and the style sheet they need.
    struct Typeset: Equatable {
        let html: String
        let styleSheet: String
    }

    /// `html` with its formulas typeset. Without the style sheet they would
    /// be unreadable, so the LaTeX stays.
    func typeset(_ html: String) -> Typeset {
        guard self.styleSheet.isEmpty == false else { return Typeset(html: html, styleSheet: "") }
        let typeset = CoursewareFormula.replacing(in: html) { self.markup(for: $0) }
        return Typeset(html: typeset, styleSheet: typeset == html ? "" : self.styleSheet)
    }

    private func markup(for formula: CoursewareFormula) -> String? {
        guard let render, let context = render.context else { return nil }
        context.exception = nil
        let options: [String: Any] = [
            "output": "htmlAndMathml",
            "displayMode": formula.isDisplay,
            "throwOnError": true,
            "strict": "ignore",
            "trust": false,
            "maxExpand": 500,
            "maxSize": 40
        ]
        let result = render.call(withArguments: [formula.latex, options])
        guard context.exception == nil, let result, result.isString else { return nil }
        return result.toString()
    }

    /// The fonts stand next to the style sheet; each `url(fonts/….woff2)` becomes its data.
    private static func loadStyleSheet() -> String {
        guard let url = Bundle.main.url(forResource: "katex.min", withExtension: "css"),
              var css = try? String(contentsOf: url, encoding: .utf8)
        else { return "" }
        for font in Bundle.main.urls(forResourcesWithExtension: "woff2", subdirectory: nil) ?? [] {
            guard let data = try? Data(contentsOf: font) else { return "" }
            css = css.replacingOccurrences(
                of: "url(fonts/\(font.lastPathComponent))",
                with: "url(data:font/woff2;base64,\(data.base64EncodedString()))"
            )
        }
        // KaTeX's own 1.21em is meant for a smaller text font.
        return css.contains(".woff2)") ? "" : css + ".katex{font-size:1.1em}"
    }

    private static func loadRender() -> JSValue? {
        guard let context = JSContext() else { return nil }
        for name in ["katex.min", "mhchem.min"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "js"),
                  let script = try? String(contentsOf: url, encoding: .utf8)
            else { return nil }
            context.evaluateScript(script)
        }
        let render = context.objectForKeyedSubscript("katex")?.objectForKeyedSubscript("renderToString")
        return render?.isObject == true ? render : nil
    }
}
