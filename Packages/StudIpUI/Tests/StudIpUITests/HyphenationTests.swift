//
//  HyphenationTests.swift
//  StudIpUITests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Width is measured in characters here, so expectations stay readable.
//

@testable import StudIpUI
import XCTest

final class HyphenationTests: XCTestCase {
    private let german = Locale(identifier: "de")

    private func lines(_ text: String, width: CGFloat, locale: Locale? = nil, fallback: Locale? = nil) -> [String] {
        Hyphenation.lines(
            of: text,
            maxWidth: width,
            locale: locale ?? self.german,
            fallback: fallback,
            measure: { CGFloat($0.count) }
        )
    }

    func test_longWord_breaksAtSyllableWithHyphen() {
        XCTAssertEqual(self.lines("Programmierung", width: 8), ["Program-", "mierung"])
        XCTAssertEqual(self.lines("Mathematik I", width: 8), ["Mathe-", "matik I"])
    }

    func test_compound_breaksBetweenItsParts() {
        XCTAssertEqual(self.lines("Selbststudium", width: 8), ["Selbst-", "studium"])
    }

    func test_fittingText_isUntouched() {
        XCTAssertEqual(self.lines("Lab 1.4", width: 20), ["Lab 1.4"])
    }

    func test_wordThatFitsNextLine_movesWhole() {
        XCTAssertEqual(self.lines("Tutorium Mathematik", width: 10), ["Tutorium", "Mathematik"])
    }

    func test_existingHyphen_isABreakWithoutExtraHyphen() {
        let result = self.lines("Software-Engineering", width: 11, locale: Locale(identifier: "ja"))
        XCTAssertEqual(result, ["Software-", "Engineering"])
    }

    func test_fragments_neverShorterThanMinimum() {
        for word in ["Selbststudium", "Sprechstunde", "Wirtschaftsinformatik", "Datenbanken"] {
            let points = Hyphenation.breakPoints(in: word, locale: self.german as CFLocale)
            var previous = word.startIndex
            for point in points + [word.endIndex] {
                XCTAssertGreaterThanOrEqual(
                    word.distance(from: previous, to: point),
                    Hyphenation.minimumFragmentLength,
                    "Too short fragment in \(word)"
                )
                previous = point
            }
        }
    }

    func test_noFittingSyllable_breaksAtCharacterWithHyphen() {
        XCTAssertEqual(self.lines("Mathematik", width: 5), ["Math-", "emat-", "ik"])
    }

    func test_multipleSplits_ignoreBreaksBeforeRemainder() {
        XCTAssertEqual(self.lines("Wirtschaftsinformatik", width: 8), ["Wirt-", "schafts-", "infor-", "matik"])
    }

    func test_unsupportedLocaleWithoutFallback_breaksAtCharacters() {
        let result = self.lines("Programmierung", width: 6, locale: Locale(identifier: "ja"))
        XCTAssertEqual(result, ["Progr-", "ammie-", "rung"])
        XCTAssertEqual(self.lines("Lineare", width: 6, locale: Locale(identifier: "ja")), ["Linea-", "re"])
    }

    func test_unsupportedLocale_usesFallback() {
        let result = self.lines("Programmierung", width: 8, locale: Locale(identifier: "ja"), fallback: self.german)
        XCTAssertEqual(result, ["Program-", "mierung"])
    }
}
