//
//  LanguageFallbackTests.swift
//  StudAppTests
//
//  SPDX-License-Identifier: GPL-3.0-or-later
//  SPDX-FileCopyrightText: 2026 Bodo Steffen
//  Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
//
//  On a device with neither German nor English the app is shown in English;
//  widget and File Provider must not answer in another language.
//

import XCTest

final class LanguageFallbackTests: XCTestCase {
    func test_appAndExtensions_nameTheSameDevelopmentRegion() throws {
        let folder = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let extensions = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "appex" }
        XCTAssertEqual(extensions.count, 2)

        for bundle in try [Bundle.main] + extensions.map({ try XCTUnwrap(Bundle(url: $0)) }) {
            XCTAssertEqual(bundle.developmentLocalization, "en", bundle.bundlePath)
        }
    }
}
