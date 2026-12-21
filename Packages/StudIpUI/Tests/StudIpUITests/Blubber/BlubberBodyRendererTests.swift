// BlubberBodyRendererTests.swift
// StudIpUITests / Blubber
// SPDX-License-Identifier: GPL-3.0-or-later
// SPDX-FileCopyrightText: 2026 Bodo Steffen
// Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
// The bubble renderer maps Stud.IP's HTML subset onto AttributedString
// attributes and drops what it does not know.

@testable import StudIpUI
import XCTest

final class BlubberBodyRendererTests: XCTestCase {
    private func plain(_ html: String) -> String {
        String(BlubberBodyRenderer.render(html).characters)
    }

    func test_plainTextAndEntities() {
        XCTAssertEqual(self.plain("Bei mir l&#039;uft&#x2019;s &amp; so &lt;3"), "Bei mir l'uft’s & so <3")
    }

    func test_paragraphsAndBreaks_becomeNewlines() {
        XCTAssertEqual(self.plain("<p>Erster</p><p>Zweiter<br>Dritter</p>"), "Erster\nZweiter\nDritter")
    }

    func test_inlineStyles_setPresentationIntents() {
        let rendered = BlubberBodyRenderer.render("<strong>fett</strong> und <em>kursiv</em> und <code>x</code>")
        let runs = rendered.runs.map { (String(rendered[$0.range].characters), $0.inlinePresentationIntent) }
        XCTAssertEqual(runs.first?.0, "fett")
        XCTAssertTrue(runs.first?.1?.contains(.stronglyEmphasized) == true)
        XCTAssertTrue(runs.first { $0.0 == "kursiv" }?.1?.contains(.emphasized) == true)
        XCTAssertTrue(runs.first { $0.0 == "x" }?.1?.contains(.code) == true)
    }

    func test_links_onlyHttpsBecomeLinks() {
        let secure = BlubberBodyRenderer.render("<a href=\"https://example.org/x\">Link</a>")
        XCTAssertEqual(secure.runs.first?.link?.absoluteString, "https://example.org/x")
        let insecure = BlubberBodyRenderer.render("<a href=\"javascript:alert(1)\">Link</a>")
        XCTAssertNil(insecure.runs.first?.link, "unsafe targets stay plain text")
        XCTAssertEqual(String(insecure.characters), "Link")
    }

    func test_lists_getBulletsAndNumbers() {
        XCTAssertEqual(self.plain("<ul><li>eins</li><li>zwei</li></ul>"), "\u{2022} eins\n\u{2022} zwei")
        XCTAssertEqual(self.plain("<ol><li>a</li><li>b</li></ol>"), "1. a\n2. b")
    }

    func test_images_becomePlaceholders_andUnknownTagsKeepText() {
        XCTAssertEqual(
            self.plain("Sieh <img src=\"https://x/y.png\"> <table><tr><td>Zelle</td></tr></table>"),
            "Sieh \(BlubberBodyRenderer.imagePlaceholder) Zelle"
        )
    }

    func test_images_canBeLeftOutOfTheText() {
        let rendered = BlubberBodyRenderer.render("Sieh <img src=\"https://x/y.png\"> hier", imagePlaceholders: false)
        XCTAssertEqual(String(rendered.characters), "Sieh hier")
    }

    func test_whitespace_collapsesOutsidePre() {
        XCTAssertEqual(self.plain("a   b\n   c"), "a b c")
        XCTAssertEqual(self.plain("<pre>a   b\n c</pre>"), "a   b\n c")
    }

    func test_studIpWrapperIsHarmless() {
        XCTAssertEqual(self.plain("<div class=\"formatted-content ck-content\">Hallo</div>"), "Hallo")
    }
}
