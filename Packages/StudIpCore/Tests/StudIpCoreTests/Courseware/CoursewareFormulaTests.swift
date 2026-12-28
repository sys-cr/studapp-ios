//
//  CoursewareFormulaTests.swift
//  StudIpCoreTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Which spans of a text count as formulas, and what stays as it is.
//

@testable import StudIpCore
import XCTest

final class CoursewareFormulaTests: StudIpTestCase {
    private func replace(_ html: String) -> String {
        CoursewareFormula.replacing(in: html) { "[\($0.latex)]" }
    }

    func test_inlineAndDisplayFormulas_areFound_entitiesDecoded() {
        let html = #"<p>Es gilt <span class="math-tex">\(a &lt; b &amp;&nbsp;c\)</span> und "#
            + #"<span class="math-tex">\[ x^2 \]</span><span class="math-tex">$$y$$</span></p>"#
        XCTAssertEqual(
            self.replace(html),
            #"<p>Es gilt [a < b & c] und <span class="studapp-formula-display">[x^2]</span>"#
                + #"<span class="studapp-formula-display">[y]</span></p>"#
        )
    }

    func test_whatTheEditorWrites_survivesTheSanitizer() {
        let text = CoursewareRichText.parse(
            #"<p><span class="math-tex">\(\frac{a}{b}\)</span></p>"#, instanceHost: nil
        )
        XCTAssertEqual(self.replace(text.html), #"<p>[\frac{a}{b}]</p>"#)
    }

    func test_everythingThatIsNoPlainFormula_staysAsItIs() {
        for html in [
            #"<span>\(a\)</span>"#,
            #"<span class="math-text">\(a\)</span>"#,
            #"<span class="math-tex">a</span>"#,
            #"<span class="math-tex">\(\)</span>"#,
            #"<span class="math-tex">\(<em>a</em>\)</span>"#,
            #"<span class="math-tex">\("# + String(repeating: "a", count: CoursewareFormula.maxLength + 1)
                + #"\)</span>"#
        ] {
            XCTAssertEqual(self.replace(html), html)
        }
    }

    func test_formulaThatCannotBeTypeset_keepsItsLaTeX() {
        let html = #"<span class="math-tex">\(\foo\)</span>"#
        XCTAssertEqual(CoursewareFormula.replacing(in: html) { _ in nil }, html)
    }
}
