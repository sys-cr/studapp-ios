//
//  EventTitleCleanerTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//

@testable import StudIpCore
import XCTest

final class EventTitleCleanerTests: StudIpTestCase {
    // MARK: - Titles as Stud.IP 6.2 sends them

    func test_clean_stripsCode_withTypePrefix_keepsTypePrefixAndName() {
        XCTAssertEqual(
            EventTitleCleaner.clean("Praktikum: MASS26.774 Diskrete Mathematik I"),
            "Praktikum: Diskrete Mathematik I"
        )
        XCTAssertEqual(
            EventTitleCleaner.clean("Colloquium: BISS26.435 Zellbiologie – Grundlagen"),
            "Colloquium: Zellbiologie – Grundlagen"
        )
        XCTAssertEqual(
            EventTitleCleaner.clean("Übung: TISS26.569 Komplexität III"),
            "Übung: Komplexität III"
        )
        XCTAssertEqual(
            EventTitleCleaner.clean("Vorlesung: TISS26.413 Logik – Vertiefung"),
            "Vorlesung: Logik – Vertiefung"
        )
    }

    func test_clean_stripsCode_withoutTypePrefix_keepsOnlyName() {
        XCTAssertEqual(
            EventTitleCleaner.clean("MASS26.774 Diskrete Mathematik"),
            "Diskrete Mathematik"
        )
        XCTAssertEqual(
            EventTitleCleaner.clean("INF.305 Theoretische Informatik"),
            "Theoretische Informatik"
        )
    }

    // MARK: - Pass-through cases

    func test_clean_titleWithoutCode_isUnchanged() {
        XCTAssertEqual(
            EventTitleCleaner.clean("Diskrete Mathematik"),
            "Diskrete Mathematik"
        )
        XCTAssertEqual(
            EventTitleCleaner.clean("Sondertermin: Klausur"),
            "Sondertermin: Klausur"
        )
        XCTAssertEqual(
            EventTitleCleaner.clean("Tutorium: Übung zur Vorlesung"),
            "Tutorium: Übung zur Vorlesung"
        )
    }

    func test_clean_emptyString_returnsEmpty() {
        XCTAssertEqual(EventTitleCleaner.clean(""), "")
    }

    func test_clean_doesNotMatchLowercasePrefix() {
        // The code heuristic must not match ordinary words that happen
        // to contain a dot (false positive).
        XCTAssertEqual(
            EventTitleCleaner.clean("z.B. Klausur Mathematik"),
            "z.B. Klausur Mathematik"
        )
    }

    func test_clean_doesNotMatchDigitOnlyPrefix() {
        // Digit-only tokens (e.g. lesson number "1.2") are not Stud.IP
        // codes – those always start with uppercase letters.
        XCTAssertEqual(
            EventTitleCleaner.clean("Lecture 1.2 Introduction"),
            "Lecture 1.2 Introduction"
        )
    }

    func test_clean_keepsNumberingsAndNames() {
        for title in ["E.ON Energiewirtschaft", "A.1 Grundlagen", "Thema: V2.0 Release"] {
            XCTAssertEqual(EventTitleCleaner.clean(title), title)
            XCTAssertNil(EventTitleCleaner.courseCode(title))
        }
    }

    // MARK: - Idempotency

    func test_clean_isIdempotent() {
        let raw = "Praktikum: MASS26.774 Diskrete Mathematik I"
        let cleanedOnce = EventTitleCleaner.clean(raw)
        let cleanedTwice = EventTitleCleaner.clean(cleanedOnce)
        XCTAssertEqual(cleanedOnce, cleanedTwice)
    }
}
