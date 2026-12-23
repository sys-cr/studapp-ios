//
//  CoursewareFormulaTypesetterTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  The bundled KaTeX typesets formulas as HTML, with MathML for VoiceOver;
//  what it cannot or must not typeset keeps its LaTeX.
//

@testable import StudApp
import StudIpCore
import XCTest

final class CoursewareFormulaTypesetterTests: XCTestCase {
    private let typesetter = CoursewareFormulaTypesetter()

    private func span(_ latex: String) -> String {
        #"<span class="math-tex">\("# + latex + #"\)</span>"#
    }

    private func html(_ html: String) async -> String {
        await self.typesetter.typeset(html).html
    }

    func test_styleSheet_carriesItsFonts_andOnlyComesWithAFormula() async {
        let typeset = await self.typesetter.typeset(self.span("a"))
        XCTAssertTrue(typeset.styleSheet.contains("url(data:font/woff2;base64,"))
        XCTAssertFalse(typeset.styleSheet.contains(".woff2)"))
        let plain = await self.typesetter.typeset("<p>Text</p>")
        XCTAssertEqual(plain, .init(html: "<p>Text</p>", styleSheet: ""))
    }

    func test_usualFormulas_areTypeset_andSpokenAsMathML() async {
        for latex in [
            #"x = \frac{-b \pm \sqrt{b^2 - 4ac}}{2a}"#,
            #"\begin{pmatrix} 1 &amp; 2 \\ 3 &amp; 4 \end{pmatrix}"#,
            #"f(x) = \begin{cases} x &amp; x \geq 0 \\ -x &amp; \text{sonst} \end{cases}"#,
            #"\ce{2 H2 + O2 -> 2 H2O}"#
        ] {
            let html = await self.html(self.span(latex))
            XCTAssertTrue(html.contains("katex-html"), latex)
            XCTAssertTrue(html.contains("<math"), latex)
            XCTAssertFalse(html.contains("math-tex"), latex)
        }
    }

    func test_whatCannotBeTypeset_keepsItsLaTeX_andTheRestOfTheTextShows() async {
        let html = "<p>\(self.span(#"\unbekannt{a}"#)) und \(self.span("a"))</p>"
        let typeset = await self.html(html)
        XCTAssertTrue(typeset.hasPrefix("<p>\(self.span(#"\unbekannt{a}"#)) und "))
        XCTAssertTrue(typeset.contains("<math"))
    }

    func test_macrosEndWithTheirFormula_andEndlessOnesAreRefused() async {
        let macro = await self.html(self.span(#"\def\x{y}\x"#) + self.span(#"\x"#))
        XCTAssertTrue(macro.hasSuffix(self.span(#"\x"#)))
        let endless = self.span(#"\def\x{\x\x}\x"#)
        let kept = await self.html(endless)
        XCTAssertEqual(kept, endless)
    }

    func test_markupAndLinksInAFormula_doNotReachThePage() async {
        let html = await self.html(
            self.span(#"\text{&lt;img src=x onerror=alert(1)&gt;}"#) + self.span(#"\href{javascript:alert(1)}{x}"#)
        )
        XCTAssertFalse(html.contains("<img"))
        XCTAssertFalse(html.contains("<a "))
        XCTAssertFalse(html.contains("href=\""))
    }
}
