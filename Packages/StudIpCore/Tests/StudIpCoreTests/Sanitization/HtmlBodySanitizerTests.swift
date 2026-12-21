//
//  HtmlBodySanitizerTests.swift
//  StudIpCoreTests / Sanitization
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Tests against XSS payloads in news bodies.
//
//  Required coverage:
//    - `<script>` tags including content are removed
//    - `on*` event attributes are removed
//    - `javascript:` URLs are neutralized
//    - `<iframe>` / `<style>` / `<object>` / `<embed>` are removed
//    - Plain-text fallback strips all tags + decodes HTML entities
//    - Innocuous markup (p, strong, em, a) is preserved
//

@testable import StudIpCore
import XCTest

final class HtmlBodySanitizerTests: StudIpTestCase {
    // MARK: - Script tags

    func test_sanitize_removesScriptBlock() {
        let input = "<p>Hallo</p><script>alert('xss')</script>"
        let output = HtmlBodySanitizer.sanitize(input)
        XCTAssertFalse(output.lowercased().contains("script"))
        XCTAssertFalse(output.contains("alert"))
        XCTAssertTrue(output.contains("Hallo"))
    }

    func test_sanitize_removesScriptWithAttributes() {
        let input = "<script src='evil.js' type='text/javascript'></script><p>x</p>"
        let output = HtmlBodySanitizer.sanitize(input)
        XCTAssertFalse(output.lowercased().contains("<script"))
        XCTAssertFalse(output.contains("evil.js"))
        XCTAssertTrue(output.contains("<p>x</p>"))
    }

    func test_sanitize_removesScriptCaseInsensitive() {
        let input = "<SCRIPT>alert(1)</SCRIPT>ok"
        let output = HtmlBodySanitizer.sanitize(input)
        XCTAssertFalse(output.lowercased().contains("script"))
        XCTAssertFalse(output.contains("alert"))
        XCTAssertTrue(output.contains("ok"))
    }

    // MARK: - on* event attributes

    func test_sanitize_removesOnclickAttribute() {
        let input = "<p onclick=\"steal()\">x</p>"
        let output = HtmlBodySanitizer.sanitize(input)
        XCTAssertFalse(output.lowercased().contains("onclick"))
        XCTAssertFalse(output.contains("steal()"))
        XCTAssertTrue(output.contains("<p"))
        XCTAssertTrue(output.contains(">x</p>"))
    }

    func test_sanitize_removesOnerrorAttribute() {
        let input = "<img src=\"x\" onerror=\"alert(1)\">"
        let output = HtmlBodySanitizer.sanitize(input)
        XCTAssertFalse(output.lowercased().contains("onerror"))
        XCTAssertTrue(output.contains("src=\"x\""))
    }

    func test_sanitize_removesUnquotedOnAttribute() {
        let input = "<a onclick=alert(1) href=\"x\">x</a>"
        let output = HtmlBodySanitizer.sanitize(input)
        XCTAssertFalse(output.lowercased().contains("onclick"))
        XCTAssertFalse(output.contains("alert(1)"))
        XCTAssertTrue(output.contains("href=\"x\""))
    }

    // MARK: - javascript: URLs

    func test_sanitize_neutralizesJavascriptUrl() {
        let input = "<a href=\"javascript:alert(1)\">link</a>"
        let output = HtmlBodySanitizer.sanitize(input)
        XCTAssertFalse(output.lowercased().contains("javascript:"))
        XCTAssertTrue(output.contains("blocked:"))
    }

    func test_sanitize_neutralizesDataTextHtmlUrl() {
        let input = "<a href=\"data:text/html,<script>alert(1)</script>\">x</a>"
        let output = HtmlBodySanitizer.sanitize(input)
        XCTAssertFalse(output.lowercased().contains("data:text/html"))
    }

    // MARK: - Other dangerous tags

    func test_sanitize_removesIframe() {
        let input = "<iframe src=\"https://evil.example/\"></iframe>after"
        let output = HtmlBodySanitizer.sanitize(input)
        XCTAssertFalse(output.lowercased().contains("iframe"))
        XCTAssertFalse(output.contains("evil.example"))
        XCTAssertTrue(output.contains("after"))
    }

    func test_sanitize_removesStyleBlock() {
        let input = "<style>body{display:none}</style><p>x</p>"
        let output = HtmlBodySanitizer.sanitize(input)
        XCTAssertFalse(output.lowercased().contains("<style"))
        XCTAssertFalse(output.contains("display:none"))
        XCTAssertTrue(output.contains("<p>x</p>"))
    }

    func test_sanitize_removesObjectAndEmbed() {
        let input = "<object data=\"x.swf\"></object><embed src=\"y.swf\">good"
        let output = HtmlBodySanitizer.sanitize(input)
        XCTAssertFalse(output.lowercased().contains("object"))
        XCTAssertFalse(output.lowercased().contains("embed"))
        XCTAssertTrue(output.contains("good"))
    }

    // MARK: - Innocuous markup is kept

    func test_sanitize_preservesParagraphAndStrong() {
        let input = "<p>Wichtig: <strong>Fristen</strong> beachten.</p>"
        let output = HtmlBodySanitizer.sanitize(input)
        XCTAssertEqual(output, "<p>Wichtig: <strong>Fristen</strong> beachten.</p>")
    }

    func test_sanitize_preservesAnchorWithSafeHref() {
        let input = "<p>Siehe <a href=\"https://www.studip.de/\">Stud.IP</a>.</p>"
        let output = HtmlBodySanitizer.sanitize(input)
        XCTAssertEqual(output, "<p>Siehe <a href=\"https://www.studip.de/\">Stud.IP</a>.</p>")
    }

    // MARK: - Plain-text fallback

    func test_plainText_stripsTagsAndDecodesEntities() {
        let input = "<p>Klausur am <strong>10.05.</strong> &amp; <em>HS&nbsp;1</em></p>"
        let output = HtmlBodySanitizer.plainText(input)
        XCTAssertEqual(output, "Klausur am 10.05. & HS 1")
    }

    func test_plainText_alsoStripsScriptContent() {
        let input = "Vorher <script>alert(1)</script> Nachher"
        let output = HtmlBodySanitizer.plainText(input)
        XCTAssertFalse(output.contains("alert"))
        XCTAssertEqual(output, "Vorher Nachher")
    }

    func test_plainText_collapsesWhitespace() {
        let input = "<p>Eins</p><p>Zwei</p><p>Drei</p>"
        let output = HtmlBodySanitizer.plainText(input)
        XCTAssertEqual(output, "Eins Zwei Drei")
    }

    // MARK: - Bypasses and false positives

    func test_sanitize_nestedTagDoesNotReassemble() {
        let input = #"<me<meta>ta http-equiv="refresh" content="0;url=https://evil.example/">hi"#
        let output = HtmlBodySanitizer.sanitize(input)
        XCTAssertFalse(output.lowercased().contains("<meta"), output)
        // A browser reads `<me<meta>` as one tag named `me<meta`; what follows
        // is text, so `http-equiv` may stay as inert words but never in a tag.
        XCTAssertEqual(BrowserTokenOracle.violations(in: output), [], output)
        XCTAssertFalse(output.contains("<ta"), output)
    }

    func test_sanitize_nestedScriptDoesNotReassemble() {
        let output = HtmlBodySanitizer.sanitize("<scr<script></script>ipt>alert(1)</script>")
        XCTAssertFalse(output.lowercased().contains("<script"), output)
    }

    func test_sanitize_removesEveryEventAttributeOfATag() {
        let output = HtmlBodySanitizer.sanitize(#"<img src="x" onload="a()" onerror='b()' onclick=c()>"#)
        XCTAssertFalse(output.lowercased().contains("onload"), output)
        XCTAssertFalse(output.lowercased().contains("onerror"), output)
        XCTAssertFalse(output.lowercased().contains("onclick"), output)
    }

    func test_sanitize_removesSlashSeparatedEventAttribute() {
        let output = HtmlBodySanitizer.sanitize("<img/onerror=alert(1) src=x>")
        XCTAssertFalse(output.lowercased().contains("onerror"), output)
    }

    func test_sanitize_removesEventAttributeAfterQuotedGreaterThan() {
        let output = HtmlBodySanitizer.sanitize(#"<img alt="a>b" onerror="x()">"#)
        XCTAssertFalse(output.lowercased().contains("onerror"), output)
    }

    func test_sanitize_keepsRunningTextThatLooksLikeAnAttribute() {
        let input = "<p>Termine: online=ja</p>"
        XCTAssertEqual(HtmlBodySanitizer.sanitize(input), input)
    }

    func test_plainText_decodesAmpersandLast() {
        XCTAssertEqual(HtmlBodySanitizer.plainText("&amp;lt;script&amp;gt;"), "&lt;script&gt;")
    }

    func test_sanitize_capsPathologicalInput() {
        let input = String(repeating: "<", count: 400_000)
        let start = Date()
        let output = HtmlBodySanitizer.sanitize(input)
        XCTAssertLessThanOrEqual(output.count, HtmlBodySanitizer.maxInputLength)
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    /// Input of exactly the cap passes whole; one character more is cut.
    func test_sanitize_capBoundary() {
        let limit = HtmlBodySanitizer.maxInputLength
        let exact = String(repeating: "a", count: limit)
        XCTAssertEqual(HtmlBodySanitizer.sanitize(exact).count, limit)
        XCTAssertEqual(HtmlBodySanitizer.sanitize(exact + "b").count, limit)
        XCTAssertFalse(HtmlBodySanitizer.sanitize(exact + "b").hasSuffix("b"))
    }

    /// Output that escaping grew past the cap is cut before its last tag,
    /// never inside one.
    func test_sanitize_outputOverTheCap_isCutBeforeATag() {
        let limit = HtmlBodySanitizer.maxInputLength
        let body = String(repeating: "a", count: limit - 10) + "<b>bold</b>"
        let output = HtmlBodySanitizer.sanitize(body)
        XCTAssertLessThanOrEqual(output.count, limit)
        XCTAssertFalse(output.hasSuffix("<b"), "a tag must not be cut in half")
        XCTAssertEqual(HtmlBodySanitizer.sanitize(output), output)
    }

    func test_plainText_staysFastOnUnclosedAngles() {
        let start = Date()
        _ = HtmlBodySanitizer.plainText(String(repeating: "<", count: 40_000))
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }
}
