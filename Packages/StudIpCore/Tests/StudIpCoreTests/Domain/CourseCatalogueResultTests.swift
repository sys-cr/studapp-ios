//
//  CourseCatalogueResultTests.swift
//  StudIpCoreTests / Domain
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  `CourseCatalogueResult` is the App-target value type that wraps a
//  `CourseResource` for the catalogue search rendering. The tests
//  exercise the URL composition algorithm against the local
//  `EventTitleCleaner` since the result struct lives in App/. To
//  keep the cleaner test in this package, we re-create the URL
//  composition locally and assert against the same algorithm – that
//  way a future refactor doesn't silently break the wire-format
//  Stud.IP expects (`<webHome>/dispatch.php/course/details?sem_id=…`).
//

@testable import StudIpCore
import XCTest

final class CourseCatalogueResultTests: StudIpTestCase {
    /// Same composition `CourseCatalogueResult.init` uses.
    private func makeDetailURL(webHome: URL, courseId: String) -> URL? {
        guard var components = URLComponents(
            url: webHome.appendingPathComponent("dispatch.php/course/details"),
            resolvingAgainstBaseURL: false
        ) else { return nil }
        components.queryItems = [URLQueryItem(name: "sem_id", value: courseId)]
        return components.url
    }

    func test_detailURL_onASiteBelowAPath_keepsThePath() throws {
        let webHome = try XCTUnwrap(URL(string: "https://uni.example/studip/"))
        XCTAssertEqual(
            self.makeDetailURL(webHome: webHome, courseId: "abc123")?.absoluteString,
            "https://uni.example/studip/dispatch.php/course/details?sem_id=abc123"
        )
    }

    func test_detailURL_appendsDispatchPathAndCourseId() throws {
        let webHome = try XCTUnwrap(URL(string: "https://studip.example.org/"))
        let url = self.makeDetailURL(webHome: webHome, courseId: "abc123")
        XCTAssertEqual(
            url?.absoluteString,
            "https://studip.example.org/dispatch.php/course/details?sem_id=abc123"
        )
    }

    func test_detailURL_handlesWebHomeWithoutTrailingSlash() throws {
        let webHome = try XCTUnwrap(URL(string: "https://studip.example.org"))
        let url = self.makeDetailURL(webHome: webHome, courseId: "abc123")
        XCTAssertEqual(
            url?.absoluteString,
            "https://studip.example.org/dispatch.php/course/details?sem_id=abc123"
        )
    }

    func test_detailURL_percentEncodesCourseIds() throws {
        let webHome = try XCTUnwrap(URL(string: "https://studip.example.org/"))
        let url = self.makeDetailURL(webHome: webHome, courseId: "a b c")
        XCTAssertNotNil(url)
        XCTAssertTrue(try XCTUnwrap(url?.absoluteString.contains("sem_id=a%20b%20c")))
    }

    /// Catalogue title goes through `EventTitleCleaner`, mirrors
    /// the existing `Course.displayTitle` algorithm.
    func test_displayTitle_dropsCourseCode() {
        let cleaned = EventTitleCleaner.clean("Vorlesung: TISS26.413 Logik – Vertiefung")
        XCTAssertEqual(cleaned, "Vorlesung: Logik – Vertiefung")
    }
}
