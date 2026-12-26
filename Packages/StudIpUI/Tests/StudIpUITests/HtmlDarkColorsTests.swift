//
//  HtmlDarkColorsTests.swift
//  StudIpUITests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudIpUI
import XCTest

/// Inline colours of Stud.IP HTML on the app's dark page.
final class HtmlDarkColorsTests: XCTestCase {
    private func colour(in style: String, property: String) throws -> CSSColor {
        let declaration = try XCTUnwrap(style.split(separator: ";").first { $0.hasPrefix("\(property):") })
        return try XCTUnwrap(CSSColor(String(declaration.dropFirst(property.count + 1))))
    }

    func test_darkBlueHeading_becomesALightBlue() throws {
        let style = HtmlDarkColors.adaptedDeclarations("color:#2e4a7c;")
        let adapted = try self.colour(in: style, property: "color").rgb
        XCTAssertGreaterThanOrEqual(adapted.contrastRatio(against: HtmlDarkColors.page), 4.5)
        XCTAssertGreaterThan(adapted.b, adapted.r, "the hue stays blue")
    }

    func test_paleCellBackground_becomesDark_underLightText() throws {
        let style = HtmlDarkColors.adaptedDeclarations("background-color:rgb(230, 240, 255)")
        let adapted = try self.colour(in: style, property: "background-color").rgb
        XCTAssertGreaterThanOrEqual(adapted.contrastRatio(against: HtmlDarkColors.text), 4.5)
    }

    func test_readableColours_andOtherDeclarations_stayAsWritten() {
        XCTAssertEqual(HtmlDarkColors.adaptedDeclarations("color:#ffcc00"), "color:#ffcc00")
        XCTAssertEqual(
            HtmlDarkColors.adaptedDeclarations("width:87.13%;border-style:none;"),
            "width:87.13%;border-style:none;"
        )
        XCTAssertEqual(
            HtmlDarkColors.adaptedDeclarations("background:url(x.png) no-repeat"),
            "background:url(x.png) no-repeat"
        )
    }

    func test_alphaAndShortHex_areKept() {
        let style = HtmlDarkColors.adaptedDeclarations("color: rgba(0, 0, 0, 0.5)")
        XCTAssertTrue(style.hasSuffix(",0.5)"), style)
        XCTAssertEqual(CSSColor("#abc")?.css, "#aabbcc")
        XCTAssertNil(CSSColor("rgb(300, 0, 0)"))
        XCTAssertNil(CSSColor("red"))
    }

    /// The colour picker of the Stud.IP editor writes `hsl()`.
    func test_hslValues_areRead() {
        XCTAssertEqual(CSSColor("hsl(0, 100%, 50%)")?.css, "#ff0000")
        XCTAssertEqual(CSSColor("hsl(-120deg 100% 50%)")?.css, "#0000ff")
        XCTAssertEqual(CSSColor("hsla(0, 0%, 0%, 0.5)")?.css, "rgba(0,0,0,0.5)")
        XCTAssertNil(CSSColor("hsl(0, 1, 0.5)"))
        XCTAssertEqual(HtmlDarkColors.adaptedDeclarations("color:hsl(0, 0%, 0%)"), "color:#ffffff")
    }

    func test_onlyStyleAttributes_change() {
        let html = "<p class=\"color:#000000\" style=\"color:#000000\">color:#000000</p>"
        XCTAssertEqual(
            HtmlDarkColors.adapted(html),
            "<p class=\"color:#000000\" style=\"color:#ffffff\">color:#000000</p>"
        )
    }

    func test_invertedLightness_keepsHue() {
        let navy = RGB(r: 0.1, g: 0.2, b: 0.5)
        let flipped = navy.withInvertedLightness()
        XCTAssertGreaterThan(flipped.relativeLuminance, navy.relativeLuminance)
        XCTAssertGreaterThan(flipped.b, flipped.r)
        XCTAssertEqual(RGB.black.withInvertedLightness(), RGB.white)
    }
}
