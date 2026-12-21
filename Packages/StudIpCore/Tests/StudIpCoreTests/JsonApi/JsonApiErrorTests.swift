//
//  JsonApiErrorTests.swift
//  StudIpCoreTests / JsonApi
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  Privacy contract of `JsonApiError`'s string forms: the default
//  `description` (= `localizedDescription`, the one most likely to be
//  logged) must NOT contain the free-text `title` / `detail` values, which
//  the server can echo submitted input into. The verbose `debugDescription`
//  may, for private logging only.
//

@testable import StudIpCore
import XCTest

final class JsonApiErrorTests: StudIpTestCase {
    private func makeError() -> JsonApiError {
        JsonApiError(
            status: 422,
            code: "validation",
            title: "Ungültige Nachricht",
            detail: "Betreff „Geheimer Klausurtermin am 12.07.\" ist zu lang",
            source: ["pointer": "/data/attributes/subject"]
        )
    }

    func test_description_omitsFreeTextTitleAndDetailValues() {
        let text = self.makeError().description
        // Safe metadata is present.
        XCTAssertTrue(text.contains("status=422"))
        XCTAssertTrue(text.contains("code=validation"))
        XCTAssertTrue(text.contains("/data/attributes/subject"))
        // Free-text values that could echo user input must NOT appear.
        XCTAssertFalse(text.contains("Geheimer Klausurtermin"))
        XCTAssertFalse(text.contains("Ungültige Nachricht"))
        XCTAssertFalse(text.contains("Betreff"))
        // Presence is flagged without leaking the value.
        XCTAssertTrue(text.contains("hasTitle=true"))
        XCTAssertTrue(text.contains("hasDetail=true"))
    }

    func test_errorDescription_matchesSafeDescription() {
        let error = self.makeError()
        XCTAssertEqual(error.errorDescription, error.description)
        XCTAssertFalse(error.localizedDescription.contains("Geheimer Klausurtermin"))
    }

    func test_debugDescription_includesFullServerText() {
        let text = self.makeError().debugDescription
        XCTAssertTrue(text.contains("status=422"))
        XCTAssertTrue(text.contains("Ungültige Nachricht"))
        XCTAssertTrue(text.contains("Geheimer Klausurtermin"))
    }
}
